param([ValidatePattern('^[0-9A-Fa-f]{64}$')][string]$CheckCurrentProfileBodySHA256)
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'NpmProfilePatch.ps1')
$body = @'
    $npmCmd = Resolve-MarchNativeCommand 'npm.cmd'
    if ($args.Count -ge 2 -and $args[0] -eq 'run' -and $args[1] -in $global:MarchJsonNpmScripts) {
        Invoke-MarchJsonAwareNative -FilePath $npmCmd -ArgumentList $args -MergeStdErr
        return
    }
    & $npmCmd @args
'@
$hash = Get-MarchSignalNpmBodyHash $body
foreach ($newline in @([string][char]10,([string][char]13+[char]10))) {
    $prefix = '# untouched before' + $newline + 'function global:npm {' + $newline
    $suffix = $newline + '}' + $newline + '# untouched after' + $newline
    $sample = $prefix + $body.Replace([string][char]13+[char]10,[string][char]10).Replace([string][char]10,$newline) + $suffix
    $patch = Get-MarchSignalNpmProfilePatch -ProfileText $sample -ExpectedBodyHash $hash
    if (-not $patch.Changed -or $patch.OriginalHash -cne $hash -or -not $patch.Text.StartsWith($prefix) -or -not $patch.Text.EndsWith($suffix)) { throw 'Profile patch contract failed.' }
    $again = Get-MarchSignalNpmProfilePatch -ProfileText $patch.Text -ExpectedBodyHash $hash
    if ($again.Changed -or $again.Text -cne $patch.Text) { throw 'Idempotence failed.' }
    foreach ($case in @(
        @{Text=$sample;Hash=('0'*64)}
        @{Text=($sample+$sample);Hash=$hash}
        @{Text=$patch.Text.Replace('# >>> MarchSignal cooperative npm >>>','# damaged');Hash=$hash}
    )) {
        $rejected = $false
        try { Get-MarchSignalNpmProfilePatch -ProfileText $case.Text -ExpectedBodyHash $case.Hash | Out-Null } catch { $rejected=$true }
        if (-not $rejected) { throw 'Invalid profile accepted.' }
    }
}
Write-Host 'PASS: Opt-in npm profile patch, hash guard, idempotence and rejection contracts.'
if ($CheckCurrentProfileBodySHA256) {
    $preview = Get-MarchSignalNpmProfilePatch -ProfileText (Get-Content -LiteralPath $PROFILE.CurrentUserCurrentHost -Raw) -ExpectedBodyHash $CheckCurrentProfileBodySHA256
    [pscustomobject]@{PreviewOnly=$true;Changed=$preview.Changed;OriginalHash=$preview.OriginalHash;CandidateHash=$preview.CandidateHash} | ConvertTo-Json
    Write-Host 'PASS: Current profile preview (no files changed).'
}
