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
$unchanged = @($expected | Where-Object { $_ -notin 'Install.ps1','MarchSignal.ps1' })
$unchangedFiles = @($unchanged | Where-Object {
    (Get-FileHash -LiteralPath (Join-Path $backupPath "files\$_") -Algorithm SHA256).Hash -ceq
    (Get-FileHash -LiteralPath (Join-Path $destination $_) -Algorithm SHA256).Hash
})
$newFiles = @('NpmLauncher.ps1','NpmProfilePatch.ps1')
$newPresent = @($newFiles | Where-Object { Test-Path -LiteralPath (Join-Path $destination $_) -PathType Leaf })
$pass = $profileSame -and $unchangedFiles.Count -eq $unchanged.Count -and $newPresent.Count -eq $newFiles.Count
[pscustomobject]@{
    PreviewOnly=$true; BackupVersion='1.3.0-rc.1'; BackupTrackedFiles=$expected.Count
    CurrentProfileMatchesExpectedPatch=$profileSame
    UnchangedSharedFiles=$unchangedFiles.Count; ExpectedUnchangedSharedFiles=$unchanged.Count
    Rc2NewFilesPresent=$newPresent.Count; ExpectedRc2NewFiles=$newFiles.Count
    Pass=[bool]$pass
} | ConvertTo-Json
if (-not $pass) { throw 'Rollback preflight mismatch; do not restore until differences are reviewed.' }
Write-Host 'PASS: Rollback preflight; no files changed.'
