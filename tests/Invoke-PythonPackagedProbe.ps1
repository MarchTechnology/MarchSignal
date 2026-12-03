# M4-D2-D2-B2: installed package integration. Historical staged probe is at 75988a1.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('Disabled','Control','Input','Getpass','Exit7','Eof','Timeout')][string]$Case)
$ErrorActionPreference = 'Stop'
$oldExit = $global:LASTEXITCODE
$work = $null
try {
    $status = MarchSignal status
    if ($status.Version -ne '1.3.0-rc.4' -or -not $status.PythonLauncherAvailable -or -not $status.NpxLookup.Active -or
        -not $status.InteractionEnabled -or -not $status.NpmProfileCooperative -or
        (Test-Path Env:NODE_OPTIONS) -or (Test-Path Env:MARCHSIGNAL_PYTHON_TRACE) -or $env:CI) {
        throw 'Expected active rc.4 with clean diagnostic environment.'
    }
    if ($Case -ne 'Disabled' -and -not $status.PythonIntegrationEnabled) { throw 'Enable PythonIntegrationEnabled first.' }
    $root = Split-Path -Parent $PSScriptRoot
    foreach ($name in @('NpmMonitor.ps1','NpmTraceState.ps1','PythonIntegration.ps1','MarchSignalPython.py')) {
        if (([IO.File]::ReadAllText((Join-Path $root $name)) -replace '\r\n',([string][char]10)) -cne
            ([IO.File]::ReadAllText((Join-Path $global:MarchSignalRoot $name)) -replace '\r\n',([string][char]10))) {
            throw "Installed consumer differs: $name"
        }
    }
    $python = Join-Path $HOME '.platformio\penv\Scripts\python.exe'
    $hash = '137C474A645A9471AB3A369084E7CD573CD8B7FF8F81CB85363FFFDF5904106C'
    $resolved = Get-Command python -ErrorAction Stop
    if ($resolved.CommandType -ne 'Application' -or $resolved.Path -ine $python -or
        (Get-FileHash -LiteralPath $python).Hash -cne $hash) { throw 'Python identity changed.' }
    $registration = $global:MarchSignalNpxRegistration
    $candidate = $global:MarchSignalNpxCandidatePath
    $pathBefore = $env:PATH
    $profileHash = (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash
    $configHash = (Get-FileHash -LiteralPath $status.ConfigPath).Hash
    $envNames = @('PYTHONPATH','PYTHONHOME','PYTHONSTARTUP','VIRTUAL_ENV','MARCHSIGNAL_PYTHON_TRACE')
    $envBefore = @{}
    foreach ($name in $envNames) { $envBefore[$name] = [Environment]::GetEnvironmentVariable($name,'Process') }
    $work = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal package ' + [guid]::NewGuid().ToString('N'))
    $null = [IO.Directory]::CreateDirectory($work)
    Copy-Item -LiteralPath (Join-Path $global:MarchSignalRoot 'MarchSignalPython.py') -Destination $work
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'PythonPackagedApplication.py') -Destination $work
    $script = Join-Path $work 'PythonPackagedApplication.py'
    $evidence = @{}
    [string[]]$arguments = @($Case, '', 'two words', 'literal"quote', 'tail slash\', 'space and slash\', '--flag', ('unicode-' + [char]0x03A9))
    $timeoutCase = $Case -eq 'Timeout'
    $timeoutObserved = $false
    $exitSentinel = 73
    $timeoutSeconds = if ($timeoutCase) { 25 } else { 180 }
    Push-Location $work
    try {
        if ($timeoutCase) { $global:LASTEXITCODE = $exitSentinel }
        try {
            Invoke-MarchSignalPython -PythonExe $python -ScriptPath $script -ArgumentList $arguments -NoBytecode -DisableInteraction:($Case -eq 'Disabled' -and $status.PythonIntegrationEnabled) -TimeoutSeconds $timeoutSeconds -Evidence $evidence
        } catch {
            if (-not $timeoutCase -or $_.Exception.Message -cne 'Explicit Python launch timed out.') { throw }
            $timeoutObserved = $true
        }
        $actualExit = $LASTEXITCODE
    } finally { Pop-Location }
    $once = [IO.File]::Exists((Join-Path $work 'invocation.marker')) -and
        ([IO.File]::ReadAllText((Join-Path $work 'invocation.marker')).Trim() -ceq 'once')
    $expectedExit = if ($timeoutCase) { $exitSentinel } elseif ($Case -eq 'Exit7') { 7 } else { 0 }
    $expectedPrompts = if ($Case -in @('Input','Getpass','Eof','Timeout')) { 1 } else { 0 }
    $expectedEnds = if ($timeoutCase) { 0 } else { $expectedPrompts }
    $expectedActive = if ($timeoutCase) { 1 } else { 0 }
    $expectedCallback = $expectedPrompts -eq 1 -and -not $timeoutCase
    $tracePids = @($evidence.Trace | ForEach-Object { $_.pid } | Sort-Object -Unique)
    $traceChildExited = $null
    if ($timeoutCase) {
        $traceChildExited = $tracePids.Count -eq 1 -and $tracePids[0] -gt 0 -and $tracePids[0] -ne $PID -and
            $null -eq (Get-Process -Id $tracePids[0] -ErrorAction Ignore)
    }
    $exitPass = if ($timeoutCase) {
        $timeoutObserved -and $actualExit -eq $exitSentinel -and $null -eq $evidence.ExitCode -and $traceChildExited
    } else {
        -not $timeoutObserved -and $actualExit -eq $expectedExit -and $evidence.ExitCode -eq $expectedExit
    }
    $result = $evidence.BridgeResult
    $callbackRecords = @()
    $monitorRecords = @()
    foreach ($id in @($result.MonitorIds | Where-Object { $null -ne $_ })) {
        if ($id -cnotmatch '^mi-[0-9a-f]{13}$') { throw 'Invalid monitor id.' }
        $pattern = ' MONITOR=' + [regex]::Escape($id) + '(?:\s|$)'
        foreach ($log in @('callback-focus.log','readhost-monitor.log')) {
            $file = Join-Path $env:LOCALAPPDATA ('MarchSignal\' + $log)
            if ([IO.File]::Exists($file)) {
                $records = @(Get-Content -LiteralPath $file | Where-Object { $_ -match $pattern })
                if ($log -eq 'callback-focus.log') { $callbackRecords += $records } else { $monitorRecords += $records }
            }
        }
    }
    $callbackVerified = @($callbackRecords | Where-Object { $_ -match " TARGET_PID=$PID " -and $_ -match ' KIND=INTERACTION ' -and $_ -match ' VERIFIED=True ' }).Count -gt 0
    $cleanup = if ($expectedPrompts -eq 0) { $monitorRecords.Count -eq 0 } else {
        @($monitorRecords | Where-Object { $_ -match ' EVENT=SENT(?:\s|$)' }).Count -ge 1 -and
        @($monitorRecords | Where-Object { $_ -match ' EVENT=REMOVED$' }).Count -eq 1 -and
        @($monitorRecords | Where-Object { $_ -match ' EVENT=STOPPED$' }).Count -eq 1 -and
        @($monitorRecords | Where-Object { $_ -match ' EVENT=DISPOSED$' }).Count -eq 1
    }
    $bridgePass = if ($Case -eq 'Disabled') {
        $evidence.Mode -ceq 'Passthrough' -and $null -eq $result -and @($evidence.Trace).Count -eq 0
    } else {
        $expectedEvents = if ($timeoutCase) { 'READY,BEGIN' } elseif ($expectedPrompts -eq 0) { 'READY' } else { 'READY,BEGIN,END' }
        $evidence.Mode -ceq 'Bridge' -and $null -ne $result -and $result.Ready -and
        $result.BeginCount -eq $expectedPrompts -and $result.EndCount -eq $expectedEnds -and
        $result.MonitorStarts -eq $expectedPrompts -and $result.MonitorStops -eq $expectedPrompts -and
        $result.ActiveAtExit -eq $expectedActive -and $null -eq $result.ErrorType -and $result.StopReason -ceq 'ParentFinished' -and
        @($result.MonitorIds).Count -eq $expectedPrompts -and ($evidence.Trace.event -join ',') -ceq $expectedEvents
    }
    Remove-Item -LiteralPath $work -Recurse -Force
    $removed = -not [IO.Directory]::Exists($work)
    if ($removed) { $work = $null }
    $after = MarchSignal status
    $envUnchanged = $true
    foreach ($name in $envNames) { if ($envBefore[$name] -cne [Environment]::GetEnvironmentVariable($name,'Process')) { $envUnchanged = $false } }
    $integrity = [pscustomobject]@{
        HandlerUnchanged=[object]::ReferenceEquals($registration,$global:MarchSignalNpxRegistration)
        CandidateUnchanged=($candidate -ceq $global:MarchSignalNpxCandidatePath -and [IO.File]::Exists($candidate))
        CountersUnchanged=($status.NpxLookup.Redirects -eq $after.NpxLookup.Redirects -and $status.NpxLookup.RuntimeIdentityRejections -eq $after.NpxLookup.RuntimeIdentityRejections -and $status.NpxLookup.ChangedFileRejections -eq $after.NpxLookup.ChangedFileRejections)
        Active=$after.NpxLookup.Active
        PathUnchanged=($pathBefore -ceq $env:PATH)
        ProfileUnchanged=($profileHash -ceq (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash)
        ConfigUnchanged=($configHash -ceq (Get-FileHash -LiteralPath $status.ConfigPath).Hash)
        NodeOptionsAbsent=(-not (Test-Path Env:NODE_OPTIONS))
        PythonResolutionUnchanged=((Get-Command python -ErrorAction Stop).Path -ceq $resolved.Path)
        ExecutableHashUnchanged=((Get-FileHash -LiteralPath $python).Hash -ceq $hash)
        ParentEnvironmentUnchanged=$envUnchanged
        TemporaryDirectoriesRemoved=($removed -and $evidence.TemporaryDirectoryRemoved)
    }
    $remaining = @(Get-Runspace | Where-Object { $_.Name -like 'MarchSignal.ReadHost.*' -or $_.Name -like 'MarchSignal.Npm.*' -or $_.Name -like 'MarchSignal.Python*' }).Count
    $pass = ($once -and $exitPass -and $bridgePass -and $cleanup -and
        ($callbackVerified -eq $expectedCallback) -and -not ($integrity.PSObject.Properties.Value -contains $false) -and $remaining -eq 0)
    [pscustomobject]@{
        Case=$Case; PythonIntegrationEnabled=$status.PythonIntegrationEnabled; ExpectedExit=$expectedExit; ActualExit=$actualExit; SingleInvocationMarker=$once; BridgePass=$bridgePass
        TimeoutObserved=$timeoutObserved; TraceChildExited=$traceChildExited; ExitContractVerified=$exitPass
        LauncherEvidence=$evidence; CallbackVerified=$callbackVerified; CallbackRecords=$callbackRecords; MonitorRecords=$monitorRecords
        MonitorCleanupVerified=$cleanup; Integrity=$integrity; RemainingMonitorRunspaces=$remaining; Pass=$pass
    } | ConvertTo-Json -Depth 10
    if (-not $pass) { throw 'Installed Python package contract failed.' }
    Write-Host "PASS: Installed Python package $Case."
} finally {
    if ($work -and [IO.Directory]::Exists($work)) { Remove-Item -LiteralPath $work -Recurse -Force }
    $global:LASTEXITCODE = $oldExit
}
