$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
foreach ($file in Get-ChildItem -LiteralPath $root -Recurse -Filter '*.ps1' -File) {
    $tokens = $null; $errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$tokens,[ref]$errors)
    if ($errors.Count) {
        $details = foreach ($error in $errors) {
            '{0}:{1}:{2}: {3}' -f $file.Name,$error.Extent.StartLineNumber,$error.Extent.StartColumnNumber,$error.Message
        }
        throw ($details -join [Environment]::NewLine)
    }
}
$config = Get-Content -LiteralPath (Join-Path $root 'config.default.json') -Raw | ConvertFrom-Json
if ($config.MinimumSeconds -ne 5 -or $config.ReminderSeconds -ne 60 -or $config.ShowCommandLine -or $config.ShowGitQuestion) { throw 'Unexpected default config.' }
Add-Type -Path (Join-Path $root 'NativeCallback103.cs') -ErrorAction Stop
if (-not [MarchSignal.DirectToast103].GetMethod('Handle')) { throw 'Native callback unavailable.' }
Write-Host 'PASS: PowerShell parser, default configuration, and callback compilation.'

# Isolated renderer contract: stub BurntToast, never send a real toast or register COM.
. (Join-Path $root 'Interaction.ps1')
function Initialize-MarchSignalDirectActivation {}
function New-BTText { param($Content) $Content }
function New-BTBinding { param($Children) @{ Children = $Children } }
function New-BTVisual { param($BindingGeneric) @{ Binding = $BindingGeneric } }
function New-BTContent {
    [CmdletBinding()]
    param($Visual,$ActivationType,$Launch,$Duration)
    [pscustomobject]@{ Launch=$Launch; ActivationType=$ActivationType; Duration=$Duration }
}
function Submit-BTNotification {
    [CmdletBinding()]
    param($Content,$UniqueIdentifier,$ExpirationTime)
    $script:CapturedToast = $Content
}
$token = '0123456789abcdef0123456789abcdef'
$id = 'mr-0123456789abc'
$common = @{Token=$token; Title='test'; Message='test'; Detail='test'; Id=$id}
Show-MarchSignalToast @common
if ($script:CapturedToast.Launch -cne "marchsignal-direct:completion/$token" -or $script:CapturedToast.ActivationType -ne 'Foreground') { throw 'Completion payload mismatch.' }
Show-MarchSignalToast @common -Action
if ($script:CapturedToast.Launch -cne "marchsignal-direct:action/$token" -or $script:CapturedToast.Duration -ne 'Long') { throw 'Git action payload mismatch.' }
Show-MarchSignalToast @common -Action -ReadHost
if ($script:CapturedToast.Launch -cne "marchsignal-direct:readhost/$token/$id" -or $script:CapturedToast.Duration -ne 'Long') { throw 'Read-Host payload mismatch.' }
$rejected = $false
try { Show-MarchSignalToast @common -ReadHost } catch {
    if ($_.Exception.Message -ne 'Invalid Read-Host notification.') { throw }
    $rejected = $true
}
if (-not $rejected) { throw 'Read-Host without Action was accepted.' }
$common.Id = 'invalid'
$rejected = $false
try { Show-MarchSignalToast @common -Action -ReadHost } catch {
    if ($_.Exception.Message -ne 'Invalid Read-Host notification.') { throw }
    $rejected = $true
}
if (-not $rejected) { throw 'Invalid Read-Host monitor ID was accepted.' }
Write-Host 'PASS: Completion, Git action and Read-Host payload contracts (mocked).'
