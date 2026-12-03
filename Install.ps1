# MarchSignal per-user installer and migration from the tested MarchNotify baseline.
[CmdletBinding(DefaultParameterSetName='Install')]
param(
    [Parameter(ParameterSetName='Uninstall',Mandatory)][switch]$Uninstall,
    [Parameter(ParameterSetName='Rollback',Mandatory)][string]$Rollback,
    [Parameter(ParameterSetName='Install')][ValidatePattern('^[0-9A-Fa-f]{64}$')][string]$NpmProfileBodySHA256
)
$ErrorActionPreference = 'Stop'
if (-not $IsWindows -or $PSVersionTable.PSVersion.Major -lt 7) { throw 'Requires PowerShell 7 on Windows.' }
$destination = Join-Path $HOME '.config\powershell\MarchSignal'
$legacy = Join-Path $HOME '.config\powershell\MarchNotify'
$profilePath = $PROFILE.CurrentUserCurrentHost
$begin = '# >>> MarchSignal managed loader >>>'
$end = '# <<< MarchSignal managed loader <<<'
$legacyBegin = '# >>> MarchNotify managed loader >>>'
$legacyEnd = '# <<< MarchNotify managed loader <<<'
$files = @('ConsoleWindow.ps1','Interaction.ps1','NativeCallback103.cs','GitAskYesNo.ps1','git-ask-yesno.sh','MarchSignal.ps1','config.default.json','Install.ps1','Update.ps1','README.md','ReadHost.ps1','ReadHostMonitor.ps1','NpmIntegration.ps1','NpmMonitor.ps1','NpmTraceState.ps1','NpmPreload.cjs','NpmLauncher.ps1','NpmProfilePatch.ps1','NpxRouting.ps1','NpxIntegration.ps1','PythonIntegration.ps1','MarchSignalPython.py')
$optional = @('PythonIntegration.ps1','MarchSignalPython.py','ReadHost.ps1','ReadHostMonitor.ps1','NpmIntegration.ps1','NpmMonitor.ps1','NpmTraceState.ps1','NpmPreload.cjs','NpmLauncher.ps1','NpmProfilePatch.ps1','NpxRouting.ps1','NpxIntegration.ps1')
$tracked = @($files + $optional + 'config.json' + 'source-repo.txt' | Select-Object -Unique)
function Get-LoaderPattern([string]$Start,[string]$Finish) {
    '(?ms)^' + [regex]::Escape($Start) + '\r?\n.*?^' + [regex]::Escape($Finish) + '[ \t]*(?:\r?\n|$)'
}
function Assert-Parse([string]$Source,[string]$Label) {
    $tokens = $null; $errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseInput($Source,[ref]$tokens,[ref]$errors)
    if ($errors.Count) { throw "$Label syntax error: $($errors[0].Message)" }
}
function Restore-Snapshot([string]$Path) {
    $manifest = Get-Content -LiteralPath (Join-Path $Path 'manifest.json') -Raw | ConvertFrom-Json
    if ($manifest.Product -ne 'MarchSignal' -or $manifest.ProfilePath -ne $profilePath -or $manifest.Destination -ne $destination) { throw 'Backup does not match this user/profile.' }
    foreach ($name in $tracked) {
        $saved = Join-Path (Join-Path $Path 'files') $name
        if ($name -in $manifest.ExistingFiles -and -not (Test-Path -LiteralPath $saved -PathType Leaf)) { throw "Incomplete backup: $name" }
    }
    if ($manifest.ProfileExisted) { Assert-Parse (Get-Content -LiteralPath (Join-Path $Path 'profile.ps1') -Raw) 'backup profile' }
    $null = New-Item -ItemType Directory -Path $destination -Force
    foreach ($name in $tracked) {
        $target = Join-Path $destination $name
        if ($name -in $manifest.ExistingFiles) { Copy-Item -LiteralPath (Join-Path (Join-Path $Path 'files') $name) -Destination $target -Force }
        elseif (Test-Path -LiteralPath $target -PathType Leaf) { Remove-Item -LiteralPath $target -Force }
    }
    if ($manifest.ProfileExisted) {
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $profilePath) -Force
        Copy-Item -LiteralPath (Join-Path $Path 'profile.ps1') -Destination $profilePath -Force
    } elseif (Test-Path -LiteralPath $profilePath -PathType Leaf) { Remove-Item -LiteralPath $profilePath -Force }
}
if ($PSCmdlet.ParameterSetName -eq 'Rollback') {
    Restore-Snapshot (Resolve-Path -LiteralPath $Rollback).Path
    Write-Host 'PASS: Previous files and profile restored. Restart all PowerShell sessions.'
    return
}
$profileExists = Test-Path -LiteralPath $profilePath -PathType Leaf
$profileText = if ($profileExists) { [string](Get-Content -LiteralPath $profilePath -Raw) } else { '' }
$pattern = Get-LoaderPattern $begin $end
$legacyPattern = Get-LoaderPattern $legacyBegin $legacyEnd
$hits = [regex]::Matches($profileText,$pattern)
$legacyHits = [regex]::Matches($profileText,$legacyPattern)
if ($hits.Count -gt 1 -or $legacyHits.Count -gt 1 -or ($hits.Count -and $legacyHits.Count)) { throw 'Duplicate/conflicting loader markers. Repair profile before proceeding.' }
$newProfile = [regex]::Replace($profileText,$pattern,'')
if ($newProfile.Contains($begin) -or $newProfile.Contains($end)) { throw 'Incomplete MarchSignal markers. No changes made.' }
if (-not $Uninstall) {
    $newProfile = [regex]::Replace($newProfile,$legacyPattern,'')
    if ($newProfile.Contains($legacyBegin) -or $newProfile.Contains($legacyEnd)) { throw 'Incomplete legacy markers. No changes made.' }
    if ($newProfile -match '(?im)^# MarchNotify - Background Command Notifications\s*$|^\s*function\s+(?:global:)?Invoke-MarchNotify\b|^\s*\$global:MarchNotifyActivationRegistered\s*=|^\s*\.\s+.*MarchNotify[\\/]MarchNotify\.ps1') { throw 'Unmarked legacy integration found. Remove only that integration after backup.' }
    if (Test-Path 'HKCU:\Software\Classes\marchnotify-local') { throw 'Legacy URI handler still registered. Upgrade MarchNotify to 1.0.2 or retire its owned handler first.' }
    foreach ($name in $files) {
        $source = Join-Path $PSScriptRoot $name
        if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw "Missing package file: $name" }
        if ($name.EndsWith('.ps1')) { Assert-Parse (Get-Content -LiteralPath $source -Raw) $name }
    }
    Import-Module BurntToast -MinimumVersion 1.1.0 -Global -ErrorAction Stop
    if (-not ('MarchSignal.DirectToast103' -as [type])) { Add-Type -Path (Join-Path $PSScriptRoot 'NativeCallback103.cs') -ErrorAction Stop }
    $event = [Microsoft.Toolkit.Uwp.Notifications.ToastNotificationManagerCompat].GetEvent('OnActivated')
    if ($null -eq $event) { throw 'Toolkit activation event unavailable.' }
    $invoke = $event.EventHandlerType.GetMethod('Invoke')
    $parameters = $invoke.GetParameters()
    if ($invoke.ReturnType -ne [void] -or $parameters.Count -ne 1 -or $null -eq $parameters[0].ParameterType.GetProperty('Argument')) { throw 'Unsupported Toolkit event signature.' }
    $null = [Delegate]::CreateDelegate($event.EventHandlerType,[MarchSignal.DirectToast103].GetMethod('Handle'),$true)
    if ($hits.Count -eq 1) { $newProfile = $profileText }
    else {
        $loader = "$begin`r`n" + '. "$HOME\.config\powershell\MarchSignal\MarchSignal.ps1"' + "`r`n$end`r`n"
        if ($legacyHits.Count -eq 1) { $newProfile = $profileText.Substring(0,$legacyHits[0].Index) + $loader + $profileText.Substring($legacyHits[0].Index + $legacyHits[0].Length) }
        else { $newProfile = $newProfile.TrimEnd() + "`r`n`r`n" + $loader }
    }
    $candidateConfig = Join-Path $destination 'config.json'
    if (-not (Test-Path -LiteralPath $candidateConfig -PathType Leaf)) {
        $candidateConfig = Join-Path $legacy 'config.json'
        if (-not (Test-Path -LiteralPath $candidateConfig -PathType Leaf)) { $candidateConfig = Join-Path $PSScriptRoot 'config.default.json' }
    }
    $null = Get-Content -LiteralPath $candidateConfig -Raw | ConvertFrom-Json -ErrorAction Stop
}
if ($NpmProfileBodySHA256) {
    . (Join-Path $PSScriptRoot 'NpmProfilePatch.ps1')
    $patch = Get-MarchSignalNpmProfilePatch -ProfileText $newProfile -ExpectedBodyHash $NpmProfileBodySHA256
    $newProfile = $patch.Text
    Write-Host "Cooperative npm profile: changed=$($patch.Changed); candidate=$($patch.CandidateHash)"
}
Assert-Parse $newProfile 'updated profile'
$backup = Join-Path (Join-Path $destination 'backups') ((Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '-' + [guid]::NewGuid().ToString('N').Substring(0,8))
$null = New-Item -ItemType Directory -Path (Join-Path $backup 'files')
$existing = @()
foreach ($name in $tracked) {
    $path = Join-Path $destination $name
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        Copy-Item -LiteralPath $path -Destination (Join-Path (Join-Path $backup 'files') $name)
        $existing += $name
    }
}
if ($profileExists) { Copy-Item -LiteralPath $profilePath -Destination (Join-Path $backup 'profile.ps1') }
@{Product='MarchSignal';ProfilePath=$profilePath;Destination=$destination;ExistingFiles=$existing;ProfileExisted=$profileExists} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $backup 'manifest.json') -Encoding utf8
try {
    if (-not $Uninstall) {
        foreach ($name in $files) {
            $source = Join-Path $PSScriptRoot $name; $target = Join-Path $destination $name
            if ([IO.Path]::GetFullPath($source) -ne [IO.Path]::GetFullPath($target)) { Copy-Item -LiteralPath $source -Destination $target -Force }
        }
        foreach ($name in $optional) {
            if ($name -notin $files) {
                $target = Join-Path $destination $name
                if (Test-Path -LiteralPath $target -PathType Leaf) { Remove-Item -LiteralPath $target -Force }
            }
        }
        $config = Join-Path $destination 'config.json'
        if (-not (Test-Path -LiteralPath $config)) { Copy-Item -LiteralPath $candidateConfig -Destination $config }
        if (Test-Path -LiteralPath (Join-Path $PSScriptRoot '.git')) {
            Set-Content -LiteralPath (Join-Path $destination 'source-repo.txt') -Value ([IO.Path]::GetFullPath($PSScriptRoot)) -Encoding utf8
        }
    }
    if ($newProfile -cne $profileText) {
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $profilePath) -Force
        [IO.File]::WriteAllText($profilePath,$newProfile,[Text.UTF8Encoding]::new($false))
    }
} catch {
    $failure = $_
    try { Restore-Snapshot $backup } catch { Write-Warning "Automatic restoration incomplete: $_. Backup: $backup" }
    throw $failure
}
if ($Uninstall) { Write-Host 'PASS: MarchSignal loader removed. Files/config retained.' }
else { Write-Host 'PASS: MarchSignal installed. Existing MarchNotify data retained.' }
Write-Host "Backup: $backup"
Write-Host 'Save work, close all PowerShell windows, clear old notifications, then reopen.'
