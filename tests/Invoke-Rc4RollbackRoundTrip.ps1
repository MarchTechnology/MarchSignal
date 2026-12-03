# M4-D2-D2-B2-D: exact rc.4 -> rc.3 -> rc.4 rollback/reinstallation.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('Rollback','Reinstall','Verify')][string]$Phase)
$ErrorActionPreference = 'Stop'
$oldExit = $global:LASTEXITCODE
$root = Split-Path -Parent $PSScriptRoot
$installed = Join-Path $HOME '.config\powershell\MarchSignal'
$backupRoot = Join-Path $installed 'backups'
$profilePath = $PROFILE.CurrentUserCurrentHost
$statePath = Join-Path $env:LOCALAPPDATA 'MarchSignal\rc4-install-checkpoint.json'
$lifePath = Join-Path $env:LOCALAPPDATA 'MarchSignal\rc4-python-lifecycle.json'
$roundPath = Join-Path $env:LOCALAPPDATA 'MarchSignal\rc4-rollback-roundtrip.json'
$configPath = Join-Path $installed 'config.json'
$newFiles = @('PythonIntegration.ps1','MarchSignalPython.py')
$temp = $null
function Hash-File([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Expected regular file: $Path" }
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}
function Assert-Hashes($Directory,$Expected) {
    foreach ($name in $Expected.Keys) {
        if ([IO.Path]::GetFileName($name) -cne $name -or (Hash-File (Join-Path $Directory $name)) -cne $Expected[$name]) { throw "File identity mismatch: $name" }
    }
}
function Assert-Snapshot($Directory,$Expected) {
    $item = Get-Item -LiteralPath $Directory -Force
    if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        (Split-Path -Parent $item.FullName) -ine $backupRoot) { throw 'Unexpected snapshot location.' }
    $m = Get-Content -LiteralPath (Join-Path $Directory 'manifest.json') -Raw | ConvertFrom-Json
    if ($m.Product -cne 'MarchSignal' -or $m.Destination -ine $installed -or $m.ProfilePath -ine $profilePath -or -not $m.ProfileExisted -or
        @(Compare-Object @($Expected.Keys | Sort-Object) @($m.ExistingFiles | Sort-Object)).Count) { throw 'Snapshot manifest mismatch.' }
    Assert-Hashes (Join-Path $Directory 'files') $Expected
    if ((Hash-File (Join-Path $Directory 'profile.ps1')) -cne $state.ProfileHash) { throw 'Snapshot profile hash mismatch.' }
}
function Assert-Runtime([string]$Version,[bool]$PythonEnabled) {
    $s = MarchSignal status
    if ($s.Version -cne $Version -or $s.ConfigPath -ine $configPath -or -not $s.Enabled -or -not $s.InteractionEnabled -or
        -not $s.GitHookActive -or -not $s.ReadHostHookActive -or -not $s.CompletionHookActive -or -not $s.NpmProfileCooperative -or
        -not $s.NpxLookup.Active -or -not $s.NpxLookupEnabled -or $s.HostApartment -ne 'STA' -or $s.LegacyProtocolRegistered -or
        (Test-Path Env:NODE_OPTIONS) -or (Test-Path Env:MARCHSIGNAL_PYTHON_TRACE)) { throw 'Unexpected runtime state.' }
    $command = Get-Command Invoke-MarchSignalPython -ErrorAction Ignore
    if ($Version -eq '1.3.0-rc.4') {
        if (-not $s.PythonLauncherAvailable -or $s.PythonIntegrationEnabled -isnot [bool] -or $s.PythonIntegrationEnabled -ne $PythonEnabled -or
            $command.CommandType -ne 'Function' -or $command.ScriptBlock.File -ine (Join-Path $installed 'PythonIntegration.ps1')) { throw 'Python launcher or configuration mismatch.' }
    } elseif ($command -or $s.PSObject.Properties['PythonIntegrationEnabled']) { throw 'Unexpected Python integration in rc.3.' }
    $candidate = $global:MarchSignalNpxCandidatePath
    if (-not $candidate -or -not [IO.File]::Exists($candidate) -or
        (Split-Path -Parent $candidate) -ine (Join-Path $env:LOCALAPPDATA 'MarchSignal\npx-candidates') -or
        [IO.Path]::GetFileName($candidate) -cnotmatch ('^npx-' + $PID + '-[0-9]+-[0-9a-f]{32}\.ps1$')) { throw 'Unexpected npx candidate.' }
    if (@(Get-Runspace | Where-Object { $_.Name -like 'MarchSignal.ReadHost.*' -or $_.Name -like 'MarchSignal.Npm.*' -or $_.Name -like 'MarchSignal.Python*' }).Count) { throw 'Interaction monitor still active.' }
}
function Assert-PreviousExited($Record) {
    $owner = Get-Process -Id $Record.OwnerPid -ErrorAction Ignore
    if ($owner -and $owner.StartTime.ToUniversalTime().Ticks.ToString() -ceq $Record.OwnerTicks) { throw 'Previous PowerShell session still running.' }
    if (Test-Path -LiteralPath $Record.Candidate) { throw 'Previous npx candidate still exists.' }
}
function Save-Round($Record) {
    $Record | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $roundPath -Encoding utf8
}
function Assert-Rc3Files {
    Assert-Hashes $installed $state.Before
    foreach ($name in $newFiles) { if (Test-Path -LiteralPath (Join-Path $installed $name)) { throw "Python file not removed: $name" } }
    if ((Hash-File $profilePath) -cne $state.ProfileHash) { throw 'Restored profile mismatch.' }
}
try {
    if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost') { throw 'Windows ConsoleHost required.' }
    $dirty = @(git -C $root status --porcelain)
    if ($LASTEXITCODE -ne 0 -or $dirty.Count) { throw 'Clean source required.' }
    $state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json -AsHashtable
    $life = Get-Content -LiteralPath $lifePath -Raw | ConvertFrom-Json -AsHashtable
    $stateHash = Hash-File $statePath
    $lifeHash = Hash-File $lifePath
    if ($state.SourceHead -cne 'c52494c35a729929e8f514ab7016800ccd13ce18' -or
        $state.Destination -ine $installed -or $state.ProfilePath -ine $profilePath -or
        $state.Backup -ine (Join-Path $backupRoot '20261203-222518-564-ba6be2d4') -or
        $state.Source.Count -ne 22 -or $state.Before.Count -ne 22 -or
        $life.InstallCheckpointHash -cne $stateHash -or $life.Phase -cne 'Enabled') { throw 'Installation/lifecycle checkpoint mismatch.' }
    Assert-Hashes $root $state.Source
    Assert-Snapshot $state.Backup $state.Before
    foreach ($name in $newFiles) {
        if ($state.Before.Contains($name) -or (Test-Path -LiteralPath (Join-Path (Join-Path $state.Backup 'files') $name))) { throw 'Original snapshot contains Python candidate files.' }
    }
    if ((Hash-File $profilePath) -cne $state.ProfileHash) { throw 'Current profile changed.' }
    $python = Get-Command python -ErrorAction Stop
    if ($python.CommandType -ne 'Application' -or $python.Path -ine (Join-Path $HOME '.platformio\penv\Scripts\python.exe') -or
        (Hash-File $python.Path) -cne '137C474A645A9471AB3A369084E7CD573CD8B7FF8F81CB85363FFFDF5904106C') { throw 'Python identity changed.' }
    $ticks = (Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks.ToString()
    $candidate = $global:MarchSignalNpxCandidatePath
    $installer = Join-Path $root 'Install.ps1'
    $pwsh = Join-Path $PSHOME 'pwsh.exe'
    if ($Phase -eq 'Rollback') {
        Assert-Runtime '1.3.0-rc.4' $true
        Assert-Hashes $installed $state.Source
        if ((Hash-File $configPath) -cne $life.EnabledHash -or (Hash-File (Join-Path $installed 'source-repo.txt')) -cne $state.Before['source-repo.txt']) { throw 'Enabled config/source marker changed.' }
        if (Test-Path -LiteralPath $roundPath) { throw 'Round-trip checkpoint already exists; inspect before retry.' }
        $recovery = Join-Path $backupRoot ('rc4-enabled-recovery-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path (Join-Path $recovery 'files')
        $expected = @{}
        foreach ($name in $state.Source.Keys) { $expected[$name] = $state.Source[$name] }
        $expected['config.json'] = $life.EnabledHash
        $expected['source-repo.txt'] = $state.Before['source-repo.txt']
        foreach ($name in $expected.Keys) { Copy-Item -LiteralPath (Join-Path $installed $name) -Destination (Join-Path (Join-Path $recovery 'files') $name) }
        Copy-Item -LiteralPath $profilePath -Destination (Join-Path $recovery 'profile.ps1')
        @{Product='MarchSignal';ProfilePath=$profilePath;Destination=$installed;ExistingFiles=@($expected.Keys);ProfileExisted=$true} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $recovery 'manifest.json') -Encoding utf8
        Assert-Snapshot $recovery $expected
        $round = @{Phase='RollingBack';InstallCheckpointHash=$stateHash;LifecycleCheckpointHash=$lifeHash;Recovery=$recovery;RecoveryHashes=$expected;OwnerPid=$PID;OwnerTicks=$ticks;Candidate=$candidate;ReinstallBackup=$null}
        Save-Round $round
        Write-Host "Verified enabled rc.4 recovery snapshot: $recovery"
        & $pwsh -NoLogo -NoProfile -STA -File $installer -Rollback $state.Backup
        if ($LASTEXITCODE -ne 0) { throw 'Rollback failed; recovery snapshot retained.' }
        Assert-Rc3Files
        $round.Phase='RolledBack'
        Save-Round $round
        [pscustomobject]@{Phase=$Phase;RestoredRc3FilesVerified=$state.Before.Count;PythonFilesRemoved=2;EnabledRecoveryFilesVerified=$expected.Count;Recovery=$recovery;ProfileVerified=$true;RestartRequired=$true;Pass=$true} | ConvertTo-Json
        return
    }
    $round = Get-Content -LiteralPath $roundPath -Raw | ConvertFrom-Json -AsHashtable
    if ($round.InstallCheckpointHash -cne $stateHash -or $round.LifecycleCheckpointHash -cne $lifeHash -or $round.RecoveryHashes.Count -ne 24 -or
        $round.RecoveryHashes['config.json'] -cne $life.EnabledHash) { throw 'Round-trip checkpoint mismatch.' }
    Assert-Snapshot $round.Recovery $round.RecoveryHashes
    Assert-PreviousExited $round
    if ($Phase -eq 'Reinstall') {
        if ($round.Phase -cne 'RolledBack') { throw 'Expected completed rollback.' }
        Assert-Runtime '1.3.0-rc.3' $false
        Assert-Rc3Files
        Write-Host 'PASS: Fresh rc.3 startup, original package/config/profile restored, Python launcher absent.'
        $oldBackups = @(Get-ChildItem -LiteralPath $backupRoot -Directory | Select-Object -ExpandProperty FullName)
        $round.Phase='Reinstalling'; $round.OwnerPid=$PID; $round.OwnerTicks=$ticks; $round.Candidate=$candidate
        Save-Round $round
        & $pwsh -NoLogo -NoProfile -STA -File $installer
        $installerExit = $LASTEXITCODE
        $added = @(Get-ChildItem -LiteralPath $backupRoot -Directory | Where-Object { $_.FullName -notin $oldBackups })
        if ($added.Count -ne 1) { throw 'Expected exactly one reinstall backup.' }
        $round.ReinstallBackup=$added[0].FullName
        Save-Round $round
        if ($installerExit -ne 0) { throw 'Reinstall failed; checkpoints retained.' }
        Assert-Snapshot $round.ReinstallBackup $state.Before
        Assert-Hashes $installed $state.Source
        if ((Hash-File $configPath) -cne $state.Before['config.json'] -or (Hash-File $profilePath) -cne $state.ProfileHash) { throw 'Reinstall changed config/profile bytes.' }
        $round.Phase='Reinstalled'; Save-Round $round
        [pscustomobject]@{Phase=$Phase;FreshRc3Verified=$true;ReinstalledPackageFilesVerified=$state.Source.Count;ReinstallBackupFilesVerified=$state.Before.Count;ReinstallBackup=$round.ReinstallBackup;OriginalConfigUnchanged=$true;ProfileVerified=$true;RestartRequired=$true;Pass=$true} | ConvertTo-Json
        return
    }
    if ($round.Phase -cne 'Reinstalled') { throw 'Expected completed reinstall.' }
    Assert-Runtime '1.3.0-rc.4' $false
    Assert-Snapshot $round.ReinstallBackup $state.Before
    Assert-Hashes $installed $state.Source
    if ((Hash-File $configPath) -cne $state.Before['config.json']) { throw 'Expected exact original default-off config.' }
    Write-Host 'PASS: Fresh rc.4 default-off startup after reinstall.'
    $temp = "$configPath.$PID.$([guid]::NewGuid().ToString('N')).roundtrip.tmp"
    Copy-Item -LiteralPath (Join-Path (Join-Path $round.Recovery 'files') 'config.json') -Destination $temp
    if ((Hash-File $temp) -cne $life.EnabledHash -or (Hash-File $configPath) -cne $state.Before['config.json']) { throw 'Configuration changed before restoration.' }
    [IO.File]::Replace($temp,$configPath,[NullString]::Value)
    $temp = $null
    MarchSignal reload
    Assert-Runtime '1.3.0-rc.4' $true
    if ((Hash-File $configPath) -cne $life.EnabledHash -or (Hash-File $profilePath) -cne $state.ProfileHash -or
        $candidate -ieq $global:MarchSignalNpxCandidatePath -or (Test-Path -LiteralPath $candidate) -or
        (Hash-File $statePath) -cne $stateHash -or (Hash-File $lifePath) -cne $lifeHash) { throw 'Final round-trip integrity failed.' }
    Assert-Hashes $installed $round.RecoveryHashes
    $round.Phase='Verified'; Save-Round $round
    [pscustomobject]@{Phase=$Phase;Version='1.3.0-rc.4';DefaultOffStartupVerified=$true;PythonIntegrationEnabled=$true;EnabledConfigHashRestored=$true;RestoredRc4FilesVerified=$round.RecoveryHashes.Count;OriginalBackupVerified=$true;ReinstallBackupVerified=$true;RecoverySnapshotVerified=$true;OriginalCheckpointsUnchanged=$true;ProfileVerified=$true;NpxActive=$true;OldCandidateRemoved=$true;RemainingMonitorRunspaces=0;Pass=$true} | ConvertTo-Json
} finally {
    if ($temp -and [IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    $global:LASTEXITCODE = $oldExit
}
