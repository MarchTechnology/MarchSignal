# Shared config and toast renderer. Import BurntToast only when needed.
function Get-MarchSignalConfig {
    $c = [ordered]@{ Enabled = $true; MinimumSeconds = 5; GitEnabled = $true; ReadHostEnabled = $true; ReminderSeconds = 60; ShowCommandLine = $false; ShowGitQuestion = $false }
    $path = Join-Path $PSScriptRoot 'config.json'
    if (Test-Path -LiteralPath $path) {
        $j = Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        foreach ($k in @('Enabled','GitEnabled','ReadHostEnabled','ShowCommandLine','ShowGitQuestion')) {
            if ($j.Contains($k)) {
                if ($j[$k] -isnot [bool]) { throw "Invalid boolean config: $k" }
                $c[$k] = $j[$k]
            }
        }
        foreach ($k in @('MinimumSeconds','ReminderSeconds')) {
            if ($j.Contains($k)) {
                if ($j[$k] -isnot [ValueType] -or $j[$k] -is [bool] -or $j[$k] -lt 0 -or $j[$k] -gt 86400 -or [math]::Truncate($j[$k]) -ne $j[$k]) { throw "Invalid seconds config: $k" }
                $c[$k] = [int]$j[$k]
            }
        }
        if ($c.ReminderSeconds -gt 0 -and $c.ReminderSeconds -lt 10) { throw 'ReminderSeconds must be 0 or >= 10.' }
    }
    return $c
}

function Initialize-MarchSignalDirectActivation {
    if (-not ('MarchSignal.DirectToast103' -as [type])) {
        Add-Type -Path (Join-Path $PSScriptRoot 'NativeCallback103.cs') -ErrorAction Stop
    }
    if (-not [MarchSignal.DirectToast103]::Registered) {
        Import-Module BurntToast -MinimumVersion 1.1.0 -Global -ErrorAction Stop
        [MarchSignal.DirectToast103]::Register(
            [Microsoft.Toolkit.Uwp.Notifications.ToastNotificationManagerCompat],
            (Join-Path $env:LOCALAPPDATA 'MarchSignal')
        )
    }
}

function Show-MarchSignalToast {
    param([string]$Token, [string]$Title, [string]$Message, [string]$Detail, [string]$Id, [switch]$Action, [switch]$ReadHost)
    if ($Token -cnotmatch '^[0-9a-f]{32}$') { throw 'Invalid session token.' }
    Initialize-MarchSignalDirectActivation
    $binding = New-BTBinding -Children @(
        New-BTText -Content $Title
        New-BTText -Content $Message
        New-BTText -Content $Detail
    )
    $visual = New-BTVisual -BindingGeneric $binding
    $kind = if ($Action) { 'action' } else { 'completion' }
    $launch = "marchsignal-direct:${kind}/$Token"
    if ($ReadHost) {
        if (-not $Action -or $Id -cnotmatch '^mr-[0-9a-f]{13}
    if ($Action) { $params.Duration = 'Long' }
    $content = New-BTContent @params
    $null = Submit-BTNotification -Content $content -UniqueIdentifier $Id -ExpirationTime (Get-Date).AddHours(12) -ErrorAction Stop
}

function Remove-MarchSignalToast {
    param([string]$Id)
    try { Remove-BTNotification -UniqueIdentifier $Id -ErrorAction Stop } catch { }
}

function Get-MarchSignalProject {
    $name = Split-Path -Path $PWD.Path -Leaf
    if ([string]::IsNullOrWhiteSpace($name)) { return $PWD.Path }
    return $name
}
) { throw 'Invalid Read-Host notification.' }
        $launch = "marchsignal-direct:readhost/$Token/$Id"
    }
    $params = @{ Visual = $visual; ActivationType = 'Foreground'; Launch = $launch; ErrorAction = 'Stop' }
    if ($Action) { $params.Duration = 'Long' }
    $content = New-BTContent @params
    $null = Submit-BTNotification -Content $content -UniqueIdentifier $Id -ExpirationTime (Get-Date).AddHours(12) -ErrorAction Stop
}

function Remove-MarchSignalToast {
    param([string]$Id)
    try { Remove-BTNotification -UniqueIdentifier $Id -ErrorAction Stop } catch { }
}

function Get-MarchSignalProject {
    $name = Split-Path -Path $PWD.Path -Leaf
    if ([string]::IsNullOrWhiteSpace($name)) { return $PWD.Path }
    return $name
}
