# M4-D3-B2: explicit scoped SSH operations; no automatic prompt detection.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('Passphrase','Overwrite')][string]$Case)
$ErrorActionPreference = 'Stop'
$oldExit = $global:LASTEXITCODE
$work = $null
try {
    $status = MarchSignal status
    if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or
        [Console]::IsInputRedirected -or [Console]::IsOutputRedirected -or [Console]::IsErrorRedirected -or
        $status.Version -cne '1.3.0-rc.4' -or -not $status.Enabled -or -not $status.PythonIntegrationEnabled -or
        -not $status.InteractionEnabled -or -not $status.NpxLookup.Active -or -not $status.NpmProfileCooperative -or
        $global:MarchSignalScopedMonitorActive) { throw 'Expected active rc.4 in a standalone console.' }
    $envNames = @('SSH_ASKPASS','SSH_ASKPASS_REQUIRE','SSH_AUTH_SOCK','DISPLAY','CI','NODE_OPTIONS','MARCHSIGNAL_PYTHON_TRACE')
    foreach ($name in $envNames) {
        if (Test-Path "Env:$name") { throw "Unexpected environment variable present: $name" }
    }
    $exe = Join-Path $env:WINDIR 'System32\OpenSSH\ssh-keygen.exe'
    $expectedHash = '6F4ACB445A46E40CA90D198C836F07A2D7302F118C4235D5A7A027AE9F1CC7DB'
    $resolved = Get-Command ssh-keygen -ErrorAction Stop
    $item = Get-Item -LiteralPath $exe -Force
    if ($resolved.CommandType -ne 'Application' -or $resolved.Path -ine $exe -or $item.PSIsContainer -or
        ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        (Get-FileHash -LiteralPath $exe).Hash -cne $expectedHash) { throw 'Audited ssh-keygen identity changed.' }
    $registration = $global:MarchSignalNpxRegistration
    $candidate = $global:MarchSignalNpxCandidatePath
    $pathBefore = $env:PATH
    $profileHash = (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash
    $configHash = (Get-FileHash -LiteralPath $status.ConfigPath).Hash
    function Get-MonitorCount {
        @(Get-Runspace | Where-Object { $_.Name -like 'MarchSignal.ReadHost.*' -or $_.Name -like 'MarchSignal.Npm.*' -or $_.Name -like 'MarchSignal.Python*' }).Count
    }
    if ((Get-MonitorCount) -ne 0) { throw 'Unexpected active monitor.' }
    $log = Join-Path $env:LOCALAPPDATA 'MarchSignal\readhost-monitor.log'
    function Get-OwnMonitorRecords {
        if ([IO.File]::Exists($log)) { Get-Content -LiteralPath $log | Where-Object { $_ -match " PID=$PID MONITOR=mi-[0-9a-f]{13} EVENT=" } }
    }
    $logBefore = @(Get-OwnMonitorRecords)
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
    if (-not ('MarchSignal.Diagnostics.SshConsoleModeProbe' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
namespace MarchSignal.Diagnostics {
    public static class SshConsoleModeProbe {
        [DllImport("kernel32.dll", SetLastError=true)]
        private static extern IntPtr GetStdHandle(int nStdHandle);
        [DllImport("kernel32.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetConsoleMode(IntPtr handle, out uint mode);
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
    $work = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal ssh fixture ' + [guid]::NewGuid().ToString('N'))
    $null = [IO.Directory]::CreateDirectory($work)
    # This is deliberately public synthetic test data, never a real passphrase.
    $synthetic = 'marchsignal-test'
    function Invoke-LocalKeygen {
        param([string[]]$Arguments,[switch]$VerifyPublic)
        $psi = [Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = $exe
        $psi.WorkingDirectory = $work
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = [bool]$VerifyPublic
        $psi.RedirectStandardOutput = [bool]$VerifyPublic
        $psi.RedirectStandardError = [bool]$VerifyPublic
        foreach ($argument in $Arguments) { $psi.ArgumentList.Add($argument) }
        $p = [Diagnostics.Process]::new()
        $p.StartInfo = $psi
        $started = $false
        $samples = 0
        $errors = 0
        $last = $null
        $transitions = [Collections.Generic.List[object]]::new()
        $truncated = $false
        $modeBefore = [MarchSignal.Diagnostics.SshConsoleModeProbe]::Read()
        $timer = [Diagnostics.Stopwatch]::StartNew()
        try {
            $started = $p.Start()
            if (-not $started) { throw 'Keygen start failed.' }
            if ($VerifyPublic) {
                $p.StandardInput.Close()
                $outTask = $p.StandardOutput.ReadToEndAsync()
                $errTask = $p.StandardError.ReadToEndAsync()
                if (-not $p.WaitForExit(15000)) { throw 'Public-key verification timed out.' }
                if (-not $outTask.Wait(2000) -or -not $errTask.Wait(2000)) { throw 'Public-key verification stream drain timed out.' }
                $public = $outTask.GetAwaiter().GetResult().Trim()
                $stderr = $errTask.GetAwaiter().GetResult()
                return [pscustomobject]@{ExitCode=$p.ExitCode;PublicKey=$public;StderrEmpty=[string]::IsNullOrWhiteSpace($stderr)}
            }
            while (-not $p.HasExited) {
                if ($timer.Elapsed.TotalSeconds -ge 180) { throw 'Synthetic keygen timed out.' }
                try {
                    $mode = [MarchSignal.Diagnostics.SshConsoleModeProbe]::Read()
                    $samples++
                    if ($null -eq $last -or $mode -ne $last) {
                        if ($transitions.Count -lt 256) {
                            $transitions.Add([pscustomobject]@{ElapsedMs=$timer.ElapsedMilliseconds;Mode=('0x{0:X8}' -f $mode);EchoEnabled=[bool]($mode -band 4);LineEnabled=[bool]($mode -band 2);ProcessedInput=[bool]($mode -band 1)})
                        } else { $truncated = $true }
                        $last = $mode
                    }
                } catch { $errors++ }
                if ($p.WaitForExit(25)) { break }
            }
            $modeAfter = [MarchSignal.Diagnostics.SshConsoleModeProbe]::Read()
            [pscustomobject]@{
                ExitCode=$p.ExitCode;ElapsedMs=$timer.ElapsedMilliseconds
                ModeBefore=('0x{0:X8}' -f $modeBefore);ModeAfter=('0x{0:X8}' -f $modeAfter)
                ModeRestored=($modeBefore -eq $modeAfter);Samples=$samples;ReadErrors=$errors
                Transitions=$transitions.ToArray();TransitionsTruncated=$truncated
            }
        } finally {
            if ($started -and -not $p.HasExited) { $p.Kill(); $p.WaitForExit() }
            $p.Dispose()
        }
    }
    $key = Join-Path $work 'disposable-key'
    if (Test-Path -LiteralPath $key) { throw 'Unexpected existing fixture path.' }
    [string[]]$arguments = @('-q','-t','ed25519','-C','MarchSignal-disposable-fixture','-f',$key)
    $setup = $null
    $keyUnchanged = $null
    if ($Case -eq 'Overwrite') {
        $arguments += @('-N',$synthetic)
        $setup = Invoke-LocalKeygen -Arguments $arguments
        if ($setup.ExitCode -ne 0 -or -not [IO.File]::Exists($key) -or -not [IO.File]::Exists("$key.pub")) { throw 'Synthetic key setup failed.' }
        $privateBefore = (Get-FileHash -LiteralPath $key).Hash
        $publicBefore = (Get-FileHash -LiteralPath "$key.pub").Hash
        Write-Host 'S06: At the overwrite prompt, switch to Notepad, wait for INTERACTION, click the toast, release keys, then type n and Enter. Never approve.'
    } else {
        Write-Host 'S05: At the first passphrase prompt, switch to Notepad, wait for INTERACTION, click the toast, release keys, then type marchsignal-test and Enter. Enter the same synthetic passphrase at confirmation while focused. Never use a real passphrase.'
    }
    Write-Host 'Explicit operation scope only: notification can occur anywhere during the selected operation.'
    $native = Invoke-MarchSignalInteraction {
        Invoke-LocalKeygen -Arguments $arguments
    }
    $expectedExit = if ($Case -eq 'Overwrite') { 1 } else { 0 }
    if ($native.ExitCode -ne $expectedExit -or -not [IO.File]::Exists($key) -or -not [IO.File]::Exists("$key.pub")) { throw 'Unexpected scoped keygen result.' }
    if ($Case -eq 'Overwrite') {
        $keyUnchanged = (Get-FileHash -LiteralPath $key).Hash -ceq $privateBefore -and (Get-FileHash -LiteralPath "$key.pub").Hash -ceq $publicBefore
        if (-not $keyUnchanged) { throw 'Original synthetic key pair changed.' }
    }
    $verified = Invoke-LocalKeygen -Arguments @('-y','-P',$synthetic,'-f',$key) -VerifyPublic
    $publicParts = ([IO.File]::ReadAllText("$key.pub").Trim() -split '\s+')
    $derivedParts = ($verified.PublicKey -split '\s+')
    $pair = ($verified.ExitCode -eq 0 -and $verified.StderrEmpty -and $publicParts.Count -ge 2 -and
        $derivedParts.Count -ge 2 -and $publicParts[0] -ceq 'ssh-ed25519' -and
        $derivedParts[0] -ceq $publicParts[0] -and $derivedParts[1] -ceq $publicParts[1])
    if (-not $pair) { throw 'Synthetic passphrase/public-key verification failed.' }
    $after = MarchSignal status
    $newMonitor = @(Get-OwnMonitorRecords | Where-Object { $_ -cnotin $logBefore })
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
    $envClean = @($envNames | Where-Object { Test-Path "Env:$_" }).Count -eq 0
    Remove-Item -LiteralPath $work -Recurse -Force
    $removed = -not [IO.Directory]::Exists($work)
    if ($removed) { $work = $null }
    $integrity = [pscustomobject]@{
        HandlerUnchanged=[object]::ReferenceEquals($registration,$global:MarchSignalNpxRegistration)
        CandidateUnchanged=($candidate -ceq $global:MarchSignalNpxCandidatePath -and [IO.File]::Exists($candidate))
        CountersUnchanged=($status.NpxLookup.Redirects -eq $after.NpxLookup.Redirects -and $status.NpxLookup.RuntimeIdentityRejections -eq $after.NpxLookup.RuntimeIdentityRejections -and $status.NpxLookup.ChangedFileRejections -eq $after.NpxLookup.ChangedFileRejections)
        NpxActive=$after.NpxLookup.Active
        PythonEnabled=$after.PythonIntegrationEnabled
        PathUnchanged=($pathBefore -ceq $env:PATH)
        ProfileUnchanged=($profileHash -ceq (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash)
        ConfigUnchanged=($configHash -ceq (Get-FileHash -LiteralPath $status.ConfigPath).Hash)
        EnvironmentUnchanged=$envClean
        KeygenIdentityUnchanged=((Get-Command ssh-keygen -ErrorAction Stop).Path -ieq $exe -and (Get-FileHash -LiteralPath $exe).Hash -ceq $expectedHash)
        TemporaryDirectoryRemoved=$removed
    }
    $remaining = Get-MonitorCount
    $pass = ($native.ModeRestored -and $native.ReadErrors -eq 0 -and -not $native.TransitionsTruncated -and
        $native.Samples -gt 0 -and $scopePass -and $remaining -eq 0 -and
        -not ($integrity.PSObject.Properties.Value -contains $false))
    [pscustomobject]@{
        Case=$Case; ExpectedExit=$expectedExit; Native=$native; ExplicitScopeOnly=$true
        SyntheticPassphraseVerified=$pair; PublicKeyMatches=$pair; OriginalKeyPairUnchanged=$keyUnchanged
        MonitorIds=$ids; ScopePass=$scopePass; CallbackVerified=$callbackVerified; CallbackRecords=$callbackRecords
        MonitorRecords=$newMonitor; ScopeInactive=(-not $global:MarchSignalScopedMonitorActive)
        Integrity=$integrity; RemainingMonitorRunspaces=$remaining; Pass=$pass
    } | ConvertTo-Json -Depth 10
    if (-not $pass) { throw 'Explicit SSH scope probe failed.' }
    Write-Host "PASS: Offline explicit SSH scope $Case; operator verifies native prompt and visible notification."

} finally {
    if ($work -and [IO.Directory]::Exists($work)) { Remove-Item -LiteralPath $work -Recurse -Force }
    $global:LASTEXITCODE = $oldExit
}
