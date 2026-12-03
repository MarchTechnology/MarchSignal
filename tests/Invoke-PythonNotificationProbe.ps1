# M4-D2-C1: reuse installed trace consumer for fixed synthetic Python fixture.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('Control','Input','Getpass','Eof','Terminate')][string]$Case)
$ErrorActionPreference = 'Stop'
$oldExit = $global:LASTEXITCODE
$bridge = $null
$process = $null
$started = $false
$directory = $null
try {
    $status = MarchSignal status
    if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or
        [Console]::IsInputRedirected -or [Console]::IsOutputRedirected -or [Console]::IsErrorRedirected -or
        $status.Version -ne '1.3.0-rc.3' -or -not $status.NpxLookup.Active -or
        -not $status.NpmProfileCooperative -or -not $status.InteractionEnabled -or
        $global:MarchSignalScopedMonitorActive -or (Test-Path Env:NODE_OPTIONS)) {
        throw 'Expected enabled rc.3 interaction in a native console.'
    }
    $registration = $global:MarchSignalNpxRegistration
    $candidate = $global:MarchSignalNpxCandidatePath
    $beforePath = $env:PATH
    $configHash = (Get-FileHash -LiteralPath $status.ConfigPath).Hash
    $profileHash = (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash
    $python = Join-Path $HOME '.platformio\penv\Scripts\python.exe'
    $pythonHash = '137C474A645A9471AB3A369084E7CD573CD8B7FF8F81CB85363FFFDF5904106C'
    $resolved = Get-Command python -ErrorAction Stop
    $item = Get-Item -LiteralPath $python -Force
    if ($resolved.CommandType -ne 'Application' -or $resolved.Path -ine $python -or
        ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        $item.VersionInfo.ProductVersion -ne '3.12.7' -or
        (Get-FileHash -LiteralPath $python).Hash -cne $pythonHash) {
        throw 'Audited Python resolution changed.'
    }
    # Direct base interpreter for termination: the traced process must be the owned Process object.
    if ($Case -eq 'Terminate') {
        $python = Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312\python.exe'
        $pythonHash = 'CA60CF785B2314A6D6599ECED15BDF094E6DB171BEC996B97A70B995942C3C37'
        $item = Get-Item -LiteralPath $python -Force
        if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            $item.VersionInfo.ProductVersion -ne '3.12.7' -or
            (Get-FileHash -LiteralPath $python).Hash -cne $pythonHash) {
            throw 'Audited base interpreter identity changed.'
        }
    }
    if (@(Get-Runspace | Where-Object { $_.Name -like 'MarchSignal.ReadHost.*' -or $_.Name -like 'MarchSignal.Npm.*' -or $_.Name -like 'MarchSignal.PythonTest.*' }).Count) {
        throw 'Existing interaction runspace detected.'
    }
    $installed = $global:MarchSignalRoot
    $repoRoot = Split-Path -Parent $PSScriptRoot
    foreach ($name in @('NpmMonitor.ps1','NpmTraceState.ps1')) {
        $installedText = [IO.File]::ReadAllText((Join-Path $installed $name)) -replace '\r\n',([string][char]10)
        $sourceText = [IO.File]::ReadAllText((Join-Path $repoRoot $name)) -replace '\r\n',([string][char]10)
        if ($installedText -cne $sourceText) { throw "Installed trace consumer differs: $name" }
    }
    $probe = Join-Path $PSScriptRoot 'PythonNotificationProbe.py'
    $null = Initialize-MarchSignalDirectActivation
    $directory = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-python-' + [guid]::NewGuid().ToString('N'))
    $null = [IO.Directory]::CreateDirectory($directory)
    $trace = Join-Path $directory 'trace.jsonl'
    # Reuse the bounded event consumer, not npm launch eligibility/preload.
    $bridge = @{ Directory=$directory; Stop=$null; Ready=$null; Runspace=$null; Worker=$null; Async=$null; Result=@() }
    $bridge.Stop = [Threading.ManualResetEventSlim]::new($false)
    $bridge.Ready = [Threading.ManualResetEventSlim]::new($false)
    $bridge.Runspace = [runspacefactory]::CreateRunspace([System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault2())
    $bridge.Runspace.Name = 'MarchSignal.PythonTest.' + [guid]::NewGuid().ToString('N')
    $bridge.Runspace.ApartmentState = [Threading.ApartmentState]::MTA
    $bridge.Runspace.ThreadOptions = [System.Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
    $bridge.Runspace.Open()
    $bridge.Worker = [powershell]::Create()
    $bridge.Worker.Runspace = $bridge.Runspace
    $null = $bridge.Worker.AddCommand((Join-Path $installed 'NpmMonitor.ps1'))
    $null = $bridge.Worker.AddParameter('InstalledRoot',$installed)
    $null = $bridge.Worker.AddParameter('Token',$global:MarchSignalSessionToken)
    $null = $bridge.Worker.AddParameter('TracePath',$trace)
    $null = $bridge.Worker.AddParameter('StopSignal',$bridge.Stop)
    $null = $bridge.Worker.AddParameter('ReadySignal',$bridge.Ready)
    $bridge.Async = $bridge.Worker.BeginInvoke()
    if (-not $bridge.Ready.Wait(5000)) { throw 'Trace consumer initialization failed.' }

    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $python
    $psi.WorkingDirectory = $directory
    $psi.UseShellExecute = $false
    foreach ($arg in @('-I','-S','-B',$probe,$trace,$Case)) { $psi.ArgumentList.Add($arg) }
    $monitorLog = Join-Path $env:LOCALAPPDATA 'MarchSignal\readhost-monitor.log'
    $beforeMonitorLines = @(if ([IO.File]::Exists($monitorLog)) { Get-Content -LiteralPath $monitorLog })
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $psi
    $started = $process.Start()
    if (-not $started) { throw 'Python fixture failed to start.' }
    $terminationRequested = $false
    $triggerMonitorId = $null
    $timedOut = $false
    if ($Case -eq 'Terminate') {
        $timer = [Diagnostics.Stopwatch]::StartNew()
        while (-not $process.HasExited -and $timer.ElapsedMilliseconds -lt 45000) {
            $newLines = @(if ([IO.File]::Exists($monitorLog)) {
                Get-Content -LiteralPath $monitorLog | Where-Object { $_ -cnotin $beforeMonitorLines }
            })
            $starts = @($newLines | Where-Object { $_ -match (" PID=" + $PID + " MONITOR=mi-[0-9a-f]{13} EVENT=START_REQUEST$") })
            if ($starts.Count -eq 1 -and $starts[0] -match ' MONITOR=(mi-[0-9a-f]{13}) EVENT=START_REQUEST
        $process.Kill($true)
        $process.WaitForExit()
    }
    $exitCode = $process.ExitCode
    $traceRecords = @(if ([IO.File]::Exists($trace)) {
        Get-Content -LiteralPath $trace | ForEach-Object { ConvertFrom-Json -InputObject $_ -DateKind String }
    })
    Stop-MarchSignalNpmBridge -Bridge $bridge
    $result = if (@($bridge.Result).Count -eq 1) { $bridge.Result[0] } else { $null }
    $bridge = $null
    $expected = if ($Case -eq 'Control') { 0 } else { 1 }
    $callbackRecords = @()
    $monitorRecords = @()
    if ($null -ne $result) {
        foreach ($id in @($result.MonitorIds)) {
            if ($id -cnotmatch '^mi-[0-9a-f]{13}$') { throw 'Invalid monitor identifier.' }
            $pattern = 'MONITOR=' + [regex]::Escape($id) + '(?:\s|$)'
            $callbackLog = Join-Path $env:LOCALAPPDATA 'MarchSignal\callback-focus.log'
            $monitorLog = Join-Path $env:LOCALAPPDATA 'MarchSignal\readhost-monitor.log'
            if ([IO.File]::Exists($callbackLog)) {
                $callbackRecords += @(Get-Content -LiteralPath $callbackLog | Where-Object { $_ -match $pattern })
            }
            if ([IO.File]::Exists($monitorLog)) {
                $monitorRecords += @(Get-Content -LiteralPath $monitorLog | Where-Object { $_ -match $pattern })
            }
        }
    }
    $after = MarchSignal status
    $integrity = [pscustomobject]@{
        HandlerUnchanged=[object]::ReferenceEquals($registration,$global:MarchSignalNpxRegistration)
        CandidateUnchanged=($candidate -ceq $global:MarchSignalNpxCandidatePath -and [IO.File]::Exists($candidate))
        CountersUnchanged=($status.NpxLookup.Redirects -eq $after.NpxLookup.Redirects -and $status.NpxLookup.RuntimeIdentityRejections -eq $after.NpxLookup.RuntimeIdentityRejections -and $status.NpxLookup.ChangedFileRejections -eq $after.NpxLookup.ChangedFileRejections)
        Active=$after.NpxLookup.Active
        PathUnchanged=($beforePath -ceq $env:PATH)
        ConfigUnchanged=($configHash -ceq (Get-FileHash -LiteralPath $status.ConfigPath).Hash)
        ProfileUnchanged=($profileHash -ceq (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash)
        NodeOptionsAbsent=(-not (Test-Path Env:NODE_OPTIONS))
        PythonResolutionUnchanged=((Get-Command python -ErrorAction Stop).Path -ceq $resolved.Path)
        ExecutableHashUnchanged=((Get-FileHash -LiteralPath $python).Hash -ceq $pythonHash)
        TemporaryDirectoryRemoved=(-not (Test-Path -LiteralPath $directory))
    }
    $remaining = @(Get-Runspace | Where-Object { $_.Name -like 'MarchSignal.ReadHost.*' -or $_.Name -like 'MarchSignal.Npm.*' -or $_.Name -like 'MarchSignal.PythonTest.*' }).Count
    $expectedEnds = if ($Case -eq 'Terminate') { 0 } else { $expected }
    $expectedActive = if ($Case -eq 'Terminate') { 1 } else { 0 }
    $expectedEvents = if ($Case -eq 'Terminate') { 'READY,BEGIN' } elseif ($expected -eq 0) { 'READY' } else { 'READY,BEGIN,END' }
    $exitAccepted = if ($Case -eq 'Terminate') { $terminationRequested -and $exitCode -ne 0 } else { $exitCode -eq 0 }
    $monitorCleanupVerified = if ($expected -eq 0) { $monitorRecords.Count -eq 0 } else {
        @($monitorRecords | Where-Object { $_ -match ' EVENT=SENT(?:\s|$)' }).Count -ge 1 -and
        @($monitorRecords | Where-Object { $_ -match ' EVENT=REMOVED
    $callbackVerified = @($callbackRecords | Where-Object {
        $_ -match ' KIND=INTERACTION ' -and $_ -match " TARGET_PID=$PID " -and $_ -match ' VERIFIED=True '
    }).Count -gt 0
    $pass = (-not $timedOut -and $exitAccepted -and $null -ne $result -and
        $result.Ready -and $result.BeginCount -eq $expected -and $result.EndCount -eq $expectedEnds -and
        $result.ActiveAtExit -eq $expectedActive -and $result.MonitorStarts -eq $expected -and $result.MonitorStops -eq $expected -and
        @($result.MonitorIds).Count -eq $expected -and $result.StopReason -ceq 'ParentFinished' -and
        $null -eq $result.ErrorType -and (($traceRecords.event -join ',') -ceq $expectedEvents) -and
        ($expected -eq 0 -or $Case -eq 'Terminate' -or $callbackVerified) -and
        ($Case -ne 'Terminate' -or ($triggerMonitorId -ceq $result.MonitorIds[0])) -and
        $monitorCleanupVerified -and
        -not ($integrity.PSObject.Properties.Value -contains $false) -and $remaining -eq 0)
    [pscustomobject]@{
        Case=$Case; ExitCode=$exitCode; TimedOut=$timedOut
        TerminationRequested=$terminationRequested; TriggerMonitorId=$triggerMonitorId; MonitorCleanupVerified=$monitorCleanupVerified
        Trace=@($traceRecords); BridgeResult=$result
        CallbackVerified=$callbackVerified; CallbackRecords=$callbackRecords; MonitorRecords=$monitorRecords
        Integrity=$integrity; RemainingMonitorRunspaces=$remaining; Pass=$pass
    } | ConvertTo-Json -Depth 10
    if (-not $pass) { throw 'Python notification fixture contract not accepted.' }
    Write-Host "PASS: Python notification fixture $Case; operator verifies visibility and hidden input."
} finally {
    try {
        if ($started -and $null -ne $process -and -not $process.HasExited) {
            $process.Kill($true)
            $process.WaitForExit()
        }
    } finally {
        if ($null -ne $process) { $process.Dispose() }
        if ($null -ne $bridge) { Stop-MarchSignalNpmBridge -Bridge $bridge }
        if ($directory -and [IO.Directory]::Exists($directory)) {
            Remove-Item -LiteralPath $directory -Recurse -Force
        }
        $global:LASTEXITCODE = $oldExit
    }
}
) {
                $id = $Matches[1]
                $sent = @($newLines | Where-Object { $_ -match (" PID=" + $PID + " MONITOR=" + $id + " EVENT=SENT(?:\\s|$)") })
                if ($sent.Count -gt 0) {
                    # Only a trace belonging to the process object created here can authorize the test kill.
                    $state = @(Get-Content -LiteralPath $trace | ForEach-Object { ConvertFrom-Json -InputObject $_ -DateKind String })
                    if ($state.Count -ne 2 -or ($state.event -join ',') -cne 'READY,BEGIN' -or
                        $state[0].pid -ne $process.Id -or $state[1].pid -ne $process.Id -or
                        $state[0].id -ne 0 -or $state[1].id -ne 1) { throw 'Termination fixture trace identity mismatch.' }
                    if (-not $process.WaitForExit(2000)) {
                        $process.Kill()
                        $terminationRequested = $true
                        $triggerMonitorId = $id
                        $process.WaitForExit()
                    }
                    break
                }
            }
            $null = $process.WaitForExit(100)
        }
        $timedOut = -not $process.HasExited
    } else {
        $timedOut = -not $process.WaitForExit(180000)
    }
    if ($timedOut) {
        $process.Kill($true)
        $process.WaitForExit()
    }
    $exitCode = $process.ExitCode
    $traceRecords = @(if ([IO.File]::Exists($trace)) {
        Get-Content -LiteralPath $trace | ForEach-Object { ConvertFrom-Json -InputObject $_ -DateKind String }
    })
    Stop-MarchSignalNpmBridge -Bridge $bridge
    $result = if (@($bridge.Result).Count -eq 1) { $bridge.Result[0] } else { $null }
    $bridge = $null
    $expected = if ($Case -eq 'Control') { 0 } else { 1 }
    $callbackRecords = @()
    $monitorRecords = @()
    if ($null -ne $result) {
        foreach ($id in @($result.MonitorIds)) {
            if ($id -cnotmatch '^mi-[0-9a-f]{13}$') { throw 'Invalid monitor identifier.' }
            $pattern = 'MONITOR=' + [regex]::Escape($id) + '(?:\s|$)'
            $callbackLog = Join-Path $env:LOCALAPPDATA 'MarchSignal\callback-focus.log'
            $monitorLog = Join-Path $env:LOCALAPPDATA 'MarchSignal\readhost-monitor.log'
            if ([IO.File]::Exists($callbackLog)) {
                $callbackRecords += @(Get-Content -LiteralPath $callbackLog | Where-Object { $_ -match $pattern })
            }
            if ([IO.File]::Exists($monitorLog)) {
                $monitorRecords += @(Get-Content -LiteralPath $monitorLog | Where-Object { $_ -match $pattern })
            }
        }
    }
    $after = MarchSignal status
    $integrity = [pscustomobject]@{
        HandlerUnchanged=[object]::ReferenceEquals($registration,$global:MarchSignalNpxRegistration)
        CandidateUnchanged=($candidate -ceq $global:MarchSignalNpxCandidatePath -and [IO.File]::Exists($candidate))
        CountersUnchanged=($status.NpxLookup.Redirects -eq $after.NpxLookup.Redirects -and $status.NpxLookup.RuntimeIdentityRejections -eq $after.NpxLookup.RuntimeIdentityRejections -and $status.NpxLookup.ChangedFileRejections -eq $after.NpxLookup.ChangedFileRejections)
        Active=$after.NpxLookup.Active
        PathUnchanged=($beforePath -ceq $env:PATH)
        ConfigUnchanged=($configHash -ceq (Get-FileHash -LiteralPath $status.ConfigPath).Hash)
        ProfileUnchanged=($profileHash -ceq (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash)
        NodeOptionsAbsent=(-not (Test-Path Env:NODE_OPTIONS))
        PythonResolutionUnchanged=((Get-Command python -ErrorAction Stop).Path -ceq $resolved.Path)
        ExecutableHashUnchanged=((Get-FileHash -LiteralPath $python).Hash -ceq $pythonHash)
        TemporaryDirectoryRemoved=(-not (Test-Path -LiteralPath $directory))
    }
    $remaining = @(Get-Runspace | Where-Object { $_.Name -like 'MarchSignal.ReadHost.*' -or $_.Name -like 'MarchSignal.Npm.*' -or $_.Name -like 'MarchSignal.PythonTest.*' }).Count
    $expectedEvents = if ($expected -eq 0) { 'READY' } else { 'READY,BEGIN,END' }
    $callbackVerified = @($callbackRecords | Where-Object {
        $_ -match ' KIND=INTERACTION ' -and $_ -match " TARGET_PID=$PID " -and $_ -match ' VERIFIED=True '
    }).Count -gt 0
    $pass = (-not $timedOut -and $exitCode -eq 0 -and $null -ne $result -and
        $result.Ready -and $result.BeginCount -eq $expected -and $result.EndCount -eq $expected -and
        $result.ActiveAtExit -eq 0 -and $result.MonitorStarts -eq $expected -and $result.MonitorStops -eq $expected -and
        @($result.MonitorIds).Count -eq $expected -and $result.StopReason -ceq 'ParentFinished' -and
        $null -eq $result.ErrorType -and (($traceRecords.event -join ',') -ceq $expectedEvents) -and
        ($expected -eq 0 -or $callbackVerified) -and
        -not ($integrity.PSObject.Properties.Value -contains $false) -and $remaining -eq 0)
    [pscustomobject]@{
        Case=$Case; ExitCode=$exitCode; TimedOut=$timedOut
        Trace=@($traceRecords); BridgeResult=$result
        CallbackVerified=$callbackVerified; CallbackRecords=$callbackRecords; MonitorRecords=$monitorRecords
        Integrity=$integrity; RemainingMonitorRunspaces=$remaining; Pass=$pass
    } | ConvertTo-Json -Depth 10
    if (-not $pass) { throw 'Python notification fixture contract not accepted.' }
    Write-Host "PASS: Python notification fixture $Case; operator verifies visibility and hidden input."
} finally {
    try {
        if ($started -and $null -ne $process -and -not $process.HasExited) {
            $process.Kill($true)
            $process.WaitForExit()
        }
    } finally {
        if ($null -ne $process) { $process.Dispose() }
        if ($null -ne $bridge) { Stop-MarchSignalNpmBridge -Bridge $bridge }
        if ($directory -and [IO.Directory]::Exists($directory)) {
            Remove-Item -LiteralPath $directory -Recurse -Force
        }
        $global:LASTEXITCODE = $oldExit
    }
}
 }).Count -eq 1 -and
        @($monitorRecords | Where-Object { $_ -match ' EVENT=STOPPED
    $callbackVerified = @($callbackRecords | Where-Object {
        $_ -match ' KIND=INTERACTION ' -and $_ -match " TARGET_PID=$PID " -and $_ -match ' VERIFIED=True '
    }).Count -gt 0
    $pass = (-not $timedOut -and $exitCode -eq 0 -and $null -ne $result -and
        $result.Ready -and $result.BeginCount -eq $expected -and $result.EndCount -eq $expected -and
        $result.ActiveAtExit -eq 0 -and $result.MonitorStarts -eq $expected -and $result.MonitorStops -eq $expected -and
        @($result.MonitorIds).Count -eq $expected -and $result.StopReason -ceq 'ParentFinished' -and
        $null -eq $result.ErrorType -and (($traceRecords.event -join ',') -ceq $expectedEvents) -and
        ($expected -eq 0 -or $callbackVerified) -and
        -not ($integrity.PSObject.Properties.Value -contains $false) -and $remaining -eq 0)
    [pscustomobject]@{
        Case=$Case; ExitCode=$exitCode; TimedOut=$timedOut
        Trace=@($traceRecords); BridgeResult=$result
        CallbackVerified=$callbackVerified; CallbackRecords=$callbackRecords; MonitorRecords=$monitorRecords
        Integrity=$integrity; RemainingMonitorRunspaces=$remaining; Pass=$pass
    } | ConvertTo-Json -Depth 10
    if (-not $pass) { throw 'Python notification fixture contract not accepted.' }
    Write-Host "PASS: Python notification fixture $Case; operator verifies visibility and hidden input."
} finally {
    try {
        if ($started -and $null -ne $process -and -not $process.HasExited) {
            $process.Kill($true)
            $process.WaitForExit()
        }
    } finally {
        if ($null -ne $process) { $process.Dispose() }
        if ($null -ne $bridge) { Stop-MarchSignalNpmBridge -Bridge $bridge }
        if ($directory -and [IO.Directory]::Exists($directory)) {
            Remove-Item -LiteralPath $directory -Recurse -Force
        }
        $global:LASTEXITCODE = $oldExit
    }
}
) {
                $id = $Matches[1]
                $sent = @($newLines | Where-Object { $_ -match (" PID=" + $PID + " MONITOR=" + $id + " EVENT=SENT(?:\\s|$)") })
                if ($sent.Count -gt 0) {
                    # Only a trace belonging to the process object created here can authorize the test kill.
                    $state = @(Get-Content -LiteralPath $trace | ForEach-Object { ConvertFrom-Json -InputObject $_ -DateKind String })
                    if ($state.Count -ne 2 -or ($state.event -join ',') -cne 'READY,BEGIN' -or
                        $state[0].pid -ne $process.Id -or $state[1].pid -ne $process.Id -or
                        $state[0].id -ne 0 -or $state[1].id -ne 1) { throw 'Termination fixture trace identity mismatch.' }
                    if (-not $process.WaitForExit(2000)) {
                        $process.Kill()
                        $terminationRequested = $true
                        $triggerMonitorId = $id
                        $process.WaitForExit()
                    }
                    break
                }
            }
            $null = $process.WaitForExit(100)
        }
        $timedOut = -not $process.HasExited
    } else {
        $timedOut = -not $process.WaitForExit(180000)
    }
    if ($timedOut) {
        $process.Kill($true)
        $process.WaitForExit()
    }
    $exitCode = $process.ExitCode
    $traceRecords = @(if ([IO.File]::Exists($trace)) {
        Get-Content -LiteralPath $trace | ForEach-Object { ConvertFrom-Json -InputObject $_ -DateKind String }
    })
    Stop-MarchSignalNpmBridge -Bridge $bridge
    $result = if (@($bridge.Result).Count -eq 1) { $bridge.Result[0] } else { $null }
    $bridge = $null
    $expected = if ($Case -eq 'Control') { 0 } else { 1 }
    $callbackRecords = @()
    $monitorRecords = @()
    if ($null -ne $result) {
        foreach ($id in @($result.MonitorIds)) {
            if ($id -cnotmatch '^mi-[0-9a-f]{13}$') { throw 'Invalid monitor identifier.' }
            $pattern = 'MONITOR=' + [regex]::Escape($id) + '(?:\s|$)'
            $callbackLog = Join-Path $env:LOCALAPPDATA 'MarchSignal\callback-focus.log'
            $monitorLog = Join-Path $env:LOCALAPPDATA 'MarchSignal\readhost-monitor.log'
            if ([IO.File]::Exists($callbackLog)) {
                $callbackRecords += @(Get-Content -LiteralPath $callbackLog | Where-Object { $_ -match $pattern })
            }
            if ([IO.File]::Exists($monitorLog)) {
                $monitorRecords += @(Get-Content -LiteralPath $monitorLog | Where-Object { $_ -match $pattern })
            }
        }
    }
    $after = MarchSignal status
    $integrity = [pscustomobject]@{
        HandlerUnchanged=[object]::ReferenceEquals($registration,$global:MarchSignalNpxRegistration)
        CandidateUnchanged=($candidate -ceq $global:MarchSignalNpxCandidatePath -and [IO.File]::Exists($candidate))
        CountersUnchanged=($status.NpxLookup.Redirects -eq $after.NpxLookup.Redirects -and $status.NpxLookup.RuntimeIdentityRejections -eq $after.NpxLookup.RuntimeIdentityRejections -and $status.NpxLookup.ChangedFileRejections -eq $after.NpxLookup.ChangedFileRejections)
        Active=$after.NpxLookup.Active
        PathUnchanged=($beforePath -ceq $env:PATH)
        ConfigUnchanged=($configHash -ceq (Get-FileHash -LiteralPath $status.ConfigPath).Hash)
        ProfileUnchanged=($profileHash -ceq (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash)
        NodeOptionsAbsent=(-not (Test-Path Env:NODE_OPTIONS))
        PythonResolutionUnchanged=((Get-Command python -ErrorAction Stop).Path -ceq $resolved.Path)
        ExecutableHashUnchanged=((Get-FileHash -LiteralPath $python).Hash -ceq $pythonHash)
        TemporaryDirectoryRemoved=(-not (Test-Path -LiteralPath $directory))
    }
    $remaining = @(Get-Runspace | Where-Object { $_.Name -like 'MarchSignal.ReadHost.*' -or $_.Name -like 'MarchSignal.Npm.*' -or $_.Name -like 'MarchSignal.PythonTest.*' }).Count
    $expectedEvents = if ($expected -eq 0) { 'READY' } else { 'READY,BEGIN,END' }
    $callbackVerified = @($callbackRecords | Where-Object {
        $_ -match ' KIND=INTERACTION ' -and $_ -match " TARGET_PID=$PID " -and $_ -match ' VERIFIED=True '
    }).Count -gt 0
    $pass = (-not $timedOut -and $exitCode -eq 0 -and $null -ne $result -and
        $result.Ready -and $result.BeginCount -eq $expected -and $result.EndCount -eq $expected -and
        $result.ActiveAtExit -eq 0 -and $result.MonitorStarts -eq $expected -and $result.MonitorStops -eq $expected -and
        @($result.MonitorIds).Count -eq $expected -and $result.StopReason -ceq 'ParentFinished' -and
        $null -eq $result.ErrorType -and (($traceRecords.event -join ',') -ceq $expectedEvents) -and
        ($expected -eq 0 -or $callbackVerified) -and
        -not ($integrity.PSObject.Properties.Value -contains $false) -and $remaining -eq 0)
    [pscustomobject]@{
        Case=$Case; ExitCode=$exitCode; TimedOut=$timedOut
        Trace=@($traceRecords); BridgeResult=$result
        CallbackVerified=$callbackVerified; CallbackRecords=$callbackRecords; MonitorRecords=$monitorRecords
        Integrity=$integrity; RemainingMonitorRunspaces=$remaining; Pass=$pass
    } | ConvertTo-Json -Depth 10
    if (-not $pass) { throw 'Python notification fixture contract not accepted.' }
    Write-Host "PASS: Python notification fixture $Case; operator verifies visibility and hidden input."
} finally {
    try {
        if ($started -and $null -ne $process -and -not $process.HasExited) {
            $process.Kill($true)
            $process.WaitForExit()
        }
    } finally {
        if ($null -ne $process) { $process.Dispose() }
        if ($null -ne $bridge) { Stop-MarchSignalNpmBridge -Bridge $bridge }
        if ($directory -and [IO.Directory]::Exists($directory)) {
            Remove-Item -LiteralPath $directory -Recurse -Force
        }
        $global:LASTEXITCODE = $oldExit
    }
}
 }).Count -eq 1 -and
        @($monitorRecords | Where-Object { $_ -match ' EVENT=DISPOSED
    $callbackVerified = @($callbackRecords | Where-Object {
        $_ -match ' KIND=INTERACTION ' -and $_ -match " TARGET_PID=$PID " -and $_ -match ' VERIFIED=True '
    }).Count -gt 0
    $pass = (-not $timedOut -and $exitCode -eq 0 -and $null -ne $result -and
        $result.Ready -and $result.BeginCount -eq $expected -and $result.EndCount -eq $expected -and
        $result.ActiveAtExit -eq 0 -and $result.MonitorStarts -eq $expected -and $result.MonitorStops -eq $expected -and
        @($result.MonitorIds).Count -eq $expected -and $result.StopReason -ceq 'ParentFinished' -and
        $null -eq $result.ErrorType -and (($traceRecords.event -join ',') -ceq $expectedEvents) -and
        ($expected -eq 0 -or $callbackVerified) -and
        -not ($integrity.PSObject.Properties.Value -contains $false) -and $remaining -eq 0)
    [pscustomobject]@{
        Case=$Case; ExitCode=$exitCode; TimedOut=$timedOut
        Trace=@($traceRecords); BridgeResult=$result
        CallbackVerified=$callbackVerified; CallbackRecords=$callbackRecords; MonitorRecords=$monitorRecords
        Integrity=$integrity; RemainingMonitorRunspaces=$remaining; Pass=$pass
    } | ConvertTo-Json -Depth 10
    if (-not $pass) { throw 'Python notification fixture contract not accepted.' }
    Write-Host "PASS: Python notification fixture $Case; operator verifies visibility and hidden input."
} finally {
    try {
        if ($started -and $null -ne $process -and -not $process.HasExited) {
            $process.Kill($true)
            $process.WaitForExit()
        }
    } finally {
        if ($null -ne $process) { $process.Dispose() }
        if ($null -ne $bridge) { Stop-MarchSignalNpmBridge -Bridge $bridge }
        if ($directory -and [IO.Directory]::Exists($directory)) {
            Remove-Item -LiteralPath $directory -Recurse -Force
        }
        $global:LASTEXITCODE = $oldExit
    }
}
) {
                $id = $Matches[1]
                $sent = @($newLines | Where-Object { $_ -match (" PID=" + $PID + " MONITOR=" + $id + " EVENT=SENT(?:\\s|$)") })
                if ($sent.Count -gt 0) {
                    # Only a trace belonging to the process object created here can authorize the test kill.
                    $state = @(Get-Content -LiteralPath $trace | ForEach-Object { ConvertFrom-Json -InputObject $_ -DateKind String })
                    if ($state.Count -ne 2 -or ($state.event -join ',') -cne 'READY,BEGIN' -or
                        $state[0].pid -ne $process.Id -or $state[1].pid -ne $process.Id -or
                        $state[0].id -ne 0 -or $state[1].id -ne 1) { throw 'Termination fixture trace identity mismatch.' }
                    if (-not $process.WaitForExit(2000)) {
                        $process.Kill()
                        $terminationRequested = $true
                        $triggerMonitorId = $id
                        $process.WaitForExit()
                    }
                    break
                }
            }
            $null = $process.WaitForExit(100)
        }
        $timedOut = -not $process.HasExited
    } else {
        $timedOut = -not $process.WaitForExit(180000)
    }
    if ($timedOut) {
        $process.Kill($true)
        $process.WaitForExit()
    }
    $exitCode = $process.ExitCode
    $traceRecords = @(if ([IO.File]::Exists($trace)) {
        Get-Content -LiteralPath $trace | ForEach-Object { ConvertFrom-Json -InputObject $_ -DateKind String }
    })
    Stop-MarchSignalNpmBridge -Bridge $bridge
    $result = if (@($bridge.Result).Count -eq 1) { $bridge.Result[0] } else { $null }
    $bridge = $null
    $expected = if ($Case -eq 'Control') { 0 } else { 1 }
    $callbackRecords = @()
    $monitorRecords = @()
    if ($null -ne $result) {
        foreach ($id in @($result.MonitorIds)) {
            if ($id -cnotmatch '^mi-[0-9a-f]{13}$') { throw 'Invalid monitor identifier.' }
            $pattern = 'MONITOR=' + [regex]::Escape($id) + '(?:\s|$)'
            $callbackLog = Join-Path $env:LOCALAPPDATA 'MarchSignal\callback-focus.log'
            $monitorLog = Join-Path $env:LOCALAPPDATA 'MarchSignal\readhost-monitor.log'
            if ([IO.File]::Exists($callbackLog)) {
                $callbackRecords += @(Get-Content -LiteralPath $callbackLog | Where-Object { $_ -match $pattern })
            }
            if ([IO.File]::Exists($monitorLog)) {
                $monitorRecords += @(Get-Content -LiteralPath $monitorLog | Where-Object { $_ -match $pattern })
            }
        }
    }
    $after = MarchSignal status
    $integrity = [pscustomobject]@{
        HandlerUnchanged=[object]::ReferenceEquals($registration,$global:MarchSignalNpxRegistration)
        CandidateUnchanged=($candidate -ceq $global:MarchSignalNpxCandidatePath -and [IO.File]::Exists($candidate))
        CountersUnchanged=($status.NpxLookup.Redirects -eq $after.NpxLookup.Redirects -and $status.NpxLookup.RuntimeIdentityRejections -eq $after.NpxLookup.RuntimeIdentityRejections -and $status.NpxLookup.ChangedFileRejections -eq $after.NpxLookup.ChangedFileRejections)
        Active=$after.NpxLookup.Active
        PathUnchanged=($beforePath -ceq $env:PATH)
        ConfigUnchanged=($configHash -ceq (Get-FileHash -LiteralPath $status.ConfigPath).Hash)
        ProfileUnchanged=($profileHash -ceq (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash)
        NodeOptionsAbsent=(-not (Test-Path Env:NODE_OPTIONS))
        PythonResolutionUnchanged=((Get-Command python -ErrorAction Stop).Path -ceq $resolved.Path)
        ExecutableHashUnchanged=((Get-FileHash -LiteralPath $python).Hash -ceq $pythonHash)
        TemporaryDirectoryRemoved=(-not (Test-Path -LiteralPath $directory))
    }
    $remaining = @(Get-Runspace | Where-Object { $_.Name -like 'MarchSignal.ReadHost.*' -or $_.Name -like 'MarchSignal.Npm.*' -or $_.Name -like 'MarchSignal.PythonTest.*' }).Count
    $expectedEvents = if ($expected -eq 0) { 'READY' } else { 'READY,BEGIN,END' }
    $callbackVerified = @($callbackRecords | Where-Object {
        $_ -match ' KIND=INTERACTION ' -and $_ -match " TARGET_PID=$PID " -and $_ -match ' VERIFIED=True '
    }).Count -gt 0
    $pass = (-not $timedOut -and $exitCode -eq 0 -and $null -ne $result -and
        $result.Ready -and $result.BeginCount -eq $expected -and $result.EndCount -eq $expected -and
        $result.ActiveAtExit -eq 0 -and $result.MonitorStarts -eq $expected -and $result.MonitorStops -eq $expected -and
        @($result.MonitorIds).Count -eq $expected -and $result.StopReason -ceq 'ParentFinished' -and
        $null -eq $result.ErrorType -and (($traceRecords.event -join ',') -ceq $expectedEvents) -and
        ($expected -eq 0 -or $callbackVerified) -and
        -not ($integrity.PSObject.Properties.Value -contains $false) -and $remaining -eq 0)
    [pscustomobject]@{
        Case=$Case; ExitCode=$exitCode; TimedOut=$timedOut
        Trace=@($traceRecords); BridgeResult=$result
        CallbackVerified=$callbackVerified; CallbackRecords=$callbackRecords; MonitorRecords=$monitorRecords
        Integrity=$integrity; RemainingMonitorRunspaces=$remaining; Pass=$pass
    } | ConvertTo-Json -Depth 10
    if (-not $pass) { throw 'Python notification fixture contract not accepted.' }
    Write-Host "PASS: Python notification fixture $Case; operator verifies visibility and hidden input."
} finally {
    try {
        if ($started -and $null -ne $process -and -not $process.HasExited) {
            $process.Kill($true)
            $process.WaitForExit()
        }
    } finally {
        if ($null -ne $process) { $process.Dispose() }
        if ($null -ne $bridge) { Stop-MarchSignalNpmBridge -Bridge $bridge }
        if ($directory -and [IO.Directory]::Exists($directory)) {
            Remove-Item -LiteralPath $directory -Recurse -Force
        }
        $global:LASTEXITCODE = $oldExit
    }
}
 }).Count -eq 1
    }
    $callbackVerified = @($callbackRecords | Where-Object {
        $_ -match ' KIND=INTERACTION ' -and $_ -match " TARGET_PID=$PID " -and $_ -match ' VERIFIED=True '
    }).Count -gt 0
    $pass = (-not $timedOut -and $exitCode -eq 0 -and $null -ne $result -and
        $result.Ready -and $result.BeginCount -eq $expected -and $result.EndCount -eq $expected -and
        $result.ActiveAtExit -eq 0 -and $result.MonitorStarts -eq $expected -and $result.MonitorStops -eq $expected -and
        @($result.MonitorIds).Count -eq $expected -and $result.StopReason -ceq 'ParentFinished' -and
        $null -eq $result.ErrorType -and (($traceRecords.event -join ',') -ceq $expectedEvents) -and
        ($expected -eq 0 -or $callbackVerified) -and
        -not ($integrity.PSObject.Properties.Value -contains $false) -and $remaining -eq 0)
    [pscustomobject]@{
        Case=$Case; ExitCode=$exitCode; TimedOut=$timedOut
        Trace=@($traceRecords); BridgeResult=$result
        CallbackVerified=$callbackVerified; CallbackRecords=$callbackRecords; MonitorRecords=$monitorRecords
        Integrity=$integrity; RemainingMonitorRunspaces=$remaining; Pass=$pass
    } | ConvertTo-Json -Depth 10
    if (-not $pass) { throw 'Python notification fixture contract not accepted.' }
    Write-Host "PASS: Python notification fixture $Case; operator verifies visibility and hidden input."
} finally {
    try {
        if ($started -and $null -ne $process -and -not $process.HasExited) {
            $process.Kill($true)
            $process.WaitForExit()
        }
    } finally {
        if ($null -ne $process) { $process.Dispose() }
        if ($null -ne $bridge) { Stop-MarchSignalNpmBridge -Bridge $bridge }
        if ($directory -and [IO.Directory]::Exists($directory)) {
            Remove-Item -LiteralPath $directory -Recurse -Force
        }
        $global:LASTEXITCODE = $oldExit
    }
}
) {
                $id = $Matches[1]
                $sent = @($newLines | Where-Object { $_ -match (" PID=" + $PID + " MONITOR=" + $id + " EVENT=SENT(?:\\s|$)") })
                if ($sent.Count -gt 0) {
                    # Only a trace belonging to the process object created here can authorize the test kill.
                    $state = @(Get-Content -LiteralPath $trace | ForEach-Object { ConvertFrom-Json -InputObject $_ -DateKind String })
                    if ($state.Count -ne 2 -or ($state.event -join ',') -cne 'READY,BEGIN' -or
                        $state[0].pid -ne $process.Id -or $state[1].pid -ne $process.Id -or
                        $state[0].id -ne 0 -or $state[1].id -ne 1) { throw 'Termination fixture trace identity mismatch.' }
                    if (-not $process.WaitForExit(2000)) {
                        $process.Kill()
                        $terminationRequested = $true
                        $triggerMonitorId = $id
                        $process.WaitForExit()
                    }
                    break
                }
            }
            $null = $process.WaitForExit(100)
        }
        $timedOut = -not $process.HasExited
    } else {
        $timedOut = -not $process.WaitForExit(180000)
    }
    if ($timedOut) {
        $process.Kill($true)
        $process.WaitForExit()
    }
    $exitCode = $process.ExitCode
    $traceRecords = @(if ([IO.File]::Exists($trace)) {
        Get-Content -LiteralPath $trace | ForEach-Object { ConvertFrom-Json -InputObject $_ -DateKind String }
    })
    Stop-MarchSignalNpmBridge -Bridge $bridge
    $result = if (@($bridge.Result).Count -eq 1) { $bridge.Result[0] } else { $null }
    $bridge = $null
    $expected = if ($Case -eq 'Control') { 0 } else { 1 }
    $callbackRecords = @()
    $monitorRecords = @()
    if ($null -ne $result) {
        foreach ($id in @($result.MonitorIds)) {
            if ($id -cnotmatch '^mi-[0-9a-f]{13}$') { throw 'Invalid monitor identifier.' }
            $pattern = 'MONITOR=' + [regex]::Escape($id) + '(?:\s|$)'
            $callbackLog = Join-Path $env:LOCALAPPDATA 'MarchSignal\callback-focus.log'
            $monitorLog = Join-Path $env:LOCALAPPDATA 'MarchSignal\readhost-monitor.log'
            if ([IO.File]::Exists($callbackLog)) {
                $callbackRecords += @(Get-Content -LiteralPath $callbackLog | Where-Object { $_ -match $pattern })
            }
            if ([IO.File]::Exists($monitorLog)) {
                $monitorRecords += @(Get-Content -LiteralPath $monitorLog | Where-Object { $_ -match $pattern })
            }
        }
    }
    $after = MarchSignal status
    $integrity = [pscustomobject]@{
        HandlerUnchanged=[object]::ReferenceEquals($registration,$global:MarchSignalNpxRegistration)
        CandidateUnchanged=($candidate -ceq $global:MarchSignalNpxCandidatePath -and [IO.File]::Exists($candidate))
        CountersUnchanged=($status.NpxLookup.Redirects -eq $after.NpxLookup.Redirects -and $status.NpxLookup.RuntimeIdentityRejections -eq $after.NpxLookup.RuntimeIdentityRejections -and $status.NpxLookup.ChangedFileRejections -eq $after.NpxLookup.ChangedFileRejections)
        Active=$after.NpxLookup.Active
        PathUnchanged=($beforePath -ceq $env:PATH)
        ConfigUnchanged=($configHash -ceq (Get-FileHash -LiteralPath $status.ConfigPath).Hash)
        ProfileUnchanged=($profileHash -ceq (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash)
        NodeOptionsAbsent=(-not (Test-Path Env:NODE_OPTIONS))
        PythonResolutionUnchanged=((Get-Command python -ErrorAction Stop).Path -ceq $resolved.Path)
        ExecutableHashUnchanged=((Get-FileHash -LiteralPath $python).Hash -ceq $pythonHash)
        TemporaryDirectoryRemoved=(-not (Test-Path -LiteralPath $directory))
    }
    $remaining = @(Get-Runspace | Where-Object { $_.Name -like 'MarchSignal.ReadHost.*' -or $_.Name -like 'MarchSignal.Npm.*' -or $_.Name -like 'MarchSignal.PythonTest.*' }).Count
    $expectedEvents = if ($expected -eq 0) { 'READY' } else { 'READY,BEGIN,END' }
    $callbackVerified = @($callbackRecords | Where-Object {
        $_ -match ' KIND=INTERACTION ' -and $_ -match " TARGET_PID=$PID " -and $_ -match ' VERIFIED=True '
    }).Count -gt 0
    $pass = (-not $timedOut -and $exitCode -eq 0 -and $null -ne $result -and
        $result.Ready -and $result.BeginCount -eq $expected -and $result.EndCount -eq $expected -and
        $result.ActiveAtExit -eq 0 -and $result.MonitorStarts -eq $expected -and $result.MonitorStops -eq $expected -and
        @($result.MonitorIds).Count -eq $expected -and $result.StopReason -ceq 'ParentFinished' -and
        $null -eq $result.ErrorType -and (($traceRecords.event -join ',') -ceq $expectedEvents) -and
        ($expected -eq 0 -or $callbackVerified) -and
        -not ($integrity.PSObject.Properties.Value -contains $false) -and $remaining -eq 0)
    [pscustomobject]@{
        Case=$Case; ExitCode=$exitCode; TimedOut=$timedOut
        Trace=@($traceRecords); BridgeResult=$result
        CallbackVerified=$callbackVerified; CallbackRecords=$callbackRecords; MonitorRecords=$monitorRecords
        Integrity=$integrity; RemainingMonitorRunspaces=$remaining; Pass=$pass
    } | ConvertTo-Json -Depth 10
    if (-not $pass) { throw 'Python notification fixture contract not accepted.' }
    Write-Host "PASS: Python notification fixture $Case; operator verifies visibility and hidden input."
} finally {
    try {
        if ($started -and $null -ne $process -and -not $process.HasExited) {
            $process.Kill($true)
            $process.WaitForExit()
        }
    } finally {
        if ($null -ne $process) { $process.Dispose() }
        if ($null -ne $bridge) { Stop-MarchSignalNpmBridge -Bridge $bridge }
        if ($directory -and [IO.Directory]::Exists($directory)) {
            Remove-Item -LiteralPath $directory -Recurse -Force
        }
        $global:LASTEXITCODE = $oldExit
    }
}
