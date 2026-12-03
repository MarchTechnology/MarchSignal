# Local source/ownership regression with harmless temporary scripts.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'NpxLookupCandidate.ps1')
$lookup = $ExecutionContext.SessionState.InvokeCommand
if ($null -ne $lookup.PreCommandLookupAction -or $null -ne $lookup.PostCommandLookupAction -or $null -ne $lookup.CommandNotFoundAction) {
    throw 'Use a fresh no-profile process.'
}
$pathBefore = $env:PATH
$oldExit = $global:LASTEXITCODE
$work = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-npx-lookup-contract-' + [guid]::NewGuid().ToString('N'))
try {
    $null = [IO.Directory]::CreateDirectory($work)
    $originalPath = Join-Path $work 'npx.ps1'
    $candidatePath = Join-Path $work 'candidate.ps1'
    [IO.File]::WriteAllText($originalPath,"'original'; exit 7")
    [IO.File]::WriteAllText($candidatePath,"'candidate'; exit 8")
    $env:PATH = $work + [IO.Path]::PathSeparator + $pathBefore
    $original = Get-Command npx -ErrorAction Stop
    $candidate = Get-Command -Name $candidatePath -CommandType ExternalScript -ErrorAction Stop
    if ($original.Path -ine $originalPath) { throw 'Synthetic original not selected.' }
    # Missing runtime cannot register a guarded handler. Synthetic tests
    # intentionally use unguarded mode only after this negative control.
    $runtimeRefused = $false
    try { $null = Start-MarchSignalNpxLookupCandidate -Original $original -Candidate $candidate -RequireRuntimeIdentity } catch { $runtimeRefused = $true }
    if (-not $runtimeRefused -or $null -ne $lookup.PostCommandLookupAction) { throw 'Missing runtime accepted.' }
    $registration = Start-MarchSignalNpxLookupCandidate -Original $original -Candidate $candidate
    $out = npx
    if ($out -cne 'candidate' -or $LASTEXITCODE -ne 8 -or $registration.State.Redirects -ne 1) { throw 'Lookup route failed.' }
    $out = npx.ps1
    if ($out -cne 'original' -or $LASTEXITCODE -ne 7 -or $registration.State.Redirects -ne 1) { throw 'Explicit bypass failed.' }
    [IO.File]::AppendAllText($candidatePath,[Environment]::NewLine+'# changed')
    $out = npx
    if ($out -cne 'original' -or $LASTEXITCODE -ne 7 -or $registration.State.RejectedChangedFiles -ne 1) { throw 'Changed candidate was not bypassed.' }
    if (-not (Stop-MarchSignalNpxLookupCandidate -Registration $registration) -or $null -ne $lookup.PostCommandLookupAction) { throw 'Owned handler not removed.' }
    [IO.File]::WriteAllText($candidatePath,"'candidate'; exit 8")
    $registration = Start-MarchSignalNpxLookupCandidate -Original $original -Candidate $candidate
    $rejected = $false
    try { $null = Start-MarchSignalNpxLookupCandidate -Original $original -Candidate $candidate } catch { $rejected = $true }
    if (-not $rejected -or -not [object]::ReferenceEquals($lookup.PostCommandLookupAction,$registration.Handler)) { throw 'Existing handler overwritten.' }
    [IO.File]::AppendAllText($originalPath,[Environment]::NewLine+'# changed')
    $out = npx
    if ($out -cne 'original' -or $LASTEXITCODE -ne 7 -or $registration.State.RejectedChangedFiles -ne 1) { throw 'Changed original was not bypassed.' }
    $replacement = [System.EventHandler[System.Management.Automation.CommandLookupEventArgs]]{ param($sender,$eventArgs) }
    $lookup.PostCommandLookupAction = $replacement
    if ((Stop-MarchSignalNpxLookupCandidate -Registration $registration) -or
        -not [object]::ReferenceEquals($lookup.PostCommandLookupAction,$replacement)) { throw 'Foreign handler removed.' }
    $lookup.PostCommandLookupAction = $null
    $out = npx
    if ($out -cne 'original' -or $LASTEXITCODE -ne 7) { throw 'Original route not restored.' }
    Write-Host 'PASS: Lookup ownership, missing runtime refusal, duplicate refusal, explicit bypass, changed-file bypass and native restoration.'
} finally {
    # This disposable process owns all handlers created by this test.
    $lookup.PostCommandLookupAction = $null
    $env:PATH = $pathBefore
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
    $global:LASTEXITCODE = $oldExit
}
