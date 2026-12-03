# Read-only launcher structure audit. Never invoke or print custom function bodies.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost') { throw 'Run in normal Windows ConsoleHost.' }
if ((MarchSignal status).Version -ne '1.2.0') { throw 'Expected stable MarchSignal 1.2.0.' }
$allowed = @('fnm','fnm.exe','node','node.exe','npm','npm.cmd','npm.ps1','npx','npx.cmd','npx.ps1','pnpm','pnpm.cmd','pnpm.ps1','marchjson','march-env','Get-Command','Join-Path','Split-Path','Test-Path','Invoke-Expression','Start-Process','Write-Host','Write-Output','Write-Error','Set-Location','Push-Location','Pop-Location','Get-Location','Get-Content','Get-Item','Set-Item','Get-Variable','Set-Variable','Remove-Variable','Out-Null','ForEach-Object','Where-Object','Select-Object','ConvertFrom-Json','ConvertTo-Json')
$results = foreach ($name in 'node','npm','npx','pnpm') {
    $all = @(Get-Command $name -All -ErrorAction SilentlyContinue)
    $rank = 0
    foreach ($command in $all) {
        $rank++
        $ast = $null
        $parseErrorCount = 0
        if ($command.CommandType -eq 'Function') {
            $ast = $command.ScriptBlock.Ast
        } elseif ($command.CommandType -eq 'ExternalScript') {
            $tokens = $null
            $errors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($command.Source,[ref]$tokens,[ref]$errors)
            $parseErrorCount = @($errors).Count
        }
        $calls = @()
        $variables = @()
        $markers = $null
        if ($ast) {
            $calls = @($ast.FindAll({param($a) $a -is [System.Management.Automation.Language.CommandAst]},$true))
            $variables = @($ast.FindAll({param($a) $a -is [System.Management.Automation.Language.VariableExpressionAst]},$true))
            # Report fixed booleans only. No literal arguments, variable values, function source,
            # arbitrary command names, environment values or complete AST text in output.
            $source = $ast.Extent.Text
            $markers = [ordered]@{
                NpmCli = ($source -match 'npm-cli\.js')
                NpxCli = ($source -match 'npx-cli\.js')
                NodeExe = ($source -match 'node\.exe')
                Fnm = ($source -match '\bfnm(?:\.exe)?\b')
                MarchJson = ($source -match '\bmarchjson\b')
                NodeOptions = ($source -match '\bNODE_OPTIONS\b')
                Args = [bool]($variables | Where-Object { $_.VariablePath.UserPath -eq 'args' } | Select-Object -First 1)
                Input = [bool]($variables | Where-Object { $_.VariablePath.UserPath -eq 'input' } | Select-Object -First 1)
                BoundParameters = [bool]($variables | Where-Object { $_.VariablePath.UserPath -eq 'PSBoundParameters' } | Select-Object -First 1)
                LastExitCode = [bool]($variables | Where-Object { $_.VariablePath.UserPath -match '(^|:)LASTEXITCODE$' } | Select-Object -First 1)
                NamedBlockCount = @($ast.BeginBlock,$ast.ProcessBlock,$ast.EndBlock | Where-Object { $null -ne $_ }).Count
            }
        }
        $known = @($calls | ForEach-Object { $_.GetCommandName() } | Where-Object { $_ -in $allowed } | Sort-Object -Unique)
        [pscustomobject]@{
            Name = $name
            ResolutionOrder = $rank
            Type = [string]$command.CommandType
            Source = if ($command.CommandType -in 'Application','ExternalScript') { $command.Source } else { $null }
            ParseErrors = $parseErrorCount
            KnownCommandNames = $known
            DynamicInvocationCount = @($calls | Where-Object { -not $_.GetCommandName() }).Count
            OtherStaticCommandCount = @($calls | Where-Object { $_.GetCommandName() -and $_.GetCommandName() -notin $allowed }).Count
            Markers = $markers
        }
    }
}
[pscustomobject]@{
    MarchSignalVersion = (MarchSignal status).Version
    PowerShellVersion = [string]$PSVersionTable.PSVersion
    Launchers = @($results)
    NodeOptionsPresent = [bool]$env:NODE_OPTIONS
} | ConvertTo-Json -Depth 6
