# Pure contract tests, no profile, native process, toast, or network required.
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'NpmTraceState.ps1')
function New-Record([string]$Event,[int]$Id,[int]$ProcessId=1234) {
    @{event=$Event;id=$Id;pid=$ProcessId;utc='2026-12-03T00:00:00.000Z'} | ConvertTo-Json -Compress
}
function Assert-Condition([bool]$Condition,[string]$Message) {
    if (-not $Condition) { throw $Message }
}
function Assert-Rejected([string]$Snapshot,[string[]]$PreviousLines=@()) {
    $rejected = $false
    try { $null = Get-MarchSignalNpmTraceState -Snapshot $Snapshot -PreviousLines $PreviousLines }
    catch { $rejected = $true }
    if (-not $rejected) { throw 'Invalid trace accepted.' }
}
$ready = (New-Record READY 0) + "`n"
$begin1 = $ready + (New-Record BEGIN 1) + "`n"
$end1 = $begin1 + (New-Record END 1) + "`n"
$begin2 = $end1 + (New-Record BEGIN 2) + "`n"
$end2 = $begin2 + (New-Record END 2) + "`n"
$s = Get-MarchSignalNpmTraceState -Snapshot ''
Assert-Condition ($s.ActiveId -eq 0 -and $s.BeginCount -eq 0) 'Empty trace.'
$s = Get-MarchSignalNpmTraceState -Snapshot $ready
Assert-Condition ($s.ProcessId -eq 1234 -and $s.ActiveId -eq 0) 'READY.'
$s = Get-MarchSignalNpmTraceState -Snapshot $begin1 -PreviousLines $s.Lines
Assert-Condition ($s.ActiveId -eq 1 -and $s.BeginCount -eq 1) 'First BEGIN.'
$t = Get-MarchSignalNpmMonitorTransition -MonitorId 0 -ActiveId $s.ActiveId
Assert-Condition (-not $t.Stop -and $t.StartId -eq 1) 'First monitor.'
$t = Get-MarchSignalNpmMonitorTransition -MonitorId 1 -ActiveId $s.ActiveId
Assert-Condition (-not $t.Stop -and $t.StartId -eq 0) 'Duplicate monitor.'
$partial = Get-MarchSignalNpmTraceState -Snapshot ($begin1 + '{"event":"END"') -PreviousLines $s.Lines
Assert-Condition ($partial.ActiveId -eq 1) 'Partial record processed.'
$s = Get-MarchSignalNpmTraceState -Snapshot $begin2 -PreviousLines $s.Lines
Assert-Condition ($s.ActiveId -eq 2 -and $s.BeginCount -eq 2 -and $s.EndCount -eq 1) 'Second BEGIN.'
$t = Get-MarchSignalNpmMonitorTransition -MonitorId 1 -ActiveId $s.ActiveId
Assert-Condition ($t.Stop -and $t.StartId -eq 2) 'Sequential transition.'
$t = Get-MarchSignalNpmMonitorTransition -MonitorId 2 -ActiveId $s.ActiveId -ParentFinished $true
Assert-Condition ($t.Stop -and $t.StartId -eq 0) 'Parent cancellation.'
$s = Get-MarchSignalNpmTraceState -Snapshot $end2 -PreviousLines $s.Lines
Assert-Condition ($s.ActiveId -eq 0 -and $s.BeginCount -eq 2 -and $s.EndCount -eq 2) 'Two paired prompts.'
$t = Get-MarchSignalNpmMonitorTransition -MonitorId 0 -ActiveId $s.ActiveId
Assert-Condition (-not $t.Stop -and $t.StartId -eq 0) 'Late monitor.'
$t = Get-MarchSignalNpmMonitorTransition -MonitorId 2 -ActiveId $s.ActiveId
Assert-Condition ($t.Stop -and $t.StartId -eq 0) 'Final cleanup.'
Assert-Rejected $ready $s.Lines
Assert-Rejected ($ready + (New-Record BEGIN 2) + "`n")
Assert-Rejected ($begin1 + (New-Record BEGIN 2) + "`n")
Assert-Rejected ($begin1 + (New-Record END 2) + "`n")
Assert-Rejected ($begin1 + (New-Record END 1 5678) + "`n")
Assert-Rejected ($end1 + (New-Record BEGIN 1) + "`n")
Assert-Rejected ($ready + '{bad}' + "`n")
Assert-Rejected ($ready + '{"event":"BEGIN","id":1,"pid":1234,"utc":"2026-12-03T00:00:00.000Z","answer":"dummy"}' + "`n")
$changed = $end2.Replace('1234','1235')
Assert-Rejected $changed $s.Lines
Write-Host 'PASS: Sequential prompt trace, duplicate suppression, late-prompt suppression, parent cancellation, partial records and malformed/replayed trace rejection.'
