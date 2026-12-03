# Test-only bridge; never reads CLI terminal streams or answers.
param(
    [Parameter(Mandatory)][string]$InstalledRoot,
    [Parameter(Mandatory)][string]$Token,
    [Parameter(Mandatory)][string]$TracePath,
    [Parameter(Mandatory)][Threading.ManualResetEventSlim]$StopSignal,
    [Parameter(Mandatory)][Threading.ManualResetEventSlim]$ReadySignal
)
$ErrorActionPreference = 'Stop'
$monitor = $null
$starts = 0
$stops = 0
$beginCount = 0
$endCount = 0
$monitorIds = [System.Collections.Generic.List[string]]::new()
$errorType = $null
$stopReason = 'ParentFinished'
try {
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
            $lines = $snapshot -split "\r?\n"
            $events = @()
            for ($i=0; $i -lt $lines.Count-1; $i++) {
                if ($lines[$i]) { $events += ConvertFrom-Json -InputObject $lines[$i] -AsHashtable }
            }
            if ($events.Count -gt 3) { throw 'Unexpected fixture event count.' }
            if ($events.Count -gt 0) {
                $first = $events[0]
                if ($first.event -cne 'READY' -or $first.id -ne 0 -or $first.pid -le 0) { throw 'Invalid READY record.' }
                if ($events.Count -gt 1) {
                    $second = $events[1]
                    if ($second.event -cne 'BEGIN' -or $second.id -ne 1 -or $second.pid -ne $first.pid) { throw 'Invalid BEGIN record.' }
                    $beginCount = 1
                }
                if ($events.Count -gt 2) {
                    $third = $events[2]
                    if ($third.event -cne 'END' -or $third.id -ne 1 -or $third.pid -ne $first.pid) { throw 'Invalid END record.' }
                    $endCount = 1
                }
                # Do not create a late monitor for a completed prompt.
                if ($beginCount -eq 1 -and $endCount -eq 0 -and -not $StopSignal.IsSet -and $starts -eq 0) {
                    $monitor = Start-MarchSignalReadHostMonitor -Kind Interaction
                    if ($null -eq $monitor) { throw 'Stable monitor did not initialize.' }
                    $starts++
                    $monitorIds.Add([string]$monitor.Id)
                }
                if ($endCount -eq 1 -and $null -ne $monitor) {
                    Stop-MarchSignalReadHostMonitor -Monitor $monitor
                    $monitor = $null
                    $stops++
                }
            }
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
    BeginCount = $beginCount
    EndCount = $endCount
    MonitorStarts = $starts
    MonitorStops = $stops
    MonitorIds = @($monitorIds.ToArray())
    StopReason = $stopReason
    ErrorType = $errorType
}
