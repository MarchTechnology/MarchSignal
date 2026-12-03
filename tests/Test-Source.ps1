$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
foreach ($file in Get-ChildItem -LiteralPath $root -Recurse -Filter '*.ps1' -File) {
    $tokens = $null; $errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$tokens,[ref]$errors)
    if ($errors.Count) { throw "$($file.Name): $($errors[0].Message)" }
}
$config = Get-Content -LiteralPath (Join-Path $root 'config.default.json') -Raw | ConvertFrom-Json
if ($config.MinimumSeconds -ne 5 -or $config.ReminderSeconds -ne 60 -or $config.ShowCommandLine -or $config.ShowGitQuestion) { throw 'Unexpected default config.' }
Add-Type -Path (Join-Path $root 'NativeCallback103.cs') -ErrorAction Stop
if (-not [MarchSignal.DirectToast103].GetMethod('Handle')) { throw 'Native callback unavailable.' }
Write-Host 'PASS: PowerShell parser, default configuration, and callback compilation.'
