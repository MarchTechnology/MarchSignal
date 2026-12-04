# M4-D3-C3-A-D3: scoped test-only explicit console recovery pilot.
[CmdletBinding()]
param([switch]$ProvisionDependencies, [switch]$AllowTestConsoleModeSetup, [switch]$AllowTestConsoleRecovery)
$ErrorActionPreference = 'Stop'
if (-not $ProvisionDependencies) { throw 'Explicit -ProvisionDependencies required for temporary PyPI installation.' }
if (-not $AllowTestConsoleModeSetup) { throw 'Explicit -AllowTestConsoleModeSetup required in a disposable standalone console.' }
if (-not $AllowTestConsoleRecovery) { throw 'Explicit -AllowTestConsoleRecovery required for this test-only pilot.' }
$oldExit = $global:LASTEXITCODE
try {
    $status = MarchSignal status
    if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or
        [Console]::IsInputRedirected -or [Console]::IsOutputRedirected -or [Console]::IsErrorRedirected -or
        $status.Version -cne '1.3.0-rc.4' -or -not $status.Enabled -or -not $status.InteractionEnabled -or
        -not $status.PythonIntegrationEnabled -or -not $status.NpxLookup.Active -or -not $status.NpmProfileCooperative -or
        $global:MarchSignalScopedMonitorActive) { throw 'Expected active opt-in rc.4.' }
    $root = Join-Path $env:ProgramFiles 'PuTTY'
    $expected = @{
        'plink.exe'='30E75EF832C684B8F1E45667AF29A91390B5508CF43DAB69247D9713E13D8430'
        'putty.exe'='CAEC7C2D1FACA08285FEBB680F98D4920BEA97EFE857F95C5D2A4A3B6794A9E4'
    }
    function Assert-ClientIdentity {
        foreach ($name in $expected.Keys) {
            $path = Join-Path $root $name
            $item = Get-Item -LiteralPath $path -Force
            $resolved = Get-Command ([IO.Path]::GetFileNameWithoutExtension($name)) -ErrorAction Stop
            if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
                $resolved.CommandType -ne 'Application' -or $resolved.Path -ine $path -or
                (Get-FileHash -LiteralPath $path).Hash -cne $expected[$name]) { throw "Audited client identity changed: $name" }
        }
    }
    Assert-ClientIdentity
    $registration = $global:MarchSignalNpxRegistration
    $candidate = $global:MarchSignalNpxCandidatePath
    $pathBefore = $env:PATH
    $profileHash = (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash
    $configHash = (Get-FileHash -LiteralPath $status.ConfigPath).Hash
    $envNames = @('SSH_ASKPASS','SSH_ASKPASS_REQUIRE','SSH_AUTH_SOCK','DISPLAY','PLINK_PROTOCOL','PUTTYHOME','NODE_OPTIONS','MARCHSIGNAL_PYTHON_TRACE')
    $envBefore = @{}
    foreach ($name in $envNames) { $envBefore[$name] = [Environment]::GetEnvironmentVariable($name,'Process') }
    if ($null -ne $envBefore.NODE_OPTIONS -or $null -ne $envBefore.MARCHSIGNAL_PYTHON_TRACE) { throw 'Unexpected diagnostic environment.' }
    function Get-MonitorCount {
        @(Get-Runspace | Where-Object { $_.Name -like 'MarchSignal.ReadHost.*' -or $_.Name -like 'MarchSignal.Npm.*' -or $_.Name -like 'MarchSignal.Python*' }).Count
    }
    if ((Get-MonitorCount) -ne 0) { throw 'Unexpected active monitor.' }
    $log = Join-Path $env:LOCALAPPDATA 'MarchSignal\readhost-monitor.log'
    function Get-OwnMonitorRecords {
        if ([IO.File]::Exists($log)) { Get-Content -LiteralPath $log | Where-Object { $_ -match " PID=$PID MONITOR=mi-[0-9a-f]{13} EVENT=" } }
    }
    $before = @(Get-OwnMonitorRecords)
    $callbackLog = Join-Path $env:LOCALAPPDATA 'MarchSignal\callback-focus.log'
    function Get-OwnCallbackRecords {
        if ([IO.File]::Exists($callbackLog)) { Get-Content -LiteralPath $callbackLog | Where-Object { $_ -match " TARGET_PID=$PID " } }
    }
    $callbackBefore = @(Get-OwnCallbackRecords)
    $scope = Get-Command Invoke-MarchSignalInteraction -CommandType Function -ErrorAction Stop
    if ($scope.ScriptBlock.File -ine (Join-Path $global:MarchSignalRoot 'ReadHost.ps1') -or
        (Get-FileHash -LiteralPath $scope.ScriptBlock.File).Hash -cne
        (Get-FileHash -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'ReadHost.ps1')).Hash) {
        throw 'Installed interaction scope identity mismatch.'
    }
    if (-not ('MarchSignal.Diagnostics.ScopedRecoveryConsoleProbe' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
namespace MarchSignal.Diagnostics {
    public static class ScopedRecoveryConsoleProbe {
        [DllImport("kernel32.dll", SetLastError=true)]
        private static extern IntPtr GetStdHandle(int nStdHandle);
        [DllImport("kernel32.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetConsoleMode(IntPtr handle, out uint mode);
        [DllImport("kernel32.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool SetConsoleMode(IntPtr handle, uint mode);
        [DllImport("kernel32.dll", SetLastError=true)]
        private static extern uint GetConsoleProcessList([Out] uint[] list, uint count);
        public static void AssertExclusive(uint expectedPid) {
            uint[] list = new uint[16];
            uint count = GetConsoleProcessList(list, (uint)list.Length);
            if (count != 1 || list[0] != expectedPid)
                throw new InvalidOperationException("Expected only the current PowerShell process attached to the disposable console.");
        }
        public static void WriteForTest(uint mode, uint expectedPid) {
            AssertExclusive(expectedPid);
            IntPtr handle = GetStdHandle(-10);
            if (handle == IntPtr.Zero || handle == new IntPtr(-1))
                throw new InvalidOperationException("Invalid console input handle.");
            if (!SetConsoleMode(handle, mode))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            if (Read() != mode)
                throw new InvalidOperationException("Console mode readback mismatch.");
        }
        public static uint Read() {
            IntPtr handle = GetStdHandle(-10);
            if (handle == IntPtr.Zero || handle == new IntPtr(-1))
                throw new InvalidOperationException("Invalid console input handle.");
            uint mode;
            if (!GetConsoleMode(handle, out mode))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            return mode;
        }
    }
}
'@
    }
    $python = Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312\python.exe'
    $pythonHash = 'CA60CF785B2314A6D6599ECED15BDF094E6DB171BEC996B97A70B995942C3C37'
    if ((Get-FileHash -LiteralPath $python).Hash -cne $pythonHash) {
        throw 'Audited CPython312 executable changed.'
    }
    [MarchSignal.Diagnostics.ScopedRecoveryConsoleProbe]::AssertExclusive([uint32]$PID)
    $temp = [IO.Directory]::CreateTempSubdirectory('MarchSignal-ssh-fixture-').FullName
    function Invoke-OwnedPython {
        param([string]$Path, [string[]]$Arguments, [int]$TimeoutSeconds, [string]$Stage)
        $psi = [Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = $Path
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.WorkingDirectory = $temp
        foreach ($name in @($psi.Environment.Keys)) {
            if ($name -match '^(PIP_|PYTHON|HTTP_PROXY$|HTTPS_PROXY$|ALL_PROXY$|NO_PROXY$)') {
                $null = $psi.Environment.Remove($name)
            }
        }
        $psi.Environment['PIP_CONFIG_FILE'] = 'NUL'
        $psi.Environment['TEMP'] = $temp
        $psi.Environment['TMP'] = $temp
        foreach ($arg in $Arguments) { $psi.ArgumentList.Add($arg) }
        $process = [Diagnostics.Process]::new()
        $process.StartInfo = $psi
        $started = $false
        try {
            $started = $process.Start()
            if (-not $started) { throw "$Stage launch failed." }
            $process.StandardInput.Close()
            $outTask = $process.StandardOutput.ReadToEndAsync()
            $errTask = $process.StandardError.ReadToEndAsync()
            if (-not $process.WaitForExit($TimeoutSeconds * 1000)) { throw "$Stage timed out." }
            if (-not $outTask.Wait(5000) -or -not $errTask.Wait(5000)) { throw "$Stage stream drain failed." }
            if ($process.ExitCode -ne 0) {
                # Do not dump dependency/proxy diagnostics or authentication data.
                if ($Stage -eq 'Fixture self-test') {
                    Write-Host $outTask.GetAwaiter().GetResult()
                }
                throw "$Stage failed with exit code $($process.ExitCode)."
            }
            return $outTask.GetAwaiter().GetResult().Trim()
        } finally {
            if ($started -and -not $process.HasExited) {
                $process.Kill($true)
                if (-not $process.WaitForExit(5000)) { throw "$Stage cleanup timed out." }
            }
            $process.Dispose()
        }
    }
    function Invoke-InteractiveFixture {
        $psi = [Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = $venvPython
        $psi.WorkingDirectory = $temp
        $psi.UseShellExecute = $false
        foreach ($name in @($psi.Environment.Keys)) {
            if ($name -match '^(PIP_|PYTHON|HTTP_PROXY$|HTTPS_PROXY$|ALL_PROXY$|NO_PROXY$|MARCHSIGNAL_PYTHON_TRACE$)') {
                $null = $psi.Environment.Remove($name)
            }
        }
        $psi.Environment['TEMP'] = $temp
        $psi.Environment['TMP'] = $temp
        foreach ($arg in @('-I','-B',$fixturePath,$plink,$report)) { $psi.ArgumentList.Add($arg) }
        $p = [Diagnostics.Process]::new()
        $p.StartInfo = $psi
        $started = $false
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $modeBefore = [MarchSignal.Diagnostics.ScopedRecoveryConsoleProbe]::Read()
        try {
            $started = $p.Start()
            if (-not $started) { throw 'Interactive fixture launch failed.' }
            if (-not $p.WaitForExit(180000)) { throw 'Interactive fixture timed out.' }
            $modeAfter = [MarchSignal.Diagnostics.ScopedRecoveryConsoleProbe]::Read()
            [pscustomobject]@{
                FixtureExitCode=$p.ExitCode; ElapsedMs=$timer.ElapsedMilliseconds
                ModeBefore=('0x{0:X8}' -f $modeBefore); ModeAfter=('0x{0:X8}' -f $modeAfter)
                ModeRestored=($modeBefore -eq $modeAfter)
            }
        } finally {
            if ($started -and -not $p.HasExited) {
                $p.Kill($true)
                if (-not $p.WaitForExit(5000)) { throw 'Interactive fixture cleanup timed out.' }
            }
            $p.Dispose()
        }
    }
    $fixture = $null
    $packages = $null
    try {
        $version = Invoke-OwnedPython -Path $python -Arguments @('-I','-B','--version') -TimeoutSeconds 10 -Stage 'Python identity'
        if ($version -cne 'Python 3.12.7') { throw "Unexpected audited Python version: $version" }
        $venv = Join-Path $temp 'venv'
        $null = Invoke-OwnedPython -Path $python -Arguments @('-I','-B','-m','venv',$venv) -TimeoutSeconds 120 -Stage 'Disposable venv creation'
        $venvPython = Join-Path $venv 'Scripts\python.exe'
        $null = Invoke-OwnedPython -Path $venvPython -Arguments @('-I','-B','-m','pip','--disable-pip-version-check','--no-input','--no-cache-dir','install','--quiet','--index-url','https://pypi.org/simple/','--only-binary=:all:','--keyring-provider','disabled','paramiko==5.1.0','bcrypt==5.1.0','cffi==2.1.1','cryptography==51.0.0','invoke==3.0.3','pycparser==3.12','PyNaCl==1.6.2') -TimeoutSeconds 240 -Stage 'Disposable dependency installation'
        $null = Invoke-OwnedPython -Path $venvPython -Arguments @('-I','-B','-m','pip','--disable-pip-version-check','check') -TimeoutSeconds 30 -Stage 'Dependency consistency'
        $packages = (Invoke-OwnedPython -Path $venvPython -Arguments @('-I','-B','-m','pip','--disable-pip-version-check','list','--format=json') -TimeoutSeconds 30 -Stage 'Dependency inventory') | ConvertFrom-Json
        $fixturePath = Join-Path $PSScriptRoot 'PlinkScopedRecoveryFixture.py'
        $plink = Join-Path $root 'plink.exe'
        $report = Join-Path $temp 'interactive-result.json'
        Write-Host 'SCOPED recovery pilot: switch away only at password prompt, click the new INTERACTION toast, then type the synthetic password.'
        $originalMode = [MarchSignal.Diagnostics.ScopedRecoveryConsoleProbe]::Read()
        $targetMode = [uint32]0x1F7
        $modeAfterSetup = $null
        $modeAfterOperation = $null
        $modeAfterCleanup = $null
        $setupAttempted = $false
        $recoveryAttempted = $false
        $modeAfterRecovery = $null
        $recoveryVerified = $false
        $nativeLossReproduced = $false
        try {
            [MarchSignal.Diagnostics.ScopedRecoveryConsoleProbe]::AssertExclusive([uint32]$PID)
            $setupAttempted = $true
            [MarchSignal.Diagnostics.ScopedRecoveryConsoleProbe]::WriteForTest($targetMode, [uint32]$PID)
            $modeAfterSetup = [MarchSignal.Diagnostics.ScopedRecoveryConsoleProbe]::Read()
            if ($modeAfterSetup -ne $targetMode) { throw 'Matched baseline setup failed.' }
            $native = Invoke-MarchSignalInteraction { Invoke-InteractiveFixture }
            $modeAfterOperation = [MarchSignal.Diagnostics.ScopedRecoveryConsoleProbe]::Read()
            if ($global:MarchSignalScopedMonitorActive -or (Get-MonitorCount) -ne 0) {
                throw 'Scope or monitor still active; recovery refused.'
            }
            [MarchSignal.Diagnostics.ScopedRecoveryConsoleProbe]::AssertExclusive([uint32]$PID)
            if (-not [IO.File]::Exists($report)) { throw 'Missing interactive fixture report.' }
            $fixture = Get-Content -LiteralPath $report -Raw | ConvertFrom-Json
            if ($fixture.ParamikoVersion -cne '5.1.0' -or $fixture.Pass -ne $true -or $native.FixtureExitCode -ne 0) {
                $fixture | ConvertTo-Json -Depth 8 | Write-Host
                throw 'Interactive fixture acceptance failed before recovery.'
            }
            $nativeLossReproduced = ($native.ModeBefore -ceq '0x000001F7' -and
                $fixture.ModeBeforePlink -ceq '0x000001F7' -and
                $fixture.ModeAfterPlink -ceq '0x00000001' -and
                $native.ModeAfter -ceq '0x00000001' -and $modeAfterOperation -eq [uint32]1)
            if ($nativeLossReproduced) {
                if ([MarchSignal.Diagnostics.ScopedRecoveryConsoleProbe]::Read() -ne $modeAfterOperation) {
                    throw 'Console mode changed since observation; recovery refused.'
                }
                $recoveryAttempted = $true
                [MarchSignal.Diagnostics.ScopedRecoveryConsoleProbe]::WriteForTest($targetMode, [uint32]$PID)
                $modeAfterRecovery = [MarchSignal.Diagnostics.ScopedRecoveryConsoleProbe]::Read()
                $recoveryVerified = ($modeAfterRecovery -eq $targetMode)
            } else {
                $modeAfterRecovery = [MarchSignal.Diagnostics.ScopedRecoveryConsoleProbe]::Read()
            }
        } finally {
            if ($setupAttempted) {
                if ($global:MarchSignalScopedMonitorActive -or (Get-MonitorCount) -ne 0) { throw 'Scope still active; test cleanup mode write refused.' }
                [MarchSignal.Diagnostics.ScopedRecoveryConsoleProbe]::AssertExclusive([uint32]$PID)
                if ([MarchSignal.Diagnostics.ScopedRecoveryConsoleProbe]::Read() -ne $originalMode) {
                    [MarchSignal.Diagnostics.ScopedRecoveryConsoleProbe]::WriteForTest($originalMode, [uint32]$PID)
                }
                $modeAfterCleanup = [MarchSignal.Diagnostics.ScopedRecoveryConsoleProbe]::Read()
                if ($modeAfterCleanup -ne $originalMode) { throw 'Test console cleanup mismatch.' }
            }
        }
        if (-not [IO.File]::Exists($report)) { throw 'Missing interactive fixture report.' }
        $fixture = Get-Content -LiteralPath $report -Raw | ConvertFrom-Json
        if ($fixture.ParamikoVersion -cne '5.1.0' -or $fixture.Pass -ne $true -or $native.FixtureExitCode -ne 0) {
            $fixture | ConvertTo-Json -Depth 8 | Write-Host
            throw 'Interactive fixture acceptance failed.'
        }
    } finally {
        Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction Stop
    }
    $tempRemoved = -not [IO.Directory]::Exists($temp)
    if ((Get-FileHash -LiteralPath $python).Hash -cne $pythonHash) {
        throw 'Audited CPython312 executable changed after test.'
    }
    Assert-ClientIdentity
    $after = MarchSignal status
    $envUnchanged = $true
    foreach ($name in $envNames) {
        if ($envBefore[$name] -cne [Environment]::GetEnvironmentVariable($name,'Process')) { $envUnchanged = $false }
    }
    $newMonitor = @(Get-OwnMonitorRecords | Where-Object { $_ -cnotin $before })
    $ids = @($newMonitor | ForEach-Object { if ($_ -match ' MONITOR=(mi-[0-9a-f]{13}) EVENT=') { $Matches[1] } } | Sort-Object -Unique)
    $events = @($newMonitor | ForEach-Object { if ($_ -match ' EVENT=([A-Z_]+)') { $Matches[1] } })
    $callbackRecords = @()
    $callbackVerified = $false
    if ($ids.Count -eq 1) {
        $pattern = ' MONITOR=' + [regex]::Escape($ids[0]) + '(?:\s|$)'
        $callbackRecords = @(Get-OwnCallbackRecords | Where-Object { $_ -cnotin $callbackBefore -and $_ -match $pattern })
        $targets = @($newMonitor | ForEach-Object { if ($_ -match ' TARGET_HWND=([0-9]+) ') { $Matches[1] } } | Sort-Object -Unique)
        if ($targets.Count -eq 1) {
            $callbackVerified = @($callbackRecords | Where-Object { $_ -match " TARGET_HWND=$($targets[0]) " -and $_ -match ' KIND=INTERACTION ' -and $_ -match ' VERIFIED=True ' }).Count -gt 0
        }
    }
    $scopePass = $ids.Count -eq 1 -and $callbackVerified -and -not $global:MarchSignalScopedMonitorActive -and
        @($events | Where-Object { $_ -match 'ERROR|TIMEOUT|TARGET_INVALID|DISABLED' }).Count -eq 0 -and
        @($events | Where-Object { $_ -ceq 'SENT' }).Count -ge 1
    foreach ($event in @('START_REQUEST','STARTED','READY','STOP_REQUEST','REMOVED','STOPPED','DISPOSED')) {
        if (@($events | Where-Object { $_ -ceq $event }).Count -ne 1) { $scopePass = $false }
    }
    $integrity = [pscustomobject]@{
        HandlerUnchanged=[object]::ReferenceEquals($registration,$global:MarchSignalNpxRegistration)
        CandidateUnchanged=($candidate -ceq $global:MarchSignalNpxCandidatePath -and [IO.File]::Exists($candidate))
        CountersUnchanged=($status.NpxLookup.Redirects -eq $after.NpxLookup.Redirects -and $status.NpxLookup.RuntimeIdentityRejections -eq $after.NpxLookup.RuntimeIdentityRejections -and $status.NpxLookup.ChangedFileRejections -eq $after.NpxLookup.ChangedFileRejections)
        NpxActive=$after.NpxLookup.Active
        PythonEnabled=$after.PythonIntegrationEnabled
        ExistingHooksActive=($after.NpmProfileCooperative -and $after.GitHookActive -and $after.ReadHostHookActive -and $after.CompletionHookActive)
        PathUnchanged=($pathBefore -ceq $env:PATH)
        ProfileUnchanged=($profileHash -ceq (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash)
        ConfigUnchanged=($configHash -ceq (Get-FileHash -LiteralPath $status.ConfigPath).Hash)
        EnvironmentUnchanged=$envUnchanged
        ClientIdentitiesUnchanged=$true
    }
    $remaining = Get-MonitorCount
    $baselineMatched = ($modeAfterSetup -eq $targetMode -and $native.ModeBefore -ceq '0x000001F7' -and $fixture.ModeBeforePlink -ceq '0x000001F7')
    $cleanupRestored = ($modeAfterCleanup -eq $originalMode)
    $pass = ($baselineMatched -and $nativeLossReproduced -and $recoveryAttempted -and $recoveryVerified -and $cleanupRestored -and $tempRemoved -and $fixture.Pass -and $scopePass -and -not $global:MarchSignalScopedMonitorActive -and $remaining -eq 0 -and -not ($integrity.PSObject.Properties.Value -contains $false))
    [pscustomobject]@{
        Fixture=$fixture; Native=$native; DependencyInventory=$packages; TemporaryDirectoryRemoved=$tempRemoved; PythonIdentityVerified=$true
        DiagnosticOnly=$true; ExplicitScopeUsed=$true; RecoveryPilotOnly=$true; ModeAfterOperation=('0x{0:X8}' -f $modeAfterOperation)
        BaselineMatched=$baselineMatched; OriginalMode=('0x{0:X8}' -f $originalMode); TargetMode=('0x{0:X8}' -f $targetMode)
        ModeAfterSetup=('0x{0:X8}' -f $modeAfterSetup); ModeAfterTestCleanup=('0x{0:X8}' -f $modeAfterCleanup); TestCleanupRestored=$cleanupRestored
        NativeModeRestorationObserved=($native.ModeRestored -and $fixture.PlinkBoundaryModeRestored -and $modeAfterOperation -eq $targetMode)
        NativeLossReproduced=$nativeLossReproduced; RecoveryAttempted=$recoveryAttempted; ModeAfterRecovery=('0x{0:X8}' -f $modeAfterRecovery); RecoveryVerified=$recoveryVerified
        NativeModeRestorationAccepted=$false; MonitorIds=$ids; ScopePass=$scopePass; CallbackVerified=$callbackVerified; CallbackRecords=$callbackRecords
        MonitorRecords=$newMonitor; ScopeInactive=(-not $global:MarchSignalScopedMonitorActive)
        Integrity=$integrity; RemainingMonitorRunspaces=$remaining; Pass=$pass
    } | ConvertTo-Json -Depth 8
    if (-not $pass) { throw 'Scoped recovery pilot integrity, scope, baseline or recovery gate failed.' }
    Write-Host 'PASS: Scoped test-only console recovery pilot; native restoration remains separate and unaccepted.'
} finally {
    $global:LASTEXITCODE = $oldExit
}
