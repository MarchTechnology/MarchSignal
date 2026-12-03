# Test-only, temporary cooperative npm profile branch. No persistent edits.
function Get-NpmProfileBodyHash {
    param([scriptblock]$Body)
    $text = $Body.ToString().Replace([string][char]13+[char]10,[string][char]10).Trim()
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($text)))
}
function Test-MarchSignalNpmInvocation {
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
function New-MarchSignalNpmProfileCandidate {
    param([scriptblock]$Original)
    $text = $Original.ToString()
    $anchor = '& $npmCmd @args'
    $index = $text.LastIndexOf($anchor,[StringComparison]::Ordinal)
    if ($index -lt 0 -or $text.IndexOf($anchor,[StringComparison]::Ordinal) -ne $index) { throw 'Expected one native npm invocation anchor.' }
    $insertion = @'
if ($args.Count -gt 0 -and $args[0] -ceq 'exec' -and
        (Get-Command Resolve-MarchSignalCooperativeLaunch -CommandType Function -ErrorAction Ignore) -and
        (Get-Command Test-MarchSignalNpmInvocation -CommandType Function -ErrorAction Ignore)) {
        $marchSignalPlan = $null
        try {
            if (Test-MarchSignalNpmInvocation -Statement $MyInvocation.Statement -ExpectingInput $MyInvocation.ExpectingInput) {
                $marchSignalPlan = Resolve-MarchSignalCooperativeLaunch -Launcher npm -ShimPath $npmCmd -ArgumentList @($args)
            }
        } catch {}
        if ($null -ne $marchSignalPlan) {
            Invoke-MarchSignalNpm -NodeExe $marchSignalPlan.NodeExe -CliPath $marchSignalPlan.CliPath -ArgumentList $marchSignalPlan.ArgumentList
            return
        }
    }
    # Original native invocation:

'@
    $candidate = [scriptblock]::Create($text.Insert($index,$insertion))
    return $candidate
}

# Use a lexical function declaration in an invoked child scriptblock. Do not
# Set-Item/Remove-Item on the Function provider or dot-source this scriptblock.
function New-MarchSignalNpmScopedInvocation {
    param([scriptblock]$Candidate)
    $source = 'param([AllowEmptyCollection()][string[]]$NativeArgs)' + [Environment]::NewLine +
        'function local:npm {' + [Environment]::NewLine + $Candidate.ToString() +
        [Environment]::NewLine + '}' + [Environment]::NewLine + 'npm @NativeArgs'
    return [scriptblock]::Create($source)
}
