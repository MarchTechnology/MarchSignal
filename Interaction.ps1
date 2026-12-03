# Shared config and toast renderer. Import BurntToast only when needed.
function Get-MarchSignalConfig {
    $c = [ordered]@{ Enabled = $true; MinimumSeconds = 5; GitEnabled = $true; ReadHostEnabled = $true; InteractionEnabled = $true; NpxLookupEnabled = $false; PythonIntegrationEnabled = $false; ReminderSeconds = 60; ShowCommandLine = $false; ShowGitQuestion = $false }
    $path = Join-Path $PSScriptRoot 'config.json'
    if (Test-Path -LiteralPath $path) {
        $j = Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        foreach ($k in @('Enabled','GitEnabled','ReadHostEnabled','InteractionEnabled','NpxLookupEnabled','PythonIntegrationEnabled','ShowCommandLine','ShowGitQuestion')) {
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
        # Only load the Toolkit assemblies on the caller; do not call its manager
        # methods before the dedicated MTA registrar performs first initialization.
        [MarchSignal.DirectToast103]::Register(
            [Microsoft.Toolkit.Uwp.Notifications.ToastNotificationManagerCompat],
            (Join-Path $env:LOCALAPPDATA 'MarchSignal')
        )
    }
}

function Show-MarchSignalToast {
    param([string]$Token, [string]$Title, [string]$Message, [string]$Detail, [string]$Id, [switch]$Action, [switch]$ReadHost, [switch]$Interaction, [Threading.ManualResetEventSlim]$StopSignal)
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
    if ($Interaction) {
        if (-not $Action -or $ReadHost -or $Id -cnotmatch '^mi-[0-9a-f]{13}$') {
            throw 'Invalid scoped interaction notification.'
        }
        $launch = "marchsignal-direct:interaction/$Token/$Id"
    }
    if ($ReadHost) {
        if (-not $Action -or $Id -cnotmatch '^mr-[0-9a-f]{13}$') {
            throw 'Invalid Read-Host notification.'
        }
        $launch = "marchsignal-direct:readhost/$Token/$Id"
    }
    $params = @{ Visual = $visual; ActivationType = 'Foreground'; Launch = $launch; ErrorAction = 'Stop' }
    if ($Action) { $params.Duration = 'Long' }
    $content = New-BTContent @params
    Submit-MarchSignalTransport -Content $content -Id $Id -StopSignal $StopSignal
}

function Submit-MarchSignalTransport {
    param($Content,[string]$Id,[Threading.ManualResetEventSlim]$StopSignal)
    # Preserve the literal-text normalization used by BurntToast without
    # constructing WinRT objects on the caller's apartment.
    $xml = $Content.GetContent()
    $xml = $xml -replace '<text(.*?)>{', '<text$1>'
    $xml = $xml.Replace('}</text>', '</text>').Replace('="{', '="').Replace('}" ', '" ')
    [MarchSignal.DirectToast103]::SubmitToast(
        [Windows.Data.Xml.Dom.XmlDocument],
        [Windows.UI.Notifications.ToastNotification],
        $xml, $Id, 5000, $StopSignal
    )
}

function Remove-MarchSignalTransport {
    param([string]$Id)
    [MarchSignal.DirectToast103]::RemoveToast($Id,1500)
}

function Remove-MarchSignalToast {
    param([string]$Id)
    try { Remove-MarchSignalTransport -Id $Id } catch { }
}

function Get-MarchSignalProject {
    $name = Split-Path -Path $PWD.Path -Leaf
    if ([string]::IsNullOrWhiteSpace($name)) { return $PWD.Path }
    return $name
}
