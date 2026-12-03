# M4-D2-D2-B2-C: verify installed rc.4 configuration lifecycle without reinstalling.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('Disable','Enable','VerifyFresh')][string]$Phase)
$ErrorActionPreference = 'Stop'
$oldExit = $global:LASTEXITCODE
$statePath = Join-Path $env:LOCALAPPDATA 'MarchSignal\rc4-install-checkpoint.json'
$lifecyclePath = Join-Path $env:LOCALAPPDATA 'MarchSignal\rc4-python-lifecycle.json'
$installed = Join-Path $HOME '.config\powershell\MarchSignal'
$root = Split-Path -Parent $PSScriptRoot
$temp = $null

function Assert-LifecycleRuntime {
    param([bool]$Expected)
    $s = MarchSignal status
    if ($s.Version -cne '1.3.0-rc.4' -or $s.ConfigPath -ine (Join-Path $installed 'config.json') -or
        $s.PythonIntegrationEnabled -isnot [bool] -or $s.PythonIntegrationEnabled -ne $Expected -or
        -not $s.Enabled -or -not $s.InteractionEnabled -or -not $s.PythonLauncherAvailable -or
        -not $s.NpxLookup.Active -or -not $s.NpxLookupEnabled -or -not $s.NpmProfileCooperative -or
        -not $s.GitHookActive -or -not $s.ReadHostHookActive -or -not $s.CompletionHookActive -or
        $s.HostApartment -ne 'STA' -or $s.LegacyProtocolRegistered -or
        (Test-Path Env:NODE_OPTIONS) -or (Test-Path Env:MARCHSIGNAL_PYTHON_TRACE)) {
        throw 'Unexpected installed lifecycle runtime state.'
    }
    $launcher = Get-Command Invoke-MarchSignalPython -CommandType Function -ErrorAction Stop
    if ($launcher.ScriptBlock.File -ine (Join-Path $installed 'PythonIntegration.ps1')) { throw 'Installed launcher ownership changed.' }
    $candidate = $global:MarchSignalNpxCandidatePath
    if (-not $candidate -or -not [IO.File]::Exists($candidate) -or
        (Split-Path -Parent $candidate) -ine (Join-Path $env:LOCALAPPDATA 'MarchSignal\npx-candidates') -or
        [IO.Path]::GetFileName($candidate) -cnotmatch ('^npx-' + $PID + '-[0-9]+-[0-9a-f]{32}\.ps1$')) {
        throw 'Expected owned npx candidate.'
    }
    if (@(Get-Runspace | Where-Object { $_.Name -like 'MarchSignal.ReadHost.*' -or $_.Name -like 'MarchSignal.Npm.*' -or $_.Name -like 'MarchSignal.Python*' }).Count) {
        throw 'Interaction runspace active.'
    }
    $s
}

function Assert-ConfigOnly {
    param([System.Collections.IDictionary]$Config,[bool]$Expected)
    if ($Config.PythonIntegrationEnabled -isnot [bool] -or $Config.PythonIntegrationEnabled -ne $Expected) {
        throw 'Unexpected raw Python config value.'
    }
    $copy = ($Config | ConvertTo-Json -Depth 100 -Compress) | ConvertFrom-Json -AsHashtable
    $copy.Remove('PythonIntegrationEnabled')
    if (($copy | ConvertTo-Json -Depth 100 -Compress) -cne $baselineJson) {
        throw 'Unrelated configuration differs from original installation.'
    }
}

try {
    if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost') { throw 'Windows ConsoleHost required.' }
    $state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json -AsHashtable
    $stateHash = (Get-FileHash -LiteralPath $statePath).Hash
    if ($state.SourceHead -cne 'c52494c35a729929e8f514ab7016800ccd13ce18' -or
        $state.Destination -ine $installed -or
        $state.ProfilePath -ine $PROFILE.CurrentUserCurrentHost -or
        $state.Backup -ine (Join-Path $installed 'backups\20261203-222518-564-ba6be2d4') -or
        $state.Source.Count -ne 22 -or $state.Before.Count -ne 22) {
        throw 'Unexpected installation checkpoint.'
    }
    foreach ($name in $state.Source.Keys) {
        if ((Get-FileHash -LiteralPath (Join-Path $installed $name)).Hash -cne $state.Source[$name] -or
            (Get-FileHash -LiteralPath (Join-Path $root $name)).Hash -cne $state.Source[$name]) {
            throw "Package identity changed: $name"
        }
    }
    foreach ($name in $state.Before.Keys) {
        if ((Get-FileHash -LiteralPath (Join-Path (Join-Path $state.Backup 'files') $name)).Hash -cne $state.Before[$name]) {
            throw "Original rollback snapshot changed: $name"
        }
    }
    if ((Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash -cne $state.ProfileHash -or
        (Get-FileHash -LiteralPath (Join-Path $state.Backup 'profile.ps1')).Hash -cne $state.ProfileHash) {
        throw 'Profile identity changed.'
    }
    $baseConfig = Get-Content -LiteralPath (Join-Path $state.Backup 'files\config.json') -Raw | ConvertFrom-Json -AsHashtable
    $baseConfig.Remove('PythonIntegrationEnabled')
    $baselineJson = $baseConfig | ConvertTo-Json -Depth 100 -Compress
    $python = Get-Command python -ErrorAction Stop
    if ($python.CommandType -ne 'Application' -or $python.Path -ine (Join-Path $HOME '.platformio\penv\Scripts\python.exe') -or
        (Get-FileHash -LiteralPath $python.Path).Hash -cne '137C474A645A9471AB3A369084E7CD573CD8B7FF8F81CB85363FFFDF5904106C') {
        throw 'Python executable identity changed.'
    }
    $before = Assert-LifecycleRuntime ($Phase -ne 'Enable')
    $configPath = $before.ConfigPath
    $configHash = (Get-FileHash -LiteralPath $configPath).Hash
    $raw = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json -AsHashtable
    Assert-ConfigOnly $raw ($Phase -ne 'Enable')
    $ticks = (Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks.ToString()
    $oldCandidate = $global:MarchSignalNpxCandidatePath
    $pathBefore = $env:PATH
    if ($Phase -eq 'Disable') {
        if (Test-Path -LiteralPath $lifecyclePath) { throw 'Lifecycle checkpoint already exists; inspect before retry.' }
        $life = @{ InstallCheckpointHash=$stateHash; EnabledHash=$configHash; DisabledHash=$null; Phase='Disabling'; OwnerPid=$PID; OwnerTicks=$ticks; Candidate=$oldCandidate }
        $life | ConvertTo-Json | Set-Content -LiteralPath $lifecyclePath -Encoding utf8
    } else {
        $life = Get-Content -LiteralPath $lifecyclePath -Raw | ConvertFrom-Json -AsHashtable
        if ($life.InstallCheckpointHash -cne $stateHash) { throw 'Lifecycle checkpoint identity mismatch.' }
    }
    if ($Phase -eq 'VerifyFresh') {
        if ($life.Phase -cne 'Enabled' -or $configHash -cne $life.EnabledHash) { throw 'Expected persisted enabled configuration.' }
        $owner = Get-Process -Id $life.OwnerPid -ErrorAction Ignore
        if ($null -ne $owner -and $owner.StartTime.ToUniversalTime().Ticks.ToString() -ceq $life.OwnerTicks) { throw 'Previous lifecycle session still running.' }
        if ($oldCandidate -ieq $life.Candidate -or (Test-Path -LiteralPath $life.Candidate)) { throw 'Previous npx candidate not cleaned.' }
        [pscustomobject]@{
            Phase=$Phase; Pid=$PID; PreviousPid=$life.OwnerPid; Version=$before.Version
            PythonIntegrationEnabled=$before.PythonIntegrationEnabled; PythonLauncherAvailable=$before.PythonLauncherAvailable
            EnabledConfigHashRestored=$true; UnrelatedConfigUnchanged=$true; PreviousSessionExited=$true; StaleCandidateRemoved=$true
            NpxActive=$before.NpxLookup.Active; NpmProfileCooperative=$before.NpmProfileCooperative
            GitActive=$before.GitHookActive; ReadHostActive=$before.ReadHostHookActive; CompletionActive=$before.CompletionHookActive
            InstalledPackageFilesVerified=$state.Source.Count; BackupFilesVerified=$state.Before.Count
            ProfileVerified=$true; PythonIdentityVerified=$true; InstallCheckpointUnchanged=$true
            RemainingMonitorRunspaces=0; Pass=$true
        } | ConvertTo-Json
        return
    }
    if ($Phase -eq 'Enable' -and ($life.Phase -cne 'Disabled' -or $life.DisabledHash -cne $configHash -or
        $life.OwnerPid -ne $PID -or $life.OwnerTicks -cne $ticks)) { throw 'Expected disabled checkpoint in the same session.' }
    $target = $Phase -eq 'Enable'
    $raw['PythonIntegrationEnabled'] = $target
    $temp = "$configPath.$PID.$([guid]::NewGuid().ToString('N')).lifecycle.tmp"
    $raw | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $temp -Encoding utf8
    $newHash = (Get-FileHash -LiteralPath $temp).Hash
    if ($target -and $newHash -cne $life.EnabledHash) { throw 'Re-enable would not restore exact original enabled config bytes.' }
    if ((Get-FileHash -LiteralPath $configPath).Hash -cne $configHash) { throw 'Concurrent config modification detected.' }
    [IO.File]::Replace($temp,$configPath,[NullString]::Value)
    $temp = $null
    MarchSignal reload
    $after = Assert-LifecycleRuntime $target
    Assert-ConfigOnly (Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json -AsHashtable) $target
    if ((Get-FileHash -LiteralPath $configPath).Hash -cne $newHash -or
        $oldCandidate -ieq $global:MarchSignalNpxCandidatePath -or (Test-Path -LiteralPath $oldCandidate) -or
        $env:PATH -cne $pathBefore -or (Get-FileHash -LiteralPath $statePath).Hash -cne $stateHash -or
        (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash -cne $state.ProfileHash) {
        throw 'Reload lifecycle integrity failed.'
    }
    $life.Phase = if ($target) {'Enabled'} else {'Disabled'}
    if (-not $target) { $life.DisabledHash = $newHash }
    $life.Candidate = $global:MarchSignalNpxCandidatePath
    $life | ConvertTo-Json | Set-Content -LiteralPath $lifecyclePath -Encoding utf8
    [pscustomobject]@{
        Phase=$Phase; Pid=$PID; PythonIntegrationEnabled=$after.PythonIntegrationEnabled
        PythonLauncherAvailable=$after.PythonLauncherAvailable; NpxActive=$after.NpxLookup.Active
        NpmProfileCooperative=$after.NpmProfileCooperative; GitActive=$after.GitHookActive
        ReadHostActive=$after.ReadHostHookActive; CompletionActive=$after.CompletionHookActive
        OldCandidateRemoved=$true; NewCandidateRegistered=$true; UnrelatedConfigUnchanged=$true
        EnabledConfigHashRestored=($target -and $newHash -ceq $life.EnabledHash)
        InstalledPackageFilesVerified=$state.Source.Count; BackupFilesVerified=$state.Before.Count
        ProfileVerified=$true; PythonIdentityVerified=$true; InstallCheckpointUnchanged=$true
        RemainingMonitorRunspaces=0; Pass=$true
    } | ConvertTo-Json
} finally {
    if ($temp -and [IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    $global:LASTEXITCODE = $oldExit
}
