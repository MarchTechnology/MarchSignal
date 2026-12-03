# Explicit, real on-disk rollback test. Run in pwsh -NoProfile.
# Do not edit the profile/config or run MarchSignal in other sessions during this test.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Backup)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost') { throw 'Windows ConsoleHost required.' }
if (Get-Command MarchSignal -ErrorAction Ignore) { throw 'Run this test using pwsh -NoProfile -File.' }
$repoRoot = Split-Path -Parent $PSScriptRoot
$installer = Join-Path $repoRoot 'Install.ps1'
$destination = Join-Path $HOME '.config\powershell\MarchSignal'
$profilePath = $PROFILE.CurrentUserCurrentHost
$backupPath = (Resolve-Path -LiteralPath $Backup).Path
$pwshExe = Join-Path $PSHOME 'pwsh.exe'
& (Join-Path $PSScriptRoot 'Test-NpmRollbackReadiness.ps1') -Backup $backupPath

$manifest = Get-Content -LiteralPath (Join-Path $backupPath 'manifest.json') -Raw | ConvertFrom-Json
$tracked = @($manifest.ExistingFiles) + @('NpmLauncher.ps1','NpmProfilePatch.ps1')
if ($tracked.Count -ne 20 -or @($tracked | Select-Object -Unique).Count -ne 20) { throw 'Unexpected tracked file count.' }
function Assert-Snapshot([string]$Path,[string[]]$ExpectedFiles) {
    $savedProfile = Join-Path $Path 'profile.ps1'
    if ((Get-FileHash -LiteralPath $savedProfile).Hash -cne (Get-FileHash -LiteralPath $profilePath).Hash) {
        throw 'Restored profile does not match saved bytes.'
    }
    foreach ($name in $tracked) {
        $target = Join-Path $destination $name
        if ($name -in $ExpectedFiles) {
            if (-not (Test-Path -LiteralPath $target -PathType Leaf) -or
                (Get-FileHash -LiteralPath $target).Hash -cne
                (Get-FileHash -LiteralPath (Join-Path $Path "files\$name")).Hash) {
                throw "Restored file mismatch: $name"
            }
        } elseif (Test-Path -LiteralPath $target) {
            throw "File should be absent after restoration: $name"
        }
    }
}
function Invoke-InstallerRestore([string]$Path) {
    & $pwshExe -NoProfile -File $installer -Rollback $Path
    if ($LASTEXITCODE -ne 0) { throw "Installer rollback failed: $Path" }
}
# Save current rc.2 bytes before performing any restore. Keep snapshot on disk.
$recovery = Join-Path (Join-Path $destination 'backups') ('rollback-test-rc2-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path (Join-Path $recovery 'files')
foreach ($name in $tracked) {
    Copy-Item -LiteralPath (Join-Path $destination $name) -Destination (Join-Path $recovery "files\$name") -ErrorAction Stop
}
Copy-Item -LiteralPath $profilePath -Destination (Join-Path $recovery 'profile.ps1')
@{Product='MarchSignal';ProfilePath=$profilePath;Destination=$destination;ExistingFiles=$tracked;ProfileExisted=$true} |
    ConvertTo-Json | Set-Content -LiteralPath (Join-Path $recovery 'manifest.json') -Encoding utf8
Assert-Snapshot -Path $recovery -ExpectedFiles $tracked
Write-Host "Recovery snapshot (rc.2): $recovery"
$rc1Restored = $false
$rc2Restored = $false
try {
    Invoke-InstallerRestore -Path $backupPath
    Assert-Snapshot -Path $backupPath -ExpectedFiles @($manifest.ExistingFiles)
    $rc1Restored = $true
    Write-Host 'PASS: rc.1 restored byte-for-byte; rc.2-only files absent.'
} finally {
    # Always attempt recovery if rc.1 rollback was entered, even if it failed
    # midway or its validation rejected the result. No fresh install needed.
    try {
        Invoke-InstallerRestore -Path $recovery
        Assert-Snapshot -Path $recovery -ExpectedFiles $tracked
        $rc2Restored = $true
        Write-Host 'PASS: rc.2 restored byte-for-byte from recovery snapshot.'
    } catch {
        Write-Warning "Recovery could not be verified. Keep this snapshot: $recovery"
        throw
    }
}
# Revalidate both package sources and shared user files after round trip.
& (Join-Path $PSScriptRoot 'Test-NpmRollbackReadiness.ps1') -Backup $backupPath
[pscustomobject]@{
    Rc1Restored=$rc1Restored; Rc1TrackedFiles=18; Rc2OnlyFilesRemoved=2
    Rc2Restored=$rc2Restored; Rc2TrackedFiles=20
    ProfilesByteIdenticalToSnapshots=$true; RecoverySnapshot=$recovery
    RuntimeStartupTested=$false; Pass=($rc1Restored -and $rc2Restored)
} | ConvertTo-Json
Write-Host 'PASS: Actual on-disk rollback round trip. Restart all PowerShell sessions and verify rc.2 status.'
