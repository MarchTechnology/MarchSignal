# Pure profile transformation; no file writes or profile execution.
function Get-MarchSignalNpmBodyHash {
    param([string]$Body)
    $normalized = $Body.Replace([string][char]13+[char]10,[string][char]10).Trim()
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($normalized)))
}
function Get-MarchSignalNpmProfilePatch {
    param([string]$ProfileText,[ValidatePattern('^[0-9A-Fa-f]{64}$')][string]$ExpectedBodyHash)
    $tokens = $null
    $parseErrors = $null
    $ast = [Management.Automation.Language.Parser]::ParseInput($ProfileText,[ref]$tokens,[ref]$parseErrors)
    if ($parseErrors.Count) { throw 'Profile syntax error; no changes made.' }
    $functions = @($ast.FindAll({
        param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in 'npm','global:npm'
    },$true))
    if ($functions.Count -ne 1 -or $functions[0].Name -ine 'global:npm' -or
        $functions[0].Parent -ne $ast.EndBlock) { throw 'Expected one top-level global:npm function in this profile.' }
    $extent = $functions[0].Body.Extent
    $body = $extent.Text.Substring(1,$extent.Text.Length-2)
    $block = @'
# >>> MarchSignal cooperative npm >>>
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
    # <<< MarchSignal cooperative npm <<<
'@
    $newline = if ($body.Contains([string][char]13+[char]10)) { [string][char]13+[char]10 } else { [string][char]10 }
    $block = '    ' + $block.Replace([string][char]13+[char]10,[string][char]10).Replace([string][char]10,$newline) + $newline
    $original = $body
    $already = $body.Contains('# >>> MarchSignal cooperative npm >>>') -or $body.Contains('# <<< MarchSignal cooperative npm <<<')
    if ($already) {
        if (-not $body.Contains($block) -or $body.IndexOf($block,[StringComparison]::Ordinal) -ne $body.LastIndexOf($block,[StringComparison]::Ordinal)) { throw 'Damaged cooperative markers.' }
        $original = $body.Replace($block,'')
    }
    if ((Get-MarchSignalNpmBodyHash $original) -ine $ExpectedBodyHash) { throw 'Original npm body hash mismatch.' }
    $anchor = '    & $npmCmd @args'
    $index = $original.LastIndexOf($anchor,[StringComparison]::Ordinal)
    if ($index -lt 0 -or $original.IndexOf($anchor,[StringComparison]::Ordinal) -ne $index -or
        $original.Substring($index+$anchor.Length).Trim().Length -ne 0 -or
        ($index -gt 0 -and $original[$index-1] -ne [char]10)) { throw 'Final native invocation anchor mismatch.' }
    $candidate = $original.Insert($index,$block)
    if ($already -and $candidate -cne $body) { throw 'Cooperative block placement mismatch.' }
    $updated = $ProfileText.Substring(0,$extent.StartOffset+1) + $candidate + $ProfileText.Substring($extent.EndOffset-1)
    $null = [Management.Automation.Language.Parser]::ParseInput($updated,[ref]$tokens,[ref]$parseErrors)
    if ($parseErrors.Count) { throw 'Candidate profile syntax error.' }
    [pscustomobject]@{Text=$updated;Changed=($updated -cne $ProfileText);OriginalHash=(Get-MarchSignalNpmBodyHash $original);CandidateHash=(Get-MarchSignalNpmBodyHash $candidate)}
}
