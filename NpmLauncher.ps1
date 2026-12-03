# Cooperative launcher helper; no automatic launcher replacement.
# The caller retains its original launcher for all unsupported cases.
function global:Get-MarchSignalLauncherFingerprint {
    param([string]$Path)
    $value = [IO.File]::ReadAllText($Path).Replace([string][char]13+[char]10,[string][char]10).Replace([string][char]13,[string][char]10)
    $bytes = [Text.Encoding]::UTF8.GetBytes($value)
    $header = [Text.Encoding]::ASCII.GetBytes("blob $($bytes.Length)" + [char]0)
    [Convert]::ToHexString([Security.Cryptography.SHA1]::HashData([byte[]]($header+$bytes))).ToLowerInvariant()
}
function global:Test-MarchSignalLauncherArguments {
    param([AllowEmptyCollection()][object[]]$ArgumentList)
    if ($ArgumentList.Count -eq 0) { return $false }
    # Only conservative, already evaluated string arguments. No shell expansion,
    # embedded quotes, empty args, metacharacters or ambiguous trailing backslashes.
    foreach ($arg in $ArgumentList) {
        if ($arg -isnot [string] -or $arg -cnotmatch '^[A-Za-z0-9_./:@=+,\\ -]+$' -or
            $arg -cne $arg.Trim() -or ($arg.Contains(' ') -and $arg.EndsWith('\'))) { return $false }
    }
    return $true
}
function global:Resolve-MarchSignalCooperativeLaunch {
    param(
        [ValidateSet('npm','npx')][string]$Launcher,
        [string]$ShimPath,
        [AllowEmptyCollection()][object[]]$ArgumentList,
        [bool]$ExpectingInput=$false,
        [int]$PipelineLength=1,
        [bool]$HasRedirection=$false
    )
    $oldExit = $global:LASTEXITCODE
    try {
        if ($ExpectingInput -or $PipelineLength -ne 1 -or $HasRedirection -or
            -not (Test-MarchSignalLauncherArguments -ArgumentList $ArgumentList)) { return }
        if ($Launcher -eq 'npm' -and $ArgumentList[0] -cne 'exec') { return }
        if ($Launcher -eq 'npx' -and $ArgumentList[0] -in '--version','-v','--help','-h') { return }
        if ($PSNativeCommandArgumentPassing -ne 'Windows' -or
            -not (Get-Command Invoke-MarchSignalNpm -CommandType Function -ErrorAction Ignore) -or
            -not $global:MarchSignalConfig.Enabled -or -not $global:MarchSignalConfig.InteractionEnabled -or
            $global:MarchSignalScopedMonitorActive -or (Test-Path -LiteralPath Env:NODE_OPTIONS) -or
            $env:CI -or -not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or
            [Console]::IsInputRedirected -or [Console]::IsOutputRedirected) { return }
        $expectedHash = if ($Launcher -eq 'npm') { '68af4b0fca09f97b0386b322e4bb0a8f161da2e7' } else { '3fe7b5435763a090786df787b29cd21dc1cedc87' }
        $expectedName = if ($Launcher -eq 'npm') { 'npm.cmd' } else { 'npx.ps1' }
        if (-not [IO.Path]::IsPathFullyQualified($ShimPath) -or
            [IO.Path]::GetFileName($ShimPath) -ine $expectedName -or
            (Get-MarchSignalLauncherFingerprint $ShimPath) -cne $expectedHash) { return }
        $dir = Split-Path -Parent $ShimPath
        $node = Join-Path $dir 'node.exe'
        $root = Join-Path $dir 'node_modules\npm'
        $prefixHelper = Join-Path $root 'bin\npm-prefix.js'
        $entryName = if ($Launcher -eq 'npm') { 'npm-cli.js' } else { 'npx-cli.js' }
        $entry = Join-Path $root "bin\$entryName"
        if (-not (Test-Path -LiteralPath $node -PathType Leaf) -or
            -not (Test-Path -LiteralPath $entry -PathType Leaf) -or
            (Get-Item -LiteralPath $node).VersionInfo.ProductVersion -notmatch '^v?24\.21\.0(?:\.0)?$' -or
            (Get-MarchSignalLauncherFingerprint $prefixHelper) -cne 'b0b0ace6a92ab96a53f0f97288bc2883cfbbf8ef') { return }
        # Match the audited shim's prefix selection. Do not divert an override
        # or uncertain prefix; native launcher handles it unchanged.
        $prefix = @(& $node $prefixHelper 2>$null)
        if ($LASTEXITCODE -ne 0 -or $prefix.Count -ne 1 -or
            -not [IO.Path]::IsPathFullyQualified([string]$prefix[0])) { return }
        $selected = Join-Path ([string]$prefix[0]) "node_modules\npm\bin\$entryName"
        if (-not (Test-Path -LiteralPath $selected -PathType Leaf) -or
            [IO.Path]::GetFullPath($selected) -ine [IO.Path]::GetFullPath($entry)) { return }
        $meta = Get-Content -LiteralPath (Join-Path $root 'package.json') -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($meta.name -ne 'npm' -or $meta.version -ne '11.19.0') { return }
        if (-not (Test-MarchSignalNpmEligibility -NodeExe $node -CliPath $entry -ArgumentList ([string[]]$ArgumentList))) { return }
        # Return a plan, never execute the requested native operation here.
        [pscustomobject]@{ NodeExe=$node; CliPath=$entry; ArgumentList=[string[]]$ArgumentList }
    } catch {
        # Caller falls back to its original launcher before execution.
    } finally { $global:LASTEXITCODE = $oldExit }
}

function global:Test-MarchSignalNpmInvocation {
    param([string]$Statement,[bool]$ExpectingInput)
    if ($ExpectingInput -or [string]::IsNullOrWhiteSpace($Statement)) { return $false }
    $tokens = $null
    $parseErrors = $null
    $ast = [Management.Automation.Language.Parser]::ParseInput($Statement,[ref]$tokens,[ref]$parseErrors)
    if ($parseErrors.Count -or $ast.EndBlock.Statements.Count -ne 1) { return $false }
    $pipeline = $ast.EndBlock.Statements[0]
    if ($pipeline -isnot [Management.Automation.Language.PipelineAst] -or $pipeline.PipelineElements.Count -ne 1) { return $false }
    $command = $pipeline.PipelineElements[0]
    if ($command -isnot [Management.Automation.Language.CommandAst] -or $command.GetCommandName() -ine 'npm' -or
        $command.Redirections.Count -ne 0 -or $command.InvocationOperator -ne [Management.Automation.Language.TokenKind]::Unknown) { return $false }
    foreach ($element in $command.CommandElements) {
        if ($element -is [Management.Automation.Language.StringConstantExpressionAst]) { continue }
        if ($element -is [Management.Automation.Language.CommandParameterAst] -and
            ($null -eq $element.Argument -or $element.Argument -is [Management.Automation.Language.StringConstantExpressionAst])) { continue }
        if ($element -is [Management.Automation.Language.VariableExpressionAst] -and $element.Splatted) { continue }
        return $false
    }
    return $true
}
