# Paired synthetic invocation timing; no real npm or npx execution.
[CmdletBinding()]
param([ValidateRange(3,15)][int]$Rounds=5,[ValidateRange(20,500)][int]$Iterations=100,[switch]$IncludeRuntimeIdentity)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'NpxLookupCandidate.ps1')
$lookup=$ExecutionContext.SessionState.InvokeCommand
if ($lookup.PreCommandLookupAction -or $lookup.PostCommandLookupAction -or $lookup.CommandNotFoundAction) { throw 'Use a fresh no-profile process.' }
$oldPath=$env:PATH
$work=Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-npx-timing-'+[guid]::NewGuid().ToString('N'))
$registration=$null
$sourceRoot=$null
if ($IncludeRuntimeIdentity) {
    if (-not $IsWindows) { throw 'Guarded benchmark requires Windows.' }
    $source=Get-Command npx -ErrorAction Stop
    if ($source.CommandType -ne 'ExternalScript') { throw 'Expected original npx script.' }
    $sourceRoot=[IO.Path]::GetDirectoryName($source.Path)
    $nodePath=[IO.Path]::Combine($sourceRoot,'node.exe')
    if ([Diagnostics.FileVersionInfo]::GetVersionInfo($nodePath).ProductVersion -ne '24.21.0') { throw 'Expected audited Node 24.21.0.' }
}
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
    if ($IncludeRuntimeIdentity) {
        # Copy actual metadata-bearing executable and small audited files into
        # private fixture; do not execute the copied Node or vendor scripts.
        [IO.File]::Copy($nodePath,(Join-Path $work 'node.exe'))
        foreach ($relative in @('node_modules\npm\bin\npm-prefix.js','node_modules\npm\bin\npx-cli.js','node_modules\npm\package.json')) {
            $destination=Join-Path $work $relative
            $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination))
            [IO.File]::Copy((Join-Path $sourceRoot $relative),$destination)
        }
    }
    $env:PATH=$work+[IO.Path]::PathSeparator+$oldPath
    $original=Get-Command npx -ErrorAction Stop
    if ($original.Path -ine $originalPath) {throw 'Synthetic original not selected.'}
    $candidate=Get-Command -Name $candidatePath -CommandType ExternalScript -ErrorAction Stop
    $results=@(for($round=1;$round -le $Rounds;$round++){
        $order=if ($IncludeRuntimeIdentity) {
            switch (($round-1)%3) {
                0 { @('Baseline','Active','Guarded') }
                1 { @('Active','Guarded','Baseline') }
                2 { @('Guarded','Baseline','Active') }
            }
        } elseif ($round%2) {@('Baseline','Active')} else {@('Active','Baseline')}
        foreach($stage in $order) {
            if ($stage -in 'Active','Guarded') {
                $registration=Start-MarchSignalNpxLookupCandidate -Original $original -Candidate $candidate -RequireRuntimeIdentity:($stage -eq 'Guarded')
                try {
                    $result=Measure-Invocation $stage $round
                    if ($registration.State.Redirects -ne ($Iterations+10) -or $registration.State.RejectedChangedFiles -ne 0 -or $registration.State.RejectedRuntimeIdentity -ne 0) {throw 'Unexpected timing redirection count.'}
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
        $delta=[ordered]@{Round=$round;OrdinaryDeltaMs=($a.OrdinaryMsPerInvocation-$b.OrdinaryMsPerInvocation);NpxDeltaMs=($a.NpxMsPerInvocation-$b.NpxMsPerInvocation)}
        if ($IncludeRuntimeIdentity) {
            $g=$results | Where-Object {$_.Round -eq $round -and $_.Stage -eq 'Guarded'}
            $delta.GuardedOrdinaryDeltaMs=$g.OrdinaryMsPerInvocation-$b.OrdinaryMsPerInvocation
            $delta.GuardedNpxDeltaMs=$g.NpxMsPerInvocation-$b.NpxMsPerInvocation
            $delta.IdentityOnlyOrdinaryDeltaMs=$g.OrdinaryMsPerInvocation-$a.OrdinaryMsPerInvocation
            $delta.IdentityOnlyNpxDeltaMs=$g.NpxMsPerInvocation-$a.NpxMsPerInvocation
        }
        [pscustomobject]$delta
    })
    [pscustomobject]@{Rounds=$Rounds;IncludeRuntimeIdentity=[bool]$IncludeRuntimeIdentity;NpxIterations=$Iterations;OrdinaryIterations=($Iterations*10);Samples=$results;PairedDeltas=$pairs;PostLookupActive=($null -ne $lookup.PostCommandLookupAction)} | ConvertTo-Json -Depth 6
} finally {
    if ($null -ne $registration) {$null=Stop-MarchSignalNpxLookupCandidate -Registration $registration}
    $env:PATH=$oldPath
    if ([IO.Directory]::Exists($work)) {Remove-Item -LiteralPath $work -Recurse -Force}
}
