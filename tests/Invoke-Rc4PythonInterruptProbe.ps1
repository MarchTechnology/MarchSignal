# M4-D2-D2-B2-E2: actual Ctrl+C on installed launcher in a disposable console.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Run','Audit')][string]$Phase,
    [int]$MainPid=0
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$oldExit = $global:LASTEXITCODE
if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or
    [Console]::IsInputRedirected -or [Console]::IsOutputRedirected -or [Console]::IsErrorRedirected) {
    throw 'Standalone Windows console required.'
}
function Get-InterruptStatus {
    $s = MarchSignal status
    if ($s.Version -cne '1.3.0-rc.4' -or -not $s.Enabled -or -not $s.InteractionEnabled -or
        -not $s.PythonIntegrationEnabled -or -not $s.PythonLauncherAvailable -or -not $s.NpxLookup.Active -or
        -not $s.NpmProfileCooperative -or -not $s.GitHookActive -or -not $s.ReadHostHookActive -or
        -not $s.CompletionHookActive -or $s.HostApartment -ne 'STA' -or $s.LegacyProtocolRegistered -or
        (Test-Path Env:NODE_OPTIONS) -or (Test-Path Env:MARCHSIGNAL_PYTHON_TRACE) -or $env:CI) {
        throw 'Expected clean opt-in rc.4.'
    }
    $launcher = Get-Command Invoke-MarchSignalPython -CommandType Function -ErrorAction Stop
    if ($launcher.ScriptBlock.File -ine (Join-Path $global:MarchSignalRoot 'PythonIntegration.ps1')) {
        throw 'Installed launcher ownership mismatch.'
    }
    $s
}
function Get-InterruptRunspaceCount {
    @(Get-Runspace | Where-Object { $_.Name -like 'MarchSignal.ReadHost.*' -or $_.Name -like 'MarchSignal.Npm.*' -or $_.Name -like 'MarchSignal.Python*' }).Count
}
function Get-InterruptLog([string]$Name) {
    $file = Join-Path $env:LOCALAPPDATA ('MarchSignal\' + $Name)
    if ([IO.File]::Exists($file)) { Get-Content -LiteralPath $file }
}
function Get-InterruptIdentity {
    $primary = Join-Path $HOME '.platformio\penv\Scripts\python.exe'
    $base = Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312\python.exe'
    $resolved = Get-Command python -ErrorAction Stop
    if ($resolved.CommandType -ne 'Application' -or $resolved.Path -ine $primary) { throw 'Primary Python resolution changed.' }
    foreach ($path in @($primary,$base)) {
        $item = Get-Item -LiteralPath $path -Force
        if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            $item.VersionInfo.ProductVersion -ne '3.12.7') { throw 'Python executable identity changed.' }
    }
    $primaryHash = (Get-FileHash -LiteralPath $primary).Hash
    $baseHash = (Get-FileHash -LiteralPath $base).Hash
    if ($primaryHash -cne '137C474A645A9471AB3A369084E7CD573CD8B7FF8F81CB85363FFFDF5904106C' -or
        $baseHash -cne 'CA60CF785B2314A6D6599ECED15BDF094E6DB171BEC996B97A70B995942C3C37') { throw 'Python executable hash changed.' }
    @{ Primary=$primary; Base=$base; PrimaryHash=$primaryHash; BaseHash=$baseHash }
}
try {
    $status = Get-InterruptStatus
    $identity = Get-InterruptIdentity
    foreach ($name in @('PythonIntegration.ps1','MarchSignalPython.py','NpmMonitor.ps1','NpmTraceState.ps1')) {
        if ((Get-FileHash -LiteralPath (Join-Path $root $name)).Hash -cne
            (Get-FileHash -LiteralPath (Join-Path $global:MarchSignalRoot $name)).Hash) { throw "Installed file differs: $name" }
    }
    if ($Phase -eq 'Run') {
        if ($MainPid -le 0 -or $MainPid -eq $PID -or $global:MarchSignalRc4InterruptCheckpoint) {
            throw 'Use a new disposable session and specify the main PowerShell PID. Do not overwrite evidence.'
        }
        $main = Get-Process -Id $MainPid -ErrorAction Stop
        if ($main.ProcessName -ine 'pwsh') { throw 'Main process is not pwsh.' }
        if (-not ('MarchSignalTests.ConsoleMembership' -as [type])) {
            Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;
namespace MarchSignalTests {
    public static class ConsoleMembership {
        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern uint GetConsoleProcessList([Out] uint[] processes, uint count);
    }
}
'@
        }
        $ids = [uint32[]]::new(256)
        $count = [MarchSignalTests.ConsoleMembership]::GetConsoleProcessList($ids,[uint32]$ids.Length)
        if ($count -eq 0 -or $count -gt $ids.Length) { throw 'Unable to verify console membership.' }
        $members = @($ids[0..([int]$count-1)])
        if ($PID -notin $members -or $MainPid -in $members) { throw 'Main session is not isolated from Ctrl+C.' }
        if ((Get-InterruptRunspaceCount) -ne 0) { throw 'Interaction runspaces already active.' }
        $work = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal interrupt ' + [guid]::NewGuid().ToString('N'))
        $null = [IO.Directory]::CreateDirectory($work)
        Copy-Item -LiteralPath (Join-Path $global:MarchSignalRoot 'MarchSignalPython.py') -Destination $work
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'PythonInstalledInterruptProbe.py') -Destination $work
        $envBefore = @{}
        foreach ($name in @('PYTHONPATH','PYTHONHOME','PYTHONSTARTUP','VIRTUAL_ENV','MARCHSIGNAL_PYTHON_TRACE','NODE_OPTIONS')) {
            $envBefore[$name] = [Environment]::GetEnvironmentVariable($name,'Process')
        }
        $global:MarchSignalRc4InterruptCheckpoint = @{
            ParentPid=$PID; MainPid=$MainPid; MainTicks=$main.StartTime.ToUniversalTime().Ticks.ToString()
            Work=$work; Evidence=@{}; Registration=$global:MarchSignalNpxRegistration
            Candidate=$global:MarchSignalNpxCandidatePath; Status=$status; Path=$env:PATH
            ProfileHash=(Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash
            ConfigHash=(Get-FileHash -LiteralPath $status.ConfigPath).Hash
            Identity=$identity; Environment=$envBefore; MonitorLines=@(Get-InterruptLog 'readhost-monitor.log')
            CallbackLines=@(Get-InterruptLog 'callback-focus.log'); ExitSentinel=73; ObservedExit=$null
        }
        $checkpoint = $global:MarchSignalRc4InterruptCheckpoint
        Write-Host "Main PID $MainPid is outside this console. Disposable PID $PID. Evidence directory: $work"
        Push-Location $work
        try {
            $global:LASTEXITCODE = $checkpoint.ExitSentinel
            Invoke-MarchSignalPython -PythonExe $identity.Base -ScriptPath (Join-Path $work 'PythonInstalledInterruptProbe.py') -NoBytecode -TimeoutSeconds 180 -Evidence $checkpoint.Evidence
            $checkpoint.ObservedExit = $LASTEXITCODE
        } finally {
            Pop-Location
        }
        Write-Host 'Run the separate Audit phase now. Do not repeat the interrupt.'
        return
    }
    $checkpoint = $global:MarchSignalRc4InterruptCheckpoint
    if ($null -eq $checkpoint -or $checkpoint.ParentPid -ne $PID) { throw 'No interrupt checkpoint in this session.' }
    $evidence = $checkpoint.Evidence
    $resultPath = Join-Path $checkpoint.Work 'interrupt-result.json'
    $record = $null
    if ([IO.File]::Exists($resultPath) -and ([IO.FileInfo]::new($resultPath)).Length -le 4096) {
        try { $record = Get-Content -LiteralPath $resultPath -Raw | ConvertFrom-Json -ErrorAction Stop } catch {}
    }
    $marker = Join-Path $checkpoint.Work 'invocation.marker'
    $once = [IO.File]::Exists($marker) -and ([IO.File]::ReadAllText($marker).Trim() -ceq 'once')
    $trace = @($evidence.Trace | Where-Object { $null -ne $_ })
    $tracePids = @($trace | ForEach-Object { $_.pid } | Sort-Object -Unique)
    $tracePass = ($trace.Count -eq 3 -and ($trace.event -join ',') -ceq 'READY,BEGIN,END' -and
        ($trace.id -join ',') -ceq '0,1,1' -and $tracePids.Count -eq 1 -and $tracePids[0] -gt 0 -and $tracePids[0] -ne $PID)
    $fixturePass = ($null -ne $record -and $record.Case -ceq 'Interrupt' -and $record.Outcome -ceq 'KeyboardInterrupt' -and
        $tracePass -and $record.ChildPid -eq $tracePids[0] -and $record.OriginalCallablesUnchanged -eq $true -and
        $record.ContextConsumed -eq $true -and $record.TraceFailed -eq $false -and $record.SiteLoaded -eq $true -and
        $record.DirectLoader -ceq 'SourceFileLoader' -and $record.DirectPackageNone -eq $true)
    $childExited = $tracePass -and $null -eq (Get-Process -Id $tracePids[0] -ErrorAction Ignore)
    $bridge = $evidence.BridgeResult
    $ids = @($bridge.MonitorIds | Where-Object { $null -ne $_ })
    $bridgePass = ($evidence.Mode -ceq 'Bridge' -and $bridge.Ready -eq $true -and
        $bridge.BeginCount -eq 1 -and $bridge.EndCount -eq 1 -and $bridge.ActiveAtExit -eq 0 -and
        $bridge.MonitorStarts -eq 1 -and $bridge.MonitorStops -eq 1 -and $bridge.StopReason -ceq 'ParentFinished' -and
        $null -eq $bridge.ErrorType -and $ids.Count -eq 1 -and $ids[0] -cmatch '^mi-[0-9a-f]{13}$')
    $newMonitor = @(Get-InterruptLog 'readhost-monitor.log' | Where-Object {
        $_ -cnotin $checkpoint.MonitorLines -and $_ -match " PID=$PID MONITOR=mi-[0-9a-f]{13} EVENT="
    })
    $newCallback = @(Get-InterruptLog 'callback-focus.log' | Where-Object {
        $_ -cnotin $checkpoint.CallbackLines -and $_ -match " TARGET_PID=$PID "
    })
    $monitorIds = @($newMonitor | ForEach-Object { if ($_ -match ' MONITOR=(mi-[0-9a-f]{13}) ') { $Matches[1] } } | Sort-Object -Unique)
    $callbackPass = $false
    $cleanupPass = $false
    if ($bridgePass -and $monitorIds.Count -eq 1 -and $monitorIds[0] -ceq $ids[0]) {
        $pattern = ' MONITOR=' + [regex]::Escape($ids[0]) + '(?:\s|$)'
        $targets = @($newMonitor | ForEach-Object { if ($_ -match ' TARGET_HWND=([0-9]+) ') { $Matches[1] } } | Sort-Object -Unique)
        if ($targets.Count -eq 1) {
            $callbackPass = @($newCallback | Where-Object {
                $_ -match $pattern -and $_ -match " TARGET_HWND=$($targets[0]) " -and
                $_ -match ' KIND=INTERACTION ' -and $_ -match ' VERIFIED=True '
            }).Count -gt 0
        }
        $cleanupPass = @($newMonitor | Where-Object { $_ -match ' EVENT=SENT(?:\s|$)' }).Count -ge 1 -and
            @($newMonitor | Where-Object { $_ -match ' EVENT=REMOVED$' }).Count -eq 1 -and
            @($newMonitor | Where-Object { $_ -match ' EVENT=STOPPED$' }).Count -eq 1 -and
            @($newMonitor | Where-Object { $_ -match ' EVENT=DISPOSED$' }).Count -eq 1
    }
    $main = Get-Process -Id $checkpoint.MainPid -ErrorAction Ignore
    $mainAlive = $null -ne $main -and $main.StartTime.ToUniversalTime().Ticks.ToString() -ceq $checkpoint.MainTicks
    $envUnchanged = $true
    foreach ($name in $checkpoint.Environment.Keys) {
        if ($checkpoint.Environment[$name] -cne [Environment]::GetEnvironmentVariable($name,'Process')) { $envUnchanged = $false }
    }
    $integrity = [pscustomobject]@{
        HandlerUnchanged=[object]::ReferenceEquals($checkpoint.Registration,$global:MarchSignalNpxRegistration)
        CandidateUnchanged=($checkpoint.Candidate -ceq $global:MarchSignalNpxCandidatePath -and [IO.File]::Exists($checkpoint.Candidate))
        CountersUnchanged=($checkpoint.Status.NpxLookup.Redirects -eq $status.NpxLookup.Redirects -and $checkpoint.Status.NpxLookup.RuntimeIdentityRejections -eq $status.NpxLookup.RuntimeIdentityRejections -and $checkpoint.Status.NpxLookup.ChangedFileRejections -eq $status.NpxLookup.ChangedFileRejections)
        Active=$status.NpxLookup.Active
        PathUnchanged=($checkpoint.Path -ceq $env:PATH)
        ProfileUnchanged=($checkpoint.ProfileHash -ceq (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash)
        ConfigUnchanged=($checkpoint.ConfigHash -ceq (Get-FileHash -LiteralPath $status.ConfigPath).Hash)
        NodeOptionsAbsent=(-not (Test-Path Env:NODE_OPTIONS))
        PythonResolutionUnchanged=($identity.Primary -ceq $checkpoint.Identity.Primary)
        ExecutableHashesUnchanged=($identity.PrimaryHash -ceq $checkpoint.Identity.PrimaryHash -and $identity.BaseHash -ceq $checkpoint.Identity.BaseHash)
        ParentEnvironmentUnchanged=$envUnchanged
        BridgeTemporaryDirectoryRemoved=($evidence.TemporaryDirectoryRemoved -eq $true)
    }
    $remaining = Get-InterruptRunspaceCount
    # A canceled parent pipeline may not capture the child exit code. Do not invent one.
    $exitPass = if ($null -ne $checkpoint.ObservedExit) {
        $checkpoint.ObservedExit -eq 0 -and $evidence.ExitCode -eq 0
    } else {
        ($null -eq $evidence.ExitCode -and $oldExit -eq $checkpoint.ExitSentinel) -or
        ($null -ne $evidence.ExitCode -and $evidence.ExitCode -eq 0 -and $oldExit -eq 0)
    }
    $pass = ($once -and $fixturePass -and $childExited -and $bridgePass -and $callbackPass -and $cleanupPass -and
        $mainAlive -and $exitPass -and $remaining -eq 0 -and -not ($integrity.PSObject.Properties.Value -contains $false))
    $workRemoved = $false
    if ($pass) {
        Remove-Item -LiteralPath $checkpoint.Work -Recurse -Force
        $workRemoved = -not [IO.Directory]::Exists($checkpoint.Work)
        $pass = $pass -and $workRemoved
    }
    [pscustomobject]@{
        Case='InterruptAudit'; ParentPid=$PID; MainPid=$checkpoint.MainPid; MainSessionAlive=$mainAlive
        FixtureResult=$record; SingleInvocationMarker=$once; NativeKeyboardInterruptVerified=$fixturePass
        TraceChildExited=$childExited; TraceVerified=$tracePass; LauncherEvidence=$evidence; BridgePass=$bridgePass
        ParentReturnedNormally=($null -ne $checkpoint.ObservedExit); ObservedExit=$checkpoint.ObservedExit
        LastExitBeforeAudit=$oldExit; ExitContractVerified=$exitPass; CallbackVerified=$callbackPass
        CallbackRecords=$newCallback; MonitorRecords=$newMonitor; MonitorCleanupVerified=$cleanupPass
        Integrity=$integrity; RemainingMonitorRunspaces=$remaining; FixtureDirectoryRemoved=$workRemoved
        EvidenceDirectory=$checkpoint.Work; Pass=$pass
    } | ConvertTo-Json -Depth 12
    if (-not $pass) { throw 'Installed interrupt contract not accepted; evidence retained. Do not retry blindly.' }
    $global:MarchSignalRc4InterruptCheckpoint = $null
    Write-Host 'PASS: Installed native Ctrl+C and recovery audit.'
} finally {
    if ($Phase -eq 'Audit') { $global:LASTEXITCODE = $oldExit }
}
