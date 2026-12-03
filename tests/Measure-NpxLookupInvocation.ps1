# Paired synthetic invocation timing; no real npm or npx execution.
[CmdletBinding()]
param([ValidateRange(3,15)][int]$Rounds=5,[ValidateRange(20,500)][int]$Iterations=100)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'NpxLookupCandidate.ps1')
$lookup=$ExecutionContext.SessionState.InvokeCommand
if ($lookup.PreCommandLookupAction -or $lookup.PostCommandLookupAction -or $lookup.CommandNotFoundAction) { throw 'Use a fresh no-profile process.' }
$oldPath=$env:PATH
$work=Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-npx-timing-'+[guid]::NewGuid().ToString('N'))
$registration=$null
function Measure-Invocation([string]$Stage,[int]$Round) {
    # Warm each mode equally; actual bare invocations, not Get-Command.
    for($j=0;$j -lt 10;$j++) {$null=Get-Date;$null=npx}
    $sw=[Diagnostics.Stopwatch]::StartNew()
    for($j=0;$j -lt ($Iterations*10);$j++) {$null=Get-Date}
    $sw.Stop()
    $ordinary=$sw.Elapsed.TotalMilliseconds/($Iterations*10)
    $sw.Restart()
    for($j=0;$j -lt $Iterations;$j++) {$null=npx}
    $sw.Stop()
    [pscustomobject]@{Round=$Round;Stage=$Stage;OrdinaryMsPerInvocation=$ordinary;NpxMsPerInvocation=$sw.Elapsed.TotalMilliseconds/$Iterations}
}
try {
    $null=[IO.Directory]::CreateDirectory($work)
    $originalPath=Join-Path $work 'npx.ps1'
    $candidatePath=Join-Path $work 'candidate.ps1'
    [IO.File]::WriteAllText($originalPath,"'fixture'")
    [IO.File]::WriteAllText($candidatePath,"'fixture'")
    $env:PATH=$work+[IO.Path]::PathSeparator+$oldPath
    $original=Get-Command npx -ErrorAction Stop
    if ($original.Path -ine $originalPath) {throw 'Synthetic original not selected.'}
    $candidate=Get-Command -Name $candidatePath -CommandType ExternalScript -ErrorAction Stop
    $results=@(for($round=1;$round -le $Rounds;$round++){
        $order=if ($round%2) {@('Baseline','Active')} else {@('Active','Baseline')}
        foreach($stage in $order) {
            if ($stage -eq 'Active') {
                $registration=Start-MarchSignalNpxLookupCandidate -Original $original -Candidate $candidate
                try {
                    $result=Measure-Invocation $stage $round
                    if ($registration.State.Redirects -ne ($Iterations+10) -or $registration.State.RejectedChangedFiles -ne 0) {throw 'Unexpected timing redirection count.'}
                    $result
                } finally {
                    if (-not (Stop-MarchSignalNpxLookupCandidate -Registration $registration)) {throw 'Handler cleanup failed.'}
                    $registration=$null
                }
            } else {
                Measure-Invocation $stage $round
            }
        }
    })
    $pairs=@(for($round=1;$round -le $Rounds;$round++) {
        $b=$results | Where-Object {$_.Round -eq $round -and $_.Stage -eq 'Baseline'}
        $a=$results | Where-Object {$_.Round -eq $round -and $_.Stage -eq 'Active'}
        [pscustomobject]@{Round=$round;OrdinaryDeltaMs=($a.OrdinaryMsPerInvocation-$b.OrdinaryMsPerInvocation);NpxDeltaMs=($a.NpxMsPerInvocation-$b.NpxMsPerInvocation)}
    })
    [pscustomobject]@{Rounds=$Rounds;NpxIterations=$Iterations;OrdinaryIterations=($Iterations*10);Samples=$results;PairedDeltas=$pairs;PostLookupActive=($null -ne $lookup.PostCommandLookupAction)} | ConvertTo-Json -Depth 6
} finally {
    if ($null -ne $registration) {$null=Stop-MarchSignalNpxLookupCandidate -Registration $registration}
    $env:PATH=$oldPath
    if ([IO.Directory]::Exists($work)) {Remove-Item -LiteralPath $work -Recurse -Force}
}
