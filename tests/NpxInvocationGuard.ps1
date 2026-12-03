# Test-only guard for the literal subset of the npm 11.19.0 npx.ps1 reparse path.
# No evaluation of original command text, no invocation interception.
function Test-MarchSignalNpxLiteralInvocation {
    param([string]$Statement,[AllowEmptyCollection()][object[]]$ArgumentList,[bool]$ExpectingInput=$false)
    if ($ExpectingInput -or [string]::IsNullOrWhiteSpace($Statement) -or $ArgumentList.Count -eq 0) { return $false }
    $tokens = $null
    $parseErrors = $null
    $ast = [Management.Automation.Language.Parser]::ParseInput($Statement,[ref]$tokens,[ref]$parseErrors)
    if ($parseErrors.Count -or $ast.EndBlock.Statements.Count -ne 1) { return $false }
    $pipeline = $ast.EndBlock.Statements[0]
    if ($pipeline -isnot [Management.Automation.Language.PipelineAst] -or $pipeline.PipelineElements.Count -ne 1) { return $false }
    $command = $pipeline.PipelineElements[0]
    if ($command -isnot [Management.Automation.Language.CommandAst] -or $command.GetCommandName() -ine 'npx' -or
        $command.CommandElements[0].Extent.Text -ine 'npx' -or $command.Redirections.Count -ne 0 -or
        $command.InvocationOperator -ne [Management.Automation.Language.TokenKind]::Unknown -or
        $command.CommandElements.Count -ne ($ArgumentList.Count+1)) { return $false }
    for ($i=0; $i -lt $ArgumentList.Count; $i++) {
        $element = $command.CommandElements[$i+1]
        $argument = $ArgumentList[$i]
        if ($argument -isnot [string] -or $argument -cnotmatch '^[A-Za-z0-9_./:@=+,\\ -]+$' -or
            $argument -cne $argument.Trim() -or ($argument.Contains(' ') -and $argument.EndsWith('\'))) { return $false }
        if ($element -is [Management.Automation.Language.StringConstantExpressionAst]) {
            $raw = $element.Extent.Text
            if ($raw -cne $argument -and $raw -cne "'$argument'") { return $false }
            if ($element.Value -cne $argument) { return $false }
        } elseif ($element -is [Management.Automation.Language.CommandParameterAst]) {
            if ($null -ne $element.Argument -or $element.Extent.Text -cne $argument) { return $false }
        } else { return $false }
    }
    return $true
}
