# M4-D3-B1: offline overwrite prompt and deliberately synthetic no-input raw-mode control.
[CmdletBinding()]
param([Parameter(Mandatory)][int]$MainPid)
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
    if ($MainPid -le 0 -or $MainPid -eq $PID -or (Get-Process -Id $MainPid -ErrorAction Stop).ProcessName -ine 'pwsh') { throw 'Use a disposable session with a separate main pwsh PID.' }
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
    if (-not ('MarchSignal.Diagnostics.SshSpecificityProbe' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
namespace MarchSignal.Diagnostics {
    public static class SshSpecificityProbe {
        [DllImport("kernel32.dll", SetLastError=true)]
        private static extern IntPtr GetStdHandle(int nStdHandle);
        [DllImport("kernel32.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetConsoleMode(IntPtr handle, out uint mode);
        [DllImport("kernel32.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool SetConsoleMode(IntPtr handle, uint mode);
        [DllImport("kernel32.dll", SetLastError=true)]
        private static extern uint GetConsoleProcessList([Out] uint[] ids, uint count);
        public static bool SeparateConsole(uint main, uint current) {
            uint[] ids = new uint[256];
            uint count = GetConsoleProcessList(ids, (uint)ids.Length);
            if (count == 0 || count > ids.Length) return false;
            bool found = false;
            for (int i = 0; i < count; i++) {
                if (ids[i] == main) return false;
                if (ids[i] == current) found = true;
            }
            return found;
        }
        // Test fixture only: no input reads, no keyboard injection, no runtime hook.
        public static uint[] SyntheticRawControl() {
            IntPtr handle = GetStdHandle(-10);
            uint baseline = Read();
            if (baseline == 0 || (baseline & 7) != 7)
                throw new InvalidOperationException("Expected normal input mode.");
            var samples = new System.Collections.Generic.List<uint>();
            try {
                if (!SetConsoleMode(handle, 0))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                var timer = System.Diagnostics.Stopwatch.StartNew();
                while (timer.ElapsedMilliseconds < 3000) {
                    samples.Add(Read());
                    System.Threading.Thread.Sleep(25);
                }
            } finally {
                if (!SetConsoleMode(handle, baseline))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
            }
            if (Read() != baseline)
                throw new InvalidOperationException("Console mode restoration failed.");
            return samples.ToArray();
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
    if (-not [MarchSignal.Diagnostics.SshSpecificityProbe]::SeparateConsole([uint32]$MainPid,[uint32]$PID)) { throw 'Main console is not isolated.' }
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
        $modeBefore = [MarchSignal.Diagnostics.SshSpecificityProbe]::Read()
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
                    $mode = [MarchSignal.Diagnostics.SshSpecificityProbe]::Read()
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
            $modeAfter = [MarchSignal.Diagnostics.SshSpecificityProbe]::Read()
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
    $rows = foreach ($case in @('Control','OverwriteDecline')) {
        $key = Join-Path $work 'disposable-key'
        if ($case -eq 'Control' -and (Test-Path -LiteralPath $key)) { throw 'Unexpected existing key.' }
        $beforePrivate = $null
        $beforePublic = $null
        if ($case -eq 'OverwriteDecline') {
            $beforePrivate = (Get-FileHash -LiteralPath $key).Hash
            $beforePublic = (Get-FileHash -LiteralPath "$key.pub").Hash
        }
        [string[]]$arguments = @('-q','-t','ed25519','-C','MarchSignal-disposable-fixture','-f',$key)
        $arguments += @('-N',$synthetic)
        if ($case -eq 'Control') {
            Write-Host 'S03 setup: Noninteractive local key generation. Do not type.'
        } else {
            Write-Host 'S03: Existing synthetic key overwrite prompt. Stay focused. Wait about 5 seconds, then type n and Enter. Never approve.'
        }
        $native = Invoke-LocalKeygen -Arguments $arguments
        $expectedExit = if ($case -eq 'Control') { 0 } else { 1 }
        if ($native.ExitCode -ne $expectedExit -or -not [IO.File]::Exists($key) -or -not [IO.File]::Exists("$key.pub")) { throw "Unexpected synthetic keygen exit: $case" }
        $unchanged = if ($case -eq 'OverwriteDecline') {
            (Get-FileHash -LiteralPath $key).Hash -ceq $beforePrivate -and (Get-FileHash -LiteralPath "$key.pub").Hash -ceq $beforePublic
        } else { $null }
        if ($case -eq 'OverwriteDecline' -and -not $unchanged) { throw 'Synthetic overwrite was not declined.' }
        # Derive only the public key with the known synthetic passphrase; do not emit key contents.
        $verified = Invoke-LocalKeygen -Arguments @('-y','-P',$synthetic,'-f',$key) -VerifyPublic
        $publicParts = ([IO.File]::ReadAllText("$key.pub").Trim() -split '\s+')
        $derivedParts = ($verified.PublicKey -split '\s+')
        $pair = ($verified.ExitCode -eq 0 -and $verified.StderrEmpty -and $publicParts.Count -ge 2 -and
            $derivedParts.Count -ge 2 -and $publicParts[0] -ceq 'ssh-ed25519' -and
            $derivedParts[0] -ceq $publicParts[0] -and $derivedParts[1] -ceq $publicParts[1])
        if (-not $pair) { throw "Synthetic passphrase/public-key verification failed: $case" }
        [pscustomobject]@{Case=$case;Native=$native;SyntheticPassphraseVerified=$pair;PublicKeyMatches=$pair;OriginalKeyPairUnchanged=$unchanged}
    }
    Write-Host 'S04: Synthetic raw-mode control for about 3 seconds; do not type, click, or press Ctrl+C. No input prompt. Mode restored in finally.'
    $rawBefore = [MarchSignal.Diagnostics.SshSpecificityProbe]::Read()
    $rawTimer = [Diagnostics.Stopwatch]::StartNew()
    $rawSamples = @([MarchSignal.Diagnostics.SshSpecificityProbe]::SyntheticRawControl())
    $rawAfter = [MarchSignal.Diagnostics.SshSpecificityProbe]::Read()
    $rawControl = [pscustomobject]@{
        Case='SyntheticRawNoInput'; ElapsedMs=$rawTimer.ElapsedMilliseconds
        ModeBefore=('0x{0:X8}' -f $rawBefore); ModeAfter=('0x{0:X8}' -f $rawAfter)
        Samples=$rawSamples.Count; RawSamples=@($rawSamples | Where-Object { $_ -eq 0 }).Count
        ModeRestored=($rawBefore -eq $rawAfter); InputReadByFixture=$false
    }
    $rawPass = $rawControl.ModeRestored -and $rawControl.Samples -gt 0 -and $rawControl.RawSamples -eq $rawControl.Samples
    $mainAlive = $null -ne (Get-Process -Id $MainPid -ErrorAction Ignore)
    $after = MarchSignal status
    $newMonitor = @(Get-OwnMonitorRecords | Where-Object { $_ -cnotin $logBefore })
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
    $pass = (@($rows).Count -eq 2 -and @($rows | Where-Object { -not $_.Native.ModeRestored -or $_.Native.ReadErrors -ne 0 -or $_.Native.TransitionsTruncated }).Count -eq 0 -and
        $rows[1].Native.Samples -gt 0 -and $rawPass -and $mainAlive -and $newMonitor.Count -eq 0 -and $remaining -eq 0 -and
        -not ($integrity.PSObject.Properties.Value -contains $false))
    [pscustomobject]@{Cases=$rows;RawControl=$rawControl;RawControlPass=$rawPass;MainSessionAlive=$mainAlive;NewMonitorRecords=$newMonitor;Integrity=$integrity;RemainingMonitorRunspaces=$remaining;Pass=$pass} | ConvertTo-Json -Depth 10
    if (-not $pass) { throw 'Offline SSH specificity probe failed; no automatic detector accepted.' }
    Write-Host 'PASS: Offline SSH specificity controls; raw mode alone cannot establish a prompt.'
} finally {
    if ($work -and [IO.Directory]::Exists($work)) { Remove-Item -LiteralPath $work -Recurse -Force }
    $global:LASTEXITCODE = $oldExit
}
