# M4-D3-C2-A: read-only local fixture readiness. No SSH connections or fixture startup.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$oldExit = $global:LASTEXITCODE
try {
    $status = MarchSignal status
    if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or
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
    function Invoke-LocalMetadata {
        param([string]$Path, [string[]]$Arguments, [switch]$Docker)
        $psi = [Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = $Path
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        if ($Docker) {
            foreach ($name in @('DOCKER_HOST','DOCKER_CONTEXT','DOCKER_TLS','DOCKER_TLS_VERIFY','DOCKER_CERT_PATH')) {
                $null = $psi.Environment.Remove($name)
            }
        }
        foreach ($arg in $Arguments) { $psi.ArgumentList.Add($arg) }
        $process = [Diagnostics.Process]::new()
        $process.StartInfo = $psi
        $started = $false
        try {
            $started = $process.Start()
            if (-not $started) { throw 'Metadata launch failed.' }
            $process.StandardInput.Close()
            $outTask = $process.StandardOutput.ReadToEndAsync()
            $errTask = $process.StandardError.ReadToEndAsync()
            if (-not $process.WaitForExit(15000)) {
                return [pscustomobject]@{ExitCode=$null;TimedOut=$true;Output=''}
            }
            if (-not $outTask.Wait(2000) -or -not $errTask.Wait(2000)) { throw 'Metadata stream drain timed out.' }
            [pscustomobject]@{ExitCode=$process.ExitCode;TimedOut=$false;Output=($outTask.GetAwaiter().GetResult() -replace '[\x00\uFEFF]','').Trim()}
        } finally {
            if ($started -and -not $process.HasExited) {
                $process.Kill()
                if (-not $process.WaitForExit(3000)) { throw 'Metadata child cleanup timed out.' }
            }
            $process.Dispose()
        }
    }
    # Preserve discovery order, but pass exactly one ApplicationInfo path to ProcessStartInfo.
    # Get-Command can return several matches (System32, WSL package, WindowsApps).
    $wslCandidates = @(Get-Command wsl.exe -CommandType Application -All -ErrorAction Ignore)
    $dockerCandidates = @(Get-Command docker.exe -CommandType Application -All -ErrorAction Ignore)
    $wsl = $wslCandidates | Select-Object -First 1
    $docker = $dockerCandidates | Select-Object -First 1
    foreach ($client in @($wsl, $docker)) {
        if ($null -ne $client -and
            ($client -isnot [System.Management.Automation.ApplicationInfo] -or
             [string]::IsNullOrWhiteSpace($client.Path) -or
             -not [IO.Path]::IsPathFullyQualified($client.Path))) {
            throw 'Expected one fully qualified application path.'
        }
    }
    $notRun = [pscustomobject]@{ExitCode=$null;TimedOut=$null;Output=''}
    $installed = $notRun
    $running = $notRun
    $ubuntu = @()
    if ($wsl) {
        $installed = Invoke-LocalMetadata -Path $wsl.Path -Arguments @('--list','--quiet')
        $running = Invoke-LocalMetadata -Path $wsl.Path -Arguments @('--list','--running','--quiet')
        if ($installed.ExitCode -eq 0) {
            $names = @($installed.Output -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^Ubuntu(?:-[0-9.]+(?:-LTS)?)?$' })
            $runningNames = @($running.Output -split '\r?\n' | ForEach-Object { $_.Trim() })
            $ubuntu = @(foreach ($name in $names) {
                $isRunning = if ($running.ExitCode -eq 0) {$name -cin $runningNames} else {$null}
                $probe = $notRun
                if ($isRunning) {
                    $probe = Invoke-LocalMetadata -Path $wsl.Path -Arguments @('--distribution',$name,'--exec','/bin/sh','-c','for p in /usr/sbin/sshd /usr/bin/ssh-keygen /usr/bin/python3; do if [ -x "$p" ]; then printf "%s=yes\n" "$p"; else printf "%s=no\n" "$p"; fi; done')
                }
                $lines = @($probe.Output -split '\r?\n' | ForEach-Object { $_.Trim() })
                [pscustomobject]@{
                    Distribution=$name; Running=$isRunning; ProbeExitCode=$probe.ExitCode
                    ProbeTimedOut=$probe.TimedOut
                    SshdPresent=if ($probe -and $probe.ExitCode -eq 0) {'/usr/sbin/sshd=yes' -cin $lines} else {$null}
                    SshKeygenPresent=if ($probe -and $probe.ExitCode -eq 0) {'/usr/bin/ssh-keygen=yes' -cin $lines} else {$null}
                    Python3Present=if ($probe -and $probe.ExitCode -eq 0) {'/usr/bin/python3=yes' -cin $lines} else {$null}
                }
            })
        }
    }
    $dockerProbe = $notRun
    if ($docker) {
        $dockerProbe = Invoke-LocalMetadata -Path $docker.Path -Docker -Arguments @('--host','npipe:////./pipe/dockerDesktopLinuxEngine','info','--format','{{.OSType}}')
    }
    $linuxEngine = ($null -ne $dockerProbe -and $dockerProbe.ExitCode -eq 0 -and $dockerProbe.Output -ceq 'linux')
    $preferred = @($ubuntu | Where-Object { $_.Running -and $_.SshdPresent -and $_.SshKeygenPresent })
    $fixtureReadiness = [pscustomobject]@{
        WslCommandPresent=[bool]$wsl
        WslCandidateCount=$wslCandidates.Count
        WslSelectedPath=$wsl.Path
        WslInstalledListExitCode=$installed.ExitCode
        WslInstalledListTimedOut=$installed.TimedOut
        WslRunningListExitCode=$running.ExitCode
        WslRunningListTimedOut=$running.TimedOut
        Ubuntu=$ubuntu
        DockerCommandPresent=[bool]$docker
        DockerCandidateCount=$dockerCandidates.Count
        DockerSelectedPath=$docker.Path
        DockerLocalProbeExitCode=$dockerProbe.ExitCode
        DockerLocalProbeTimedOut=$dockerProbe.TimedOut
        DockerLocalLinuxEngineReady=$linuxEngine
        Candidate=if ($preferred.Count -gt 0) {'WSL_OPENSSH_METADATA'} elseif ($linuxEngine) {'DOCKER_LINUX_ENGINE_ONLY'} else {'UNRESOLVED'}
    }
    Assert-ClientIdentity
    $after = MarchSignal status
    $envUnchanged = $true
    foreach ($name in $envNames) {
        if ($envBefore[$name] -cne [Environment]::GetEnvironmentVariable($name,'Process')) { $envUnchanged = $false }
    }
    $newMonitor = @(Get-OwnMonitorRecords | Where-Object { $_ -cnotin $before })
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
    $pass = ($newMonitor.Count -eq 0 -and $remaining -eq 0 -and -not ($integrity.PSObject.Properties.Value -contains $false))
    [pscustomobject]@{
        FixtureReadiness=$fixtureReadiness; NewMonitorRecords=$newMonitor
        Integrity=$integrity; RemainingMonitorRunspaces=$remaining; Pass=$pass
    } | ConvertTo-Json -Depth 8
    if (-not $pass) { throw 'Plink fixture readiness integrity gate failed.' }
    Write-Host 'PASS: Local fixture readiness inventory; no SSH server or authentication tested.'
} finally {
    $global:LASTEXITCODE = $oldExit
}
