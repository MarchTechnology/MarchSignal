# Test-only bounded parser for an append-only, single-process prompt trace.
# Never read terminal streams or carry prompt text or answers.
function Get-NpmProbeTraceState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Snapshot,
        [AllowEmptyCollection()][string[]]$PreviousLines = @()
    )
    if ($Snapshot.Length -gt 16384) { throw 'Trace exceeds diagnostic limit.' }
    $parts = $Snapshot -split "\r?\n"
    # Only complete newline-terminated records are eligible.
    $lines = @()
    if ($parts.Count -gt 1) { $lines = @($parts[0..($parts.Count - 2)]) }
    if ($lines.Count -gt 129 -or $lines.Count -lt $PreviousLines.Count) {
        throw 'Trace count invalid or truncated.'
    }
    for ($i=0; $i -lt $PreviousLines.Count; $i++) {
        if ($lines[$i] -cne $PreviousLines[$i]) { throw 'Trace prefix changed.' }
    }
    $processId = 0
    $begins = 0
    $ends = 0
    $activeId = 0
    for ($i=0; $i -lt $lines.Count; $i++) {
        if ([string]::IsNullOrWhiteSpace($lines[$i])) { throw 'Empty trace record.' }
        $e = ConvertFrom-Json -InputObject $lines[$i] -AsHashtable -DateKind String -ErrorAction Stop
        if ($e -isnot [System.Collections.IDictionary] -or $e.Count -ne 4) { throw 'Invalid record shape.' }
        foreach ($key in 'event','id','pid','utc') {
            if (-not $e.Contains($key)) { throw 'Missing trace field.' }
        }
        if ($e.event -isnot [string] -or
            ($e.id -isnot [int] -and $e.id -isnot [long]) -or
            ($e.pid -isnot [int] -and $e.pid -isnot [long]) -or
            $e.id -lt 0 -or $e.id -gt 64 -or $e.pid -le 0 -or $e.pid -gt [int]::MaxValue -or
            $e.utc -isnot [string] -or $e.utc -cnotmatch '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$') {
            throw 'Invalid record fields.'
        }
        if ($i -eq 0) {
            if ($e.event -cne 'READY' -or $e.id -ne 0) { throw 'Invalid READY record.' }
            $processId = [int]$e.pid
            continue
        }
        if ($e.pid -ne $processId) { throw 'Trace process mismatch.' }
        if ($e.event -ceq 'BEGIN') {
            if ($activeId -ne 0 -or $e.id -ne ($begins+1)) { throw 'Invalid or overlapping BEGIN.' }
            $begins++
            $activeId = [int]$e.id
        } elseif ($e.event -ceq 'END') {
            if ($activeId -eq 0 -or $e.id -ne $activeId) { throw 'Unmatched END.' }
            $ends++
            $activeId = 0
        } else { throw 'Unexpected trace event.' }
    }
    [pscustomobject]@{
        Lines = [string[]]$lines
        ProcessId = $processId
        BeginCount = $begins
        EndCount = $ends
        ActiveId = $activeId
    }
}

function Get-NpmProbeMonitorTransition {
    param([int]$MonitorId,[int]$ActiveId,[bool]$ParentFinished)
    # A completed prompt observed only in retrospect must never create a toast.
    $desired = if ($ParentFinished) { 0 } else { $ActiveId }
    [pscustomobject]@{
        Stop = ($MonitorId -ne 0 -and $MonitorId -ne $desired)
        StartId = $(if ($desired -ne 0 -and $desired -ne $MonitorId) { $desired } else { 0 })
    }
}
