# Test-only runtime identity fixture; never write to the FNM installation.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'NpxLookupCandidate.ps1')
$lookup = $ExecutionContext.SessionState.InvokeCommand
if (-not $IsWindows -or $lookup.PreCommandLookupAction -or $lookup.PostCommandLookupAction -or $lookup.CommandNotFoundAction) {
    throw 'Use a fresh Windows no-profile process.'
}
$source = Get-Command npx -ErrorAction Stop
if ($source.CommandType -ne 'ExternalScript') { throw 'Expected native npx script.' }
$nodePath = [IO.Path]::Combine([IO.Path]::GetDirectoryName($source.Path),'node.exe')
if ([Diagnostics.FileVersionInfo]::GetVersionInfo($nodePath).ProductVersion -ne '24.21.0') { throw 'Expected audited Node 24.21.0.' }
$oldPath = $env:PATH
$oldExit = $global:LASTEXITCODE
$work = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-npx-identity-'+[guid]::NewGuid().ToString('N'))
$registration = $null
try {
    $null = [IO.Directory]::CreateDirectory($work)
    $originalPath = Join-Path $work 'npx.ps1'
    $candidatePath = Join-Path $work 'candidate.ps1'
    [IO.File]::WriteAllText($originalPath,"'original'; exit 7")
    [IO.File]::WriteAllText($candidatePath,"'candidate'; exit 8")
    # Copy, never hard-link; changes are limited to a private fixture.
    [IO.File]::Copy($nodePath,(Join-Path $work 'node.exe'))
    $npm = Join-Path $work 'node_modules\npm'
    $null = [IO.Directory]::CreateDirectory((Join-Path $npm 'bin'))
    $helper = Join-Path $npm 'bin\npm-prefix.js'
    $entry = Join-Path $npm 'bin\npx-cli.js'
    $meta = Join-Path $npm 'package.json'
    foreach ($path in @($helper,$entry,$meta)) { [IO.File]::WriteAllText($path,'fixture') }
    $env:PATH = $work + [IO.Path]::PathSeparator + $oldPath
    $original = Get-Command npx -ErrorAction Stop
    if ($original.Path -ine $originalPath) { throw 'Synthetic original not selected.' }
    $candidate = Get-Command -Name $candidatePath -CommandType ExternalScript -ErrorAction Stop
    $registration = Start-MarchSignalNpxLookupCandidate -Original $original -Candidate $candidate -RequireRuntimeIdentity
    $out = npx
    if ($out -cne 'candidate' -or $LASTEXITCODE -ne 8 -or $registration.State.Redirects -ne 1) { throw 'Guarded initial route failed.' }
    $rejections = 0
    foreach ($path in @($helper,$entry,$meta)) {
        [IO.File]::WriteAllText($path,'changed')
        $out = npx
        $rejections++
        if ($out -cne 'original' -or $LASTEXITCODE -ne 7 -or $registration.State.RejectedRuntimeIdentity -ne $rejections) {
            throw "Changed runtime file not bypassed: $path"
        }
        [IO.File]::WriteAllText($path,'fixture')
    }
    [IO.File]::Delete($meta)
    $out = npx
    $rejections++
    if ($out -cne 'original' -or $LASTEXITCODE -ne 7 -or $registration.State.RejectedRuntimeIdentity -ne $rejections) { throw 'Missing runtime file not bypassed.' }
    [IO.File]::WriteAllText($meta,'fixture')
    $fixtureNode = Join-Path $work 'node.exe'
    $writeTime = [IO.File]::GetLastWriteTimeUtc($fixtureNode)
    [IO.File]::SetLastWriteTimeUtc($fixtureNode,$writeTime.AddSeconds(-10))
    $out = npx
    $rejections++
    if ($out -cne 'original' -or $LASTEXITCODE -ne 7 -or $registration.State.RejectedRuntimeIdentity -ne $rejections) { throw 'Changed executable metadata not bypassed.' }
    [IO.File]::SetLastWriteTimeUtc($fixtureNode,$writeTime)
    $out = npx
    if ($out -cne 'candidate' -or $LASTEXITCODE -ne 8 -or $registration.State.Redirects -ne 2 -or
        $registration.State.RejectedChangedFiles -ne 0) { throw 'Guarded route did not recover.' }
    if (-not (Stop-MarchSignalNpxLookupCandidate -Registration $registration) -or $null -ne $lookup.PostCommandLookupAction) { throw 'Guarded handler cleanup failed.' }
    $registration = $null
    Write-Host 'PASS: Guarded route, changed helper/entry/manifest, missing manifest, executable metadata change, recovery and cleanup.'
} finally {
    if ($null -ne $registration) { $null = Stop-MarchSignalNpxLookupCandidate -Registration $registration }
    $env:PATH = $oldPath
    if ([IO.Directory]::Exists($work)) { Remove-Item -LiteralPath $work -Recurse -Force }
    $global:LASTEXITCODE = $oldExit
}
