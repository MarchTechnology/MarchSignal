# Cooperative npm bridge; never reads CLI terminal streams or answers.
param(
    [Parameter(Mandatory)][string]$InstalledRoot,
    [Parameter(Mandatory)][string]$Token,
    [Parameter(Mandatory)][string]$TracePath,
    [Parameter(Mandatory)][Threading.ManualResetEventSlim]$StopSignal,
    [Parameter(Mandatory)][Threading.ManualResetEventSlim]$ReadySignal
)
$ErrorActionPreference = 'Stop'
$monitor = $null
$monitorEventId = 0
$previousLines = @()
$activeAtExit = 0
$starts = 0
$stops = 0
$readyObserved = $false
$beginCount = 0
$endCount = 0
$monitorIds = [System.Collections.Generic.List[string]]::new()
$errorType = $null
$stopReason = 'ParentFinished'
try {
    . (Join-Path $PSScriptRoot 'NpmTraceState.ps1')
    . (Join-Path $InstalledRoot 'Interaction.ps1')
    . (Join-Path $InstalledRoot 'ReadHost.ps1')
    $global:MarchSignalRoot = $InstalledRoot
    $global:MarchSignalSessionToken = $Token
    $global:MarchSignalConfig = Get-MarchSignalConfig
    if (-not $global:MarchSignalConfig.Enabled -or -not $global:MarchSignalConfig.InteractionEnabled) { throw 'Bridge disabled by installed configuration.' }
    if (-not [MarchSignal.DirectToast103]::Registered) { throw 'Parent registrar not initialized.' }
    $ReadySignal.Set()
    do {
        $snapshot = $null
        if ([IO.File]::Exists($TracePath)) {
            try {
                if ([IO.FileInfo]::new($TracePath).Length -gt 16384) { throw 'Trace exceeds diagnostic limit.' }
                $snapshot = [IO.File]::ReadAllText($TracePath)
            } catch [IO.IOException] {}
        }
        if ($null -ne $snapshot) {
            $state = Get-MarchSignalNpmTraceState -Snapshot $snapshot -PreviousLines $previousLines
            $previousLines = $state.Lines
            $readyObserved = ($state.ProcessId -gt 0)
            $beginCount = $state.BeginCount
            $endCount = $state.EndCount
            $activeAtExit = $state.ActiveId
            $transition = Get-MarchSignalNpmMonitorTransition -MonitorId $monitorEventId -ActiveId $state.ActiveId -ParentFinished $StopSignal.IsSet
            if ($transition.Stop) {
                Stop-MarchSignalReadHostMonitor -Monitor $monitor
                $monitor = $null
                $monitorEventId = 0
                $stops++
            }
            if ($transition.StartId -ne 0 -and -not $StopSignal.IsSet) {
                $monitor = Start-MarchSignalReadHostMonitor -Kind Interaction
                if ($null -eq $monitor) { throw 'Interaction monitor did not initialize.' }
                $monitorEventId = $transition.StartId
                $starts++
                $monitorIds.Add([string]$monitor.Id)
            }
        } elseif ($previousLines.Count -gt 0 -and -not [IO.File]::Exists($TracePath)) {
            throw 'Observed trace disappeared.'
        }
        if ($StopSignal.IsSet) { break }
        $null = $StopSignal.Wait(50)
    } while ($true)
} catch {
    $errorType = $_.Exception.GetType().Name
    $stopReason = 'BridgeError'
} finally {
    if ($null -ne $monitor) {
        Stop-MarchSignalReadHostMonitor -Monitor $monitor
        $stops++
    }
}
[pscustomobject]@{
    Ready = $readyObserved
    BeginCount = $beginCount
    EndCount = $endCount
    ActiveAtExit = $activeAtExit
    MonitorStarts = $starts
    MonitorStops = $stops
    MonitorIds = @($monitorIds.ToArray())
    StopReason = $stopReason
    ErrorType = $errorType
}
