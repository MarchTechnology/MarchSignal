# M4-D2-D2-B2-A: install rc.4 over rc.3 and verify the exact rollback snapshot.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('Install','Verify')][string]$Phase)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$installed = Join-Path $HOME '.config\powershell\MarchSignal'
$profilePath = $PROFILE.CurrentUserCurrentHost
$checkpoint = Join-Path $env:LOCALAPPDATA 'MarchSignal\rc4-install-checkpoint.json'
$backupRoot = Join-Path $installed 'backups'
$oldFiles = @('ConsoleWindow.ps1','Interaction.ps1','NativeCallback103.cs','GitAskYesNo.ps1','git-ask-yesno.sh','MarchSignal.ps1','config.default.json','Install.ps1','Update.ps1','README.md','ReadHost.ps1','ReadHostMonitor.ps1','NpmIntegration.ps1','NpmMonitor.ps1','NpmTraceState.ps1','NpmPreload.cjs','NpmLauncher.ps1','NpmProfilePatch.ps1','NpxRouting.ps1','NpxIntegration.ps1')
$newFiles = @('PythonIntegration.ps1','MarchSignalPython.py')
$tracked = @($oldFiles + $newFiles + 'config.json' + 'source-repo.txt')
$oldExit = $global:LASTEXITCODE

function Get-Rc4FileHash {
    param([string]$Path)
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Expected regular file: $Path"
    }
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}

function Assert-Rc4Snapshot {
    param([hashtable]$State)
    if (-not $State.Backup -or -not [IO.Directory]::Exists($State.Backup)) { throw 'Rollback backup not recorded.' }
    if ((Split-Path -Parent $State.Backup) -ine $backupRoot) { throw 'Unexpected backup location.' }
    $manifest = Get-Content -LiteralPath (Join-Path $State.Backup 'manifest.json') -Raw | ConvertFrom-Json
    if ($manifest.Product -cne 'MarchSignal' -or $manifest.Destination -ine $installed -or
        $manifest.ProfilePath -ine $profilePath -or -not $manifest.ProfileExisted) { throw 'Rollback manifest identity mismatch.' }
    if (@(Compare-Object @($State.Before.Keys | Sort-Object) @($manifest.ExistingFiles | Sort-Object)).Count) {
        throw 'Rollback manifest file membership mismatch.'
    }
    foreach ($name in $State.Before.Keys) {
        if ((Get-Rc4FileHash (Join-Path (Join-Path $State.Backup 'files') $name)) -cne $State.Before[$name]) {
            throw "Rollback snapshot hash mismatch: $name"
        }
    }
    foreach ($name in $newFiles) {
        if ($name -in $manifest.ExistingFiles -or (Test-Path -LiteralPath (Join-Path (Join-Path $State.Backup 'files') $name))) {
            throw "New file unexpectedly in rc.3 snapshot: $name"
        }
    }
    if ((Get-Rc4FileHash (Join-Path $State.Backup 'profile.ps1')) -cne $State.ProfileHash) { throw 'Rollback profile mismatch.' }
    [pscustomobject]@{ Backup=$State.Backup; BackupFilesVerified=$State.Before.Count; NewFilesAbsent=$true; BackupProfileVerified=$true }
}

try {
    if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost') { throw 'Windows ConsoleHost required.' }
    $status = MarchSignal status
    if ($status.ConfigPath -ine (Join-Path $installed 'config.json') -or -not $status.Enabled -or
        -not $status.InteractionEnabled -or -not $status.NpmProfileCooperative -or -not $status.NpxLookup.Active -or
        -not $status.ReadHostHookActive -or -not $status.GitHookActive -or -not $status.CompletionHookActive -or
        (Test-Path Env:NODE_OPTIONS) -or (Test-Path Env:MARCHSIGNAL_PYTHON_TRACE)) {
        throw 'Unexpected existing MarchSignal runtime.'
    }
    $head = (& git -C $root rev-parse HEAD).Trim()
    if ($LASTEXITCODE -ne 0) { throw 'Git HEAD unavailable.' }
    $dirty = @(& git -C $root status --porcelain)
    if ($LASTEXITCODE -ne 0 -or $dirty.Count) { throw 'Expected clean source checkout.' }
    $raw = Get-Content -LiteralPath $status.ConfigPath -Raw | ConvertFrom-Json -AsHashtable
    if ($raw.Contains('PythonIntegrationEnabled') -and ($raw.PythonIntegrationEnabled -isnot [bool] -or $raw.PythonIntegrationEnabled)) {
        throw 'Expected missing or false PythonIntegrationEnabled for default-off acceptance.'
    }
    $python = Get-Command python -ErrorAction Stop
    $expectedPython = Join-Path $HOME '.platformio\penv\Scripts\python.exe'
    $expectedPythonHash = '137C474A645A9471AB3A369084E7CD573CD8B7FF8F81CB85363FFFDF5904106C'
    if ($python.CommandType -ne 'Application' -or $python.Path -ine $expectedPython -or
        (Get-Rc4FileHash $python.Path) -cne $expectedPythonHash) { throw 'Audited Python identity changed.' }
    if (@(Get-Runspace | Where-Object { $_.Name -like 'MarchSignal.ReadHost.*' -or $_.Name -like 'MarchSignal.Npm.*' -or $_.Name -like 'MarchSignal.Python*' }).Count) {
        throw 'Existing interaction monitor active.'
    }
    if ($Phase -eq 'Install') {
        if ($status.Version -ne '1.3.0-rc.3' -or (Test-Path -LiteralPath $checkpoint)) { throw 'Expected rc.3 and no existing rc.4 checkpoint.' }
        if (Get-Command Invoke-MarchSignalPython -ErrorAction Ignore) { throw 'Existing Python launcher command; inspect before installing.' }
        foreach ($name in $newFiles) {
            if (Test-Path -LiteralPath (Join-Path $installed $name)) { throw "Unexpected pre-existing candidate file: $name" }
        }
        $before = @{}
        foreach ($name in @($oldFiles + 'config.json' + 'source-repo.txt')) { $before[$name] = Get-Rc4FileHash (Join-Path $installed $name) }
        $source = @{}
        foreach ($name in @($oldFiles + $newFiles)) { $source[$name] = Get-Rc4FileHash (Join-Path $root $name) }
        $state = @{
            SourceHead=$head; InstallPid=$PID; InstallStartTicks=(Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks.ToString()
            Destination=$installed; ProfilePath=$profilePath; ProfileHash=(Get-Rc4FileHash $profilePath)
            Before=$before; Source=$source; Backup=$null
        }
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $checkpoint) -Force
        $state | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $checkpoint -Encoding utf8
        $oldBackups = @(Get-ChildItem -LiteralPath $backupRoot -Directory -ErrorAction Ignore | Select-Object -ExpandProperty FullName)
        & (Join-Path $PSHOME 'pwsh.exe') -NoLogo -NoProfile -STA -File (Join-Path $root 'Install.ps1')
        $installerExit = $LASTEXITCODE
        $added = @(Get-ChildItem -LiteralPath $backupRoot -Directory | Where-Object { $_.FullName -notin $oldBackups })
        if ($added.Count -ne 1) { throw 'Expected exactly one new installer backup; checkpoint retained.' }
        $state.Backup = $added[0].FullName
        $state | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $checkpoint -Encoding utf8
        if ($installerExit -ne 0) { throw 'Installer failed; inspect retained checkpoint and backup.' }
        Assert-Rc4Snapshot $state | ConvertTo-Json
        foreach ($name in $state.Source.Keys) {
            if ((Get-Rc4FileHash (Join-Path $installed $name)) -cne $state.Source[$name]) { throw "Installed package mismatch: $name" }
        }
        if ((Get-Rc4FileHash $profilePath) -cne $state.ProfileHash -or (Get-Rc4FileHash $status.ConfigPath) -cne $state.Before['config.json']) {
            throw 'Profile/config bytes changed unexpectedly.'
        }
        Write-Host "PASS: rc.4 installed; package files and rc.3 rollback snapshot verified. Checkpoint: $checkpoint"
        return
    }
    if (-not (Test-Path -LiteralPath $checkpoint -PathType Leaf)) { throw 'Missing install checkpoint.' }
    $state = Get-Content -LiteralPath $checkpoint -Raw | ConvertFrom-Json -AsHashtable
    if ($state.SourceHead -cne $head -or $state.Destination -ine $installed -or $state.ProfilePath -ine $profilePath) { throw 'Checkpoint identity mismatch.' }
    if ($PID -eq $state.InstallPid -and (Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks.ToString() -ceq $state.InstallStartTicks) {
        throw 'Fresh PowerShell session required.'
    }
    if ($status.Version -ne '1.3.0-rc.4' -or -not $status.PythonLauncherAvailable -or
        $status.PythonIntegrationEnabled -isnot [bool] -or $status.PythonIntegrationEnabled) {
        throw 'Expected installed rc.4 with Python integration default off.'
    }
    $launcher = Get-Command Invoke-MarchSignalPython -CommandType Function -ErrorAction Stop
    if ($launcher.ScriptBlock.File -ine (Join-Path $installed 'PythonIntegration.ps1')) { throw 'Installed launcher identity mismatch.' }
    Assert-Rc4Snapshot $state | ConvertTo-Json
    foreach ($name in $state.Source.Keys) {
        if ((Get-Rc4FileHash (Join-Path $installed $name)) -cne $state.Source[$name] -or
            (Get-Rc4FileHash (Join-Path $root $name)) -cne $state.Source[$name]) { throw "Package hash mismatch: $name" }
    }
    $integrity = [pscustomobject]@{
        Version=$status.Version; PythonIntegrationEnabled=$status.PythonIntegrationEnabled; PythonLauncherAvailable=$status.PythonLauncherAvailable
        InstalledPackageFilesVerified=$state.Source.Count
        ProfileUnchanged=((Get-Rc4FileHash $profilePath) -ceq $state.ProfileHash)
        ConfigUnchanged=((Get-Rc4FileHash $status.ConfigPath) -ceq $state.Before['config.json'])
        SourceRepoCorrect=((Get-Content -LiteralPath (Join-Path $installed 'source-repo.txt') -Raw).Trim() -ieq $root)
        PythonIdentityVerified=$true; NpxActive=$status.NpxLookup.Active; NpmProfileCooperative=$status.NpmProfileCooperative
        GitActive=$status.GitHookActive; ReadHostActive=$status.ReadHostHookActive; CompletionActive=$status.CompletionHookActive
        NodeOptionsAbsent=(-not (Test-Path Env:NODE_OPTIONS)); PythonTraceAbsent=(-not (Test-Path Env:MARCHSIGNAL_PYTHON_TRACE))
        RemainingMonitorRunspaces=0
    }
    $integrity | ConvertTo-Json
    if (-not ($integrity.ProfileUnchanged -and $integrity.ConfigUnchanged -and $integrity.SourceRepoCorrect)) { throw 'Installed configuration integrity failed.' }
    Write-Host 'PASS: rc.4 fresh-session default-off installation. Keep rollback checkpoint.'
} finally {
    $global:LASTEXITCODE = $oldExit
}
