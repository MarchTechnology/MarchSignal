$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
foreach ($file in Get-ChildItem -LiteralPath $root -Recurse -Filter '*.ps1' -File) {
    $tokens = $null; $errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$tokens,[ref]$errors)
    if ($errors.Count) {
        $details = foreach ($parseError in $errors) {
            '{0}:{1}:{2}: {3}' -f $file.FullName,$parseError.Extent.StartLineNumber,$parseError.Extent.StartColumnNumber,$parseError.Message
        }
        throw ($details -join [Environment]::NewLine)
    }
}
$config = Get-Content -LiteralPath (Join-Path $root 'config.default.json') -Raw | ConvertFrom-Json
if ($config.MinimumSeconds -ne 5 -or $config.ReminderSeconds -ne 60 -or $config.ShowCommandLine -or $config.ShowGitQuestion -or $config.InteractionEnabled -ne $true -or $config.NpxLookupEnabled -ne $false -or $config.PythonIntegrationEnabled -ne $false) { throw 'Unexpected default config.' }
Add-Type -Path (Join-Path $root 'NativeCallback103.cs') -ErrorAction Stop
if (-not [MarchSignal.DirectToast103].GetMethod('Handle')) { throw 'Native callback unavailable.' }
Write-Host 'PASS: PowerShell parser, default configuration, and callback compilation.'

# Pure diagnostic classification tests. No Win32 foreground calls.
$flags = [Reflection.BindingFlags]::NonPublic -bor [Reflection.BindingFlags]::Static
$activation = [MarchSignal.NativeActivation103]
$guard = $activation.GetMethod('ClassifyInputGuard',$flags)
$classify = $activation.GetMethod('ClassifyForeground',$flags)
foreach ($case in @(
    @{ Arguments = [object[]]@($false,$false,[uint32]0,[uint32]0); Expected = 'INITIAL_UNKNOWN' }
    @{ Arguments = [object[]]@($true,$false,[uint32]10,[uint32]0); Expected = 'RETRY_UNKNOWN' }
    @{ Arguments = [object[]]@($true,$true,[uint32]10,[uint32]10); Expected = 'UNCHANGED' }
    @{ Arguments = [object[]]@($true,$true,[uint32]10,[uint32]11); Expected = 'CHANGED' }
    @{ Arguments = [object[]]@($true,$true,[uint32]10,[uint32]9); Expected = 'CHANGED' }
)) {
    if ($guard.Invoke($null,$case.Arguments) -cne $case.Expected) { throw 'Input guard diagnostic contract failed.' }
}
foreach ($case in @(
    @{ Value = 'ApplicationManager_DesktopShellWindow'; Expected = 'DESKTOP_SHELL' }
    @{ Value = 'Windows.UI.Core.CoreWindow'; Expected = 'CORE_WINDOW' }
    @{ Value = 'ConsoleWindowClass'; Expected = 'CONSOLE' }
    @{ Value = 'Chrome_WidgetWin_1'; Expected = 'CHROMIUM_WINDOW' }
    @{ Value = 'Synthetic arbitrary window class'; Expected = 'OTHER' }
    @{ Value = ''; Expected = 'UNKNOWN' }
)) {
    if ($classify.Invoke($null,[object[]]@($case.Value)) -cne $case.Expected) { throw 'Foreground class diagnostic contract failed.' }
}
Write-Host 'PASS: Foreground metadata classification and conservative input guard contracts (no Win32 activation).'

# Isolated renderer contract: stub BurntToast, never send a real toast or register COM.
. (Join-Path $root 'Interaction.ps1')
function Initialize-MarchSignalDirectActivation {}
function New-BTText { param($Content) $Content }
function New-BTBinding { param($Children) @{ Children = $Children } }
function New-BTVisual { param($BindingGeneric) @{ Binding = $BindingGeneric } }
function New-BTContent {
    [CmdletBinding()]
    param($Visual,$ActivationType,$Launch,$Duration)
    [pscustomobject]@{ Launch=$Launch; ActivationType=$ActivationType; Duration=$Duration }
}
function Submit-MarchSignalTransport {
    param($Content,$Id,$StopSignal)
    $script:CapturedToast = $Content
}
$token = '0123456789abcdef0123456789abcdef'
$id = 'mr-0123456789abc'
$common = @{Token=$token; Title='test'; Message='test'; Detail='test'; Id=$id}
Show-MarchSignalToast @common
if ($script:CapturedToast.Launch -cne "marchsignal-direct:completion/$token" -or $script:CapturedToast.ActivationType -ne 'Foreground') { throw 'Completion payload mismatch.' }
Show-MarchSignalToast @common -Action
if ($script:CapturedToast.Launch -cne "marchsignal-direct:action/$token" -or $script:CapturedToast.Duration -ne 'Long') { throw 'Git action payload mismatch.' }
Show-MarchSignalToast @common -Action -ReadHost
if ($script:CapturedToast.Launch -cne "marchsignal-direct:readhost/$token/$id" -or $script:CapturedToast.Duration -ne 'Long') { throw 'Read-Host payload mismatch.' }
$rejected = $false
try { Show-MarchSignalToast @common -ReadHost } catch {
    if ($_.Exception.Message -ne 'Invalid Read-Host notification.') { throw }
    $rejected = $true
}
if (-not $rejected) { throw 'Read-Host without Action was accepted.' }
$common.Id = 'invalid'
$rejected = $false
try { Show-MarchSignalToast @common -Action -ReadHost } catch {
    if ($_.Exception.Message -ne 'Invalid Read-Host notification.') { throw }
    $rejected = $true
}
if (-not $rejected) { throw 'Invalid Read-Host monitor ID was accepted.' }
$common.Id = 'mi-0123456789abc'
Show-MarchSignalToast @common -Action -Interaction
if ($script:CapturedToast.Launch -cne "marchsignal-direct:interaction/$token/$($common.Id)" -or $script:CapturedToast.Duration -ne 'Long') { throw 'Scoped interaction payload mismatch.' }
foreach ($case in @(
    @{ Id='mi-0123456789abc'; Action=$false; ReadHost=$false },
    @{ Id='mr-0123456789abc'; Action=$true; ReadHost=$false },
    @{ Id='mi-0123456789abc'; Action=$true; ReadHost=$true }
)) {
    $common.Id = $case.Id
    $rejected = $false
    try { Show-MarchSignalToast @common -Interaction -Action:$case.Action -ReadHost:$case.ReadHost }
    catch {
        if ($_.Exception.Message -ne 'Invalid scoped interaction notification.') { throw }
        $rejected = $true
    }
    if (-not $rejected) { throw 'Invalid scoped interaction payload accepted.' }
}
Write-Host 'PASS: Completion, Git action, Read-Host and scoped interaction payload contracts (mocked).'

# Test the native registrar with a fake manager in this disposable test process.
# This tests COM apartment placement and idempotence, not Windows toast delivery.
Add-Type -TypeDefinition @'
using System;
using System.Threading;
namespace MarchSignalTests {
    public sealed class FakeArgs { public string Argument { get; set; } }
    public delegate void FakeActivated(FakeArgs args);
    public sealed class FakeXml {
        public string Value;
        public void LoadXml(string xml) { Value = xml; }
    }
    public sealed class FakeToast {
        public FakeToast(FakeXml xml) { Xml = xml; }
        public FakeXml Xml { get; }
        public string Tag { get; set; }
        public string Group { get; set; }
        public DateTimeOffset? ExpirationTime { get; set; }
    }
    public sealed class FakeNotifier {
        public static FakeToast Last;
        public static int ThreadId;
        public static string BlockTag;
        public static readonly ManualResetEventSlim Entered = new ManualResetEventSlim(false);
        public static readonly ManualResetEventSlim Release = new ManualResetEventSlim(false);
        public void Show(FakeToast toast) {
            if (toast.Tag == BlockTag) {
                Entered.Set();
                if (!Release.Wait(10000)) throw new TimeoutException("Fake Show release missing.");
            }
            Last = toast;
            ThreadId = Environment.CurrentManagedThreadId;
        }
    }
    public sealed class FakeHistory {
        public static string RemovedTag, RemovedGroup;
        public static int ThreadId;
        public static readonly ManualResetEventSlim Removed = new ManualResetEventSlim(false);
        public void Remove(string tag, string group) {
            RemovedTag = tag; RemovedGroup = group; ThreadId = Environment.CurrentManagedThreadId;
            Removed.Set();
        }
    }
    public static class FakeManager {
        public static readonly ApartmentState InitApartment;
        public static ApartmentState SubscribeApartment;
        public static int SubscriptionCount;
        public static FakeHistory History { get; } = new FakeHistory();
        public static FakeNotifier CreateToastNotifier() { return new FakeNotifier(); }
        static FakeManager() { InitApartment = Thread.CurrentThread.GetApartmentState(); }
        public static event FakeActivated OnActivated {
            add { SubscribeApartment = Thread.CurrentThread.GetApartmentState(); Interlocked.Increment(ref SubscriptionCount); }
            remove {}
        }
    }
}
'@ -ErrorAction Stop
$testDirectory = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-test-' + [guid]::NewGuid().ToString('N'))
try {
    $callerThread = [Environment]::CurrentManagedThreadId
    [MarchSignal.DirectToast103]::Register([MarchSignalTests.FakeManager],$testDirectory)
    [MarchSignal.DirectToast103]::Register([MarchSignalTests.FakeManager],$testDirectory)
    if (-not [MarchSignal.DirectToast103]::Registered) { throw 'Registrar not ready.' }
    if ([MarchSignal.DirectToast103]::RegistrationApartment -ne 'MTA' -or
        [MarchSignalTests.FakeManager]::InitApartment -ne [Threading.ApartmentState]::MTA -or
        [MarchSignalTests.FakeManager]::SubscribeApartment -ne [Threading.ApartmentState]::MTA) { throw 'Manager was not initialized and subscribed in MTA.' }
    if ([MarchSignal.DirectToast103]::RegistrationThreadId -eq $callerThread -or
        [MarchSignalTests.FakeManager]::SubscriptionCount -ne 1) { throw 'Registrar isolation or idempotence failed.' }
    Write-Host 'PASS: Dedicated MTA registrar, manager initialization, and single subscription (fake manager).'
    [MarchSignal.DirectToast103]::SubmitToast([MarchSignalTests.FakeXml],[MarchSignalTests.FakeToast],'<toast/>',$id,5000,$null)
    $last = [MarchSignalTests.FakeNotifier]::Last
    if ($last.Tag -cne $id -or $last.Group -cne $id -or $last.Xml.Value -cne '<toast/>' -or $null -eq $last.ExpirationTime) {
        throw 'MTA transport content mismatch.'
    }
    [MarchSignal.DirectToast103]::RemoveToast($id,5000)
    if ([MarchSignalTests.FakeNotifier]::ThreadId -ne [MarchSignal.DirectToast103]::RegistrationThreadId -or
        [MarchSignalTests.FakeHistory]::ThreadId -ne [MarchSignal.DirectToast103]::RegistrationThreadId -or
        [MarchSignalTests.FakeHistory]::RemovedTag -cne $id -or [MarchSignalTests.FakeHistory]::RemovedGroup -cne $id) {
        throw 'MTA transport thread or exact removal mismatch.'
    }
    $signal = [Threading.ManualResetEventSlim]::new($true)
    try {
        $cancelled = $false
        try { [MarchSignal.DirectToast103]::SubmitToast([MarchSignalTests.FakeXml],[MarchSignalTests.FakeToast],'<toast/>','mr-abcdef0123456',5000,$signal) }
        catch {
            if ($_.Exception.GetBaseException() -isnot [OperationCanceledException]) { throw }
            $cancelled = $true
        }
        if (-not $cancelled -or [MarchSignalTests.FakeNotifier]::Last.Tag -cne $id) { throw 'Cancelled submission was not rejected.' }
    } finally { $signal.Dispose() }
    Write-Host 'PASS: MTA toast transport, exact removal and pre-cancellation (fake WinRT types).'

    $lateId = 'mr-123456789abcd'
    [MarchSignalTests.FakeNotifier]::BlockTag = $lateId
    [MarchSignalTests.FakeHistory]::Removed.Reset()
    $timedOut = $false
    try {
        try {
            [MarchSignal.DirectToast103]::SubmitToast([MarchSignalTests.FakeXml],[MarchSignalTests.FakeToast],'<toast/>',$lateId,1000,$null)
        } catch {
            if ($_.Exception.GetBaseException() -isnot [TimeoutException]) { throw }
            $timedOut = $true
        }
        if (-not $timedOut -or -not [MarchSignalTests.FakeNotifier]::Entered.IsSet) {
            throw 'In-flight timeout was not isolated.'
        }
    } finally {
        [MarchSignalTests.FakeNotifier]::Release.Set()
    }
    if (-not [MarchSignalTests.FakeHistory]::Removed.Wait(5000) -or
        [MarchSignalTests.FakeHistory]::RemovedTag -cne $lateId -or
        [MarchSignalTests.FakeHistory]::RemovedGroup -cne $lateId) {
        throw 'Timed-out Show did not receive exact late cleanup.'
    }
    # Queue a barrier removal to ensure all prior work and diagnostics completed.
    [MarchSignal.DirectToast103]::RemoveToast($id,5000)
    Write-Host 'PASS: In-flight timeout and exact late cleanup (fake WinRT types).'
} finally {
    if (Test-Path -LiteralPath $testDirectory) { Remove-Item -LiteralPath $testDirectory -Recurse -Force }
}

# Scope contract tests: no installed profile or real monitor is used.
. (Join-Path $root 'ReadHost.ps1')
$script:ScopeStarts = 0
$script:ScopeStops = 0
$script:ScopeDisabled = $false
function global:Start-MarchSignalReadHostMonitor {
    param($Kind)
    if ($Kind -ne 'Interaction') { throw 'Unexpected scope kind.' }
    if ($script:ScopeDisabled) { return }
    $script:ScopeStarts++
    return @{ Id='mi-0123456789abc' }
}
function global:Stop-MarchSignalReadHostMonitor {
    param($Monitor)
    if ($null -ne $Monitor) { $script:ScopeStops++ }
}
$global:MarchSignalScopedMonitorActive = $false
try {
    $result = @(Invoke-MarchSignalInteraction { 'first'; Invoke-MarchSignalInteraction { 'second' }; 'third' })
    if (($result -join ',') -cne 'first,second,third' -or $script:ScopeStarts -ne 1 -or $script:ScopeStops -ne 1 -or $global:MarchSignalScopedMonitorActive) { throw 'Nested scope/output contract failed.' }
    $caught = $false
    try { Invoke-MarchSignalInteraction { throw 'Synthetic scope error.' } } catch {
        if ($_.Exception.Message -cne 'Synthetic scope error.') { throw }
        $caught = $true
    }
    if (-not $caught -or $script:ScopeStarts -ne 2 -or $script:ScopeStops -ne 2 -or $global:MarchSignalScopedMonitorActive) { throw 'Scope error propagation/cleanup failed.' }
    $script:ScopeDisabled = $true
    if ((Invoke-MarchSignalInteraction { 'disabled output' }) -cne 'disabled output' -or $script:ScopeStarts -ne 2 -or $script:ScopeStops -ne 2) { throw 'Disabled scope changed operation.' }
    Write-Host 'PASS: Explicit scope output, nesting, error cleanup and disabled passthrough (mocked).'
} finally {
    Remove-Variable MarchSignalScopedMonitorActive -Scope Global -ErrorAction Ignore
}


# Config migration/default-off contract, isolated from the installed configuration.
$fixture = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-config-' + [guid]::NewGuid().ToString('N'))
$null = [IO.Directory]::CreateDirectory($fixture)
try {
    Copy-Item -LiteralPath (Join-Path $root 'Interaction.ps1') -Destination $fixture
    & {
        . (Join-Path $fixture 'Interaction.ps1')
        $configFile = Join-Path $fixture 'config.json'
        $missing = Get-MarchSignalConfig
        if ($missing.PythonIntegrationEnabled -isnot [bool] -or $missing.PythonIntegrationEnabled) { throw 'Python default-off mismatch.' }
        foreach ($case in @(
            @{Json='{"NpxLookupEnabled":true}'; Expected=$false},
            @{Json='{"NpxLookupEnabled":true,"PythonIntegrationEnabled":false}'; Expected=$false},
            @{Json='{"NpxLookupEnabled":true,"PythonIntegrationEnabled":true}'; Expected=$true}
        )) {
            [IO.File]::WriteAllText($configFile,$case.Json)
            $effective = Get-MarchSignalConfig
            if ($effective.PythonIntegrationEnabled -isnot [bool] -or
                $effective.PythonIntegrationEnabled -ne $case.Expected -or
                -not $effective.NpxLookupEnabled) { throw 'Python opt-in migration mismatch.' }
        }
        foreach ($json in @('{"PythonIntegrationEnabled":"true"}','{"PythonIntegrationEnabled":1}','{"PythonIntegrationEnabled":null}')) {
            [IO.File]::WriteAllText($configFile,$json)
            $rejected = $false
            try { $null = Get-MarchSignalConfig } catch {
                if ($_.Exception.Message -ne 'Invalid boolean config: PythonIntegrationEnabled') { throw }
                $rejected = $true
            }
            if (-not $rejected) { throw 'Invalid Python opt-in accepted.' }
        }
    }
} finally { Remove-Item -LiteralPath $fixture -Recurse -Force }
Write-Host 'PASS: Python opt-in default-off migration and strict Boolean config (7 cases).'
