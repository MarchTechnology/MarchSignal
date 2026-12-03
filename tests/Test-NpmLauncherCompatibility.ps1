# Exercise the actual read-only audit once and validate the JSON contract.
# A compatibility mismatch is a valid audit result, not a serialization failure.
$ErrorActionPreference = 'Stop'
$path = Join-Path $PSScriptRoot 'Get-NpmLauncherCompatibility.ps1'
$tokens = $null
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
if ($errors.Count) { throw 'Launcher audit parser failure.' }
$assignments = @($ast.FindAll({
    param($a)
    $a -is [System.Management.Automation.Language.AssignmentStatementAst] -and
    $a.Left -is [System.Management.Automation.Language.VariableExpressionAst] -and
    $a.Left.VariablePath.UserPath -ieq 'Matches'
},$true))
if ($assignments.Count) { throw 'Do not assign to the automatic Matches variable.' }
$json = & $path
$result = ConvertFrom-Json -InputObject ($json -join [Environment]::NewLine) -ErrorAction Stop
if (@($result.Shims).Count -ne 2) { throw 'Expected two shim records.' }
foreach ($shim in $result.Shims) {
    if ($shim.Resolved -isnot [bool]) { throw 'Resolved must be Boolean.' }
    if ($shim.Resolved -and ($shim.MatchesUpstream11190 -isnot [bool] -or
        $shim.PrefixHelperMatchesUpstream -isnot [bool])) {
        throw 'Shim fingerprint results must be Boolean.'
    }
}
$result | ConvertTo-Json -Depth 4
Write-Host 'PASS: Launcher audit automatic-variable safety and JSON Boolean contract.'
