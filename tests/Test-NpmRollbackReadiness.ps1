# Read-only preflight for rc.2 -> rc.1 rollback. No profile or runtime writes.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Backup)
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'NpmProfilePatch.ps1')
$destination = Join-Path $HOME '.config\powershell\MarchSignal'
$profilePath = $PROFILE.CurrentUserCurrentHost
$backupPath = (Resolve-Path -LiteralPath $Backup).Path
$manifest = Get-Content -LiteralPath (Join-Path $backupPath 'manifest.json') -Raw | ConvertFrom-Json
if ($manifest.Product -ne 'MarchSignal' -or $manifest.ProfilePath -ne $profilePath -or $manifest.Destination -ne $destination -or -not $manifest.ProfileExisted) { throw 'Backup does not match this user/profile.' }
$expected = @('ConsoleWindow.ps1','Interaction.ps1','NativeCallback103.cs','GitAskYesNo.ps1','git-ask-yesno.sh','MarchSignal.ps1','config.default.json','Install.ps1','Update.ps1','README.md','ReadHost.ps1','ReadHostMonitor.ps1','NpmIntegration.ps1','NpmMonitor.ps1','NpmTraceState.ps1','NpmPreload.cjs','config.json','source-repo.txt')
if (@(Compare-Object -ReferenceObject ($expected | Sort-Object) -DifferenceObject (@($manifest.ExistingFiles) | Sort-Object)).Count) { throw 'Unexpected backup tracked file set.' }
foreach ($name in $expected) {
    if (-not (Test-Path -LiteralPath (Join-Path $backupPath "files\$name") -PathType Leaf) -or -not (Test-Path -LiteralPath (Join-Path $destination $name) -PathType Leaf)) { throw "Missing tracked file: $name" }
}
$versionText = Get-Content -LiteralPath (Join-Path $backupPath 'files\MarchSignal.ps1') -Raw
if ($versionText -notmatch "Version\s*=\s*'1\.3\.0-rc\.1'") { throw 'Expected rc.1 backup.' }
$original = Get-Content -LiteralPath (Join-Path $backupPath 'profile.ps1') -Raw
$patch = Get-MarchSignalNpmProfilePatch -ProfileText $original -ExpectedBodyHash 'DB198D0265BE240FE38923817FBEA660583DDD821668A81DC45B4EF86009E6FD'
$current = Get-Content -LiteralPath $profilePath -Raw
$profileSame = $patch.Changed -and $patch.Text -ceq $current -and $patch.CandidateHash -ceq 'BBCC133B507D6AF1B08CA250BC20CFED2ACEB28D38E7DFC15F28C575B146C930'
# Validate both installed package versions against their exact installation
# commits, not the evolving branch HEAD. Accept Git's LF/CRLF checkout
# conversion only; a BOM or any other byte change remains a mismatch.
function Get-NormalizedPackageBlob([string]$Path) {
    $encoding = [Text.UTF8Encoding]::new($false,$true)
    $content = $encoding.GetString([IO.File]::ReadAllBytes($Path))
    $bytes = $encoding.GetBytes($content.Replace([string][char]13+[char]10,[string][char]10))
    $header = [Text.Encoding]::ASCII.GetBytes("blob $($bytes.Length)" + [char]0)
    [Convert]::ToHexString([Security.Cryptography.SHA1]::HashData([byte[]]($header+$bytes))).ToLowerInvariant()
}
# rc.1 installed from dc495ee; rc.2 installed from e5b4932.
$rc1 = @{
    'ConsoleWindow.ps1' = '97260015dc242e0a0abf604e663348d7ad02c23a'
    'GitAskYesNo.ps1' = '420abe2e0c81eba88c14875dd0bdb2fdc5dd9fd8'
    'Install.ps1' = 'd2999470f8d88572f1a986e080b977d649566b87'
    'Interaction.ps1' = '8a2af7b2b3a96509293588a0663b469c60b080f8'
    'MarchSignal.ps1' = '2e971a01d9c1300650a353dc07b7ab697faa6899'
    'NativeCallback103.cs' = '7170b6d15ff7fbd60b263e2f255ca5c1c1c16bcb'
    'NpmIntegration.ps1' = 'd61591b08193e29352772e234ecd625658e4a7aa'
    'NpmMonitor.ps1' = 'b84d07b197d54a1baa91dda2a2e8cb32c496d22f'
    'NpmPreload.cjs' = '25915f22addfa7b741c04c9be3c99abbe796b5ed'
    'NpmTraceState.ps1' = '246820f752d38c94219aa4585661b9c085ec0531'
    'README.md' = '630e048173c899d1ef2ba1d9ad64d8de1e64c9a5'
    'ReadHost.ps1' = '0d66453aeb7ed909ef044e8517b4d52721921c85'
    'ReadHostMonitor.ps1' = '9394847e553839e91daca604a967956496fb4287'
    'Update.ps1' = '852ae35b3729102831f6b033000ca9df0e2e37f9'
    'config.default.json' = '5399f7aa9cf430a10a537adf8b278f54c7c95dcd'
    'git-ask-yesno.sh' = '327ec4e995dfd6e05b183f93029608069f027062'
}
$rc2 = @{
    'ConsoleWindow.ps1' = '97260015dc242e0a0abf604e663348d7ad02c23a'
    'GitAskYesNo.ps1' = '420abe2e0c81eba88c14875dd0bdb2fdc5dd9fd8'
    'Install.ps1' = '2b52f8775909612ea43edafec88a10c04c26675e'
    'Interaction.ps1' = '8a2af7b2b3a96509293588a0663b469c60b080f8'
    'MarchSignal.ps1' = '7002c9b60dbb2c0ef3d638c27193ebc12c066b40'
    'NativeCallback103.cs' = '7170b6d15ff7fbd60b263e2f255ca5c1c1c16bcb'
    'NpmIntegration.ps1' = 'd61591b08193e29352772e234ecd625658e4a7aa'
    'NpmLauncher.ps1' = 'e481f66c8925db1c38019c4b0091f79d3798468f'
    'NpmMonitor.ps1' = 'b84d07b197d54a1baa91dda2a2e8cb32c496d22f'
    'NpmPreload.cjs' = '25915f22addfa7b741c04c9be3c99abbe796b5ed'
    'NpmProfilePatch.ps1' = '8c48d8eddeb1c8d7aea92773d47b6be9a7009af5'
    'NpmTraceState.ps1' = '246820f752d38c94219aa4585661b9c085ec0531'
    'README.md' = '3b23e8cf3c979194af2cb808047027c03944d9d2'
    'ReadHost.ps1' = '0d66453aeb7ed909ef044e8517b4d52721921c85'
    'ReadHostMonitor.ps1' = '9394847e553839e91daca604a967956496fb4287'
    'Update.ps1' = '852ae35b3729102831f6b033000ca9df0e2e37f9'
    'config.default.json' = '5399f7aa9cf430a10a537adf8b278f54c7c95dcd'
    'git-ask-yesno.sh' = '327ec4e995dfd6e05b183f93029608069f027062'
}
$packageChecks = @(
    foreach ($name in @($rc1.Keys | Sort-Object)) {
        $saved = Join-Path $backupPath "files\$name"
        [pscustomobject]@{File=$name;Location='Backup';MatchesSource=((Get-NormalizedPackageBlob $saved) -ceq $rc1[$name])}
    }
    foreach ($name in @($rc2.Keys | Sort-Object)) {
        $target = Join-Path $destination $name
        $matchesSource = (Test-Path -LiteralPath $target -PathType Leaf) -and ((Get-NormalizedPackageBlob $target) -ceq $rc2[$name])
        [pscustomobject]@{File=$name;Location='Installed';MatchesSource=$matchesSource}
    }
)
$unexpected = @($packageChecks | Where-Object { -not $_.MatchesSource })
$expectedChanges = @($rc1.Keys | Where-Object { $rc1[$_] -cne $rc2[$_] } | Sort-Object)
$unchanged = @($expected | Where-Object { $_ -notin $expectedChanges })
# Byte equality required for shared files and user-owned config/source path.
# Never print the contents or hashes of user configuration files.
$changedShared = @($unchanged | Where-Object {
    (Get-FileHash -LiteralPath (Join-Path $backupPath "files\$_") -Algorithm SHA256).Hash -cne
    (Get-FileHash -LiteralPath (Join-Path $destination $_) -Algorithm SHA256).Hash
})
$newFiles = @('NpmLauncher.ps1','NpmProfilePatch.ps1')
$newPresent = @($newFiles | Where-Object { Test-Path -LiteralPath (Join-Path $destination $_) -PathType Leaf })
$pass = $profileSame -and $unexpected.Count -eq 0 -and $changedShared.Count -eq 0 -and $newPresent.Count -eq $newFiles.Count
[pscustomobject]@{
    PreviewOnly=$true; BackupVersion='1.3.0-rc.1'; BackupTrackedFiles=$expected.Count
    CurrentProfileMatchesExpectedPatch=$profileSame
    ExpectedVersionChanges=$expectedChanges
    PackageSourceMatches=@($packageChecks | Where-Object MatchesSource).Count
    ExpectedPackageSourceMatches=$packageChecks.Count
    UnexpectedPackageFiles=$unexpected
    UnchangedSharedFiles=($unchanged.Count-$changedShared.Count)
    ExpectedUnchangedSharedFiles=$unchanged.Count
    UnexpectedSharedDifferences=$changedShared
    Rc2NewFilesPresent=$newPresent.Count; ExpectedRc2NewFiles=$newFiles.Count
    Pass=[bool]$pass
} | ConvertTo-Json -Depth 5
if (-not $pass) { throw 'Rollback preflight mismatch; do not restore until differences are reviewed.' }
Write-Host 'PASS: Rollback preflight; all package sources verified, no files changed.'
