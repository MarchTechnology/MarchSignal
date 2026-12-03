# Shared npx routing contracts for the opt-in candidate and disposable diagnostics.
# The installed lifecycle always requires runtime identity; no alias or vendor edits.

# Conservative literal invocation guard.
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

# Vendor-derived candidate generator.
function New-MarchSignalNpxRuntimeCandidate {
    param([Parameter(Mandatory)][string]$ShimPath,[Parameter(Mandatory)][string]$Destination)
    if ((Get-MarchSignalLauncherFingerprint $ShimPath) -cne '3fe7b5435763a090786df787b29cd21dc1cedc87') { throw 'Unrecognized npx shim.' }
    $vendorRoot = Split-Path -Parent $ShimPath
    $node = Join-Path $vendorRoot 'node.exe'
    $root = Join-Path $vendorRoot 'node_modules\npm'
    $helper = Join-Path $root 'bin\npm-prefix.js'
    if (-not (Test-Path -LiteralPath $node -PathType Leaf) -or
        (Get-Item -LiteralPath $node).VersionInfo.ProductVersion -ne '24.21.0' -or
        (Get-MarchSignalLauncherFingerprint $helper) -cne 'b0b0ace6a92ab96a53f0f97288bc2883cfbbf8ef') { throw 'Unsupported Node or prefix helper.' }
    $source = [IO.File]::ReadAllText($ShimPath).Replace([string][char]13+[char]10,[string][char]10)
    $strict = "Set-StrictMode -Version 'Latest'"
    $boundary = 'if ($MyInvocation.ExpectingInput) { # takes pipeline input'
    foreach ($anchor in @($strict,$boundary)) {
        if ($source.IndexOf($anchor,[StringComparison]::Ordinal) -lt 0 -or
            $source.IndexOf($anchor,[StringComparison]::Ordinal) -ne $source.LastIndexOf($anchor,[StringComparison]::Ordinal)) { throw 'Vendor source anchor mismatch.' }
    }
    # Resolve the exact same vendor paths despite the temporary script location.
    $source = $source.Replace('$PSScriptRoot','$marchSignalVendorRoot')
    $source = $source.Replace($strict,($strict + [Environment]::NewLine + '$marchSignalVendorRoot = ' + "'" + $vendorRoot.Replace("'","''") + "'"))
    $insert = @'
$marchSignalEligible = $false
$marchSignalOldExit = $global:LASTEXITCODE
try {
    if ((Get-Command Test-MarchSignalNpxLiteralInvocation -CommandType Function -ErrorAction Ignore) -and
        (Get-Command Invoke-MarchSignalNpm -CommandType Function -ErrorAction Ignore) -and
        $PSNativeCommandArgumentPassing -eq 'Windows' -and
        -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected -and
        $args.Count -gt 0 -and $args[0] -notin '--version','-v','--help','-h' -and
        (Test-MarchSignalNpxLiteralInvocation -Statement $MyInvocation.Statement -ArgumentList @($args) -ExpectingInput $MyInvocation.ExpectingInput)) {
        # Adapter normally runs without vendor strict mode. Keep the original
        # strict mode for all fallback branches; isolate this preflight.
        $marchSignalEligible = & {
            Set-StrictMode -Off
            $expectedEntry = Join-Path $marchSignalVendorRoot 'node_modules\npm\bin\npx-cli.js'
            if ([IO.Path]::GetFullPath($NPX_CLI_JS) -ine [IO.Path]::GetFullPath($expectedEntry)) { return $false }
            $meta = Get-Content -LiteralPath (Join-Path $marchSignalVendorRoot 'node_modules\npm\package.json') -Raw -ErrorAction Stop | ConvertFrom-Json
            if ($meta.name -ne 'npm' -or $meta.version -ne '11.19.0') { return $false }
            Test-MarchSignalNpmEligibility -NodeExe ([IO.Path]::GetFullPath($NODE_EXE)) -CliPath ([IO.Path]::GetFullPath($NPX_CLI_JS)) -ArgumentList ([string[]]$argsForAdapter)
        }
    }
} catch {} finally { $global:LASTEXITCODE = $marchSignalOldExit }
if ($marchSignalEligible) {
    & {
        Set-StrictMode -Off
        Invoke-MarchSignalNpm -NodeExe ([IO.Path]::GetFullPath($NODE_EXE)) -CliPath ([IO.Path]::GetFullPath($NPX_CLI_JS)) -ArgumentList ([string[]]$argsForAdapter)
    }
    exit $LASTEXITCODE
}

'@
    # $args belongs to each scriptblock. Capture the script's args once, not
    # the empty automatic args of the child scope.
    $insert = '$argsForAdapter = @($args)' + [Environment]::NewLine + $insert
    $candidate = $source.Replace($boundary,$insert+$boundary)
    $tokens = $null
    $parseErrors = $null
    $null = [Management.Automation.Language.Parser]::ParseInput($candidate,[ref]$tokens,[ref]$parseErrors)
    if ($parseErrors.Count) { throw "Temporary npx candidate syntax error: $($parseErrors[0].Message)" }
    [IO.File]::WriteAllText($Destination,$candidate,[Text.UTF8Encoding]::new($false))
}

# Owned session lookup routing.
# Prepare one candidate outside the lookup callback. Unknown roots bypass.
function Start-MarchSignalNpxLookupCandidate {
    param(
        [Parameter(Mandatory)][System.Management.Automation.ExternalScriptInfo]$Original,
        [Parameter(Mandatory)][System.Management.Automation.ExternalScriptInfo]$Candidate,
        [switch]$RequireRuntimeIdentity
    )
    $lookup = $ExecutionContext.SessionState.InvokeCommand
    if ($null -ne $lookup.PreCommandLookupAction -or $null -ne $lookup.PostCommandLookupAction -or
        $null -ne $lookup.CommandNotFoundAction) { throw 'Existing lookup handler; no registration performed.' }
    if ([IO.Path]::GetFileName($Original.Path) -ine 'npx.ps1' -or $Original.Path -ieq $Candidate.Path) {
        throw 'Invalid lookup candidate paths.'
    }
    # The same FNM multishell path and shim bytes can refer to another Node.
    # Snapshot small runtime files plus the resolved root and executable metadata.
    # No external process, PowerShell command lookup or large executable hash in callback.
    $runtime = $null
    if ($RequireRuntimeIdentity) {
        $root = [IO.Path]::GetDirectoryName($Original.Path)
        $target = [IO.DirectoryInfo]::new($root).ResolveLinkTarget($true)
        $node = [IO.FileInfo]::new([IO.Path]::Combine($root,'node.exe'))
        if (-not $node.Exists) { throw 'Node executable missing.' }
        $version = [Diagnostics.FileVersionInfo]::GetVersionInfo($node.FullName).ProductVersion
        if ($version -ne '24.21.0') { throw 'Unsupported Node version for runtime identity registration.' }
        $files = @{}
        foreach ($relative in @('node_modules\npm\bin\npm-prefix.js','node_modules\npm\bin\npx-cli.js','node_modules\npm\package.json')) {
            $path = [IO.Path]::Combine($root,$relative)
            $files[$path] = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($path)))
        }
        $runtime = @{
            Root = $root
            Target = if ($null -eq $target) { $root } else { $target.FullName }
            NodePath = $node.FullName
            NodeVersion = $version
            NodeLength = $node.Length
            NodeWriteUtc = $node.LastWriteTimeUtc.Ticks
            Files = $files
        }
    }
    $state = @{
        OriginalPath = $Original.Path
        Candidate = $Candidate
        OriginalHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($Original.Path)))
        CandidateHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($Candidate.Path)))
        Runtime = $runtime
        RejectedRuntimeIdentity = 0
        Redirects = 0
        RejectedChangedFiles = 0
    }
    $body = {
        param($sender,$eventArgs)
        if ($eventArgs.CommandName -ine 'npx' -or
            $eventArgs.Command -isnot [System.Management.Automation.ExternalScriptInfo] -or
            $eventArgs.Command.Path -ine $state.OriginalPath) { return }
        try {
            # Recheck bytes only for the exact matched npx path. Do not call
            # PowerShell commands, resolve another command, or execute a script
            # from the discovery callback. A missing/changed file bypasses.
            $originalNow = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($state.OriginalPath)))
            $candidateNow = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($state.Candidate.Path)))
            if ($originalNow -cne $state.OriginalHash -or $candidateNow -cne $state.CandidateHash) {
                $state.RejectedChangedFiles++
                return
            }
            if ($null -ne $state.Runtime) {
                try {
                    $identity = $state.Runtime
                    $target = [IO.DirectoryInfo]::new($identity.Root).ResolveLinkTarget($true)
                    $targetPath = if ($null -eq $target) { $identity.Root } else { $target.FullName }
                    $node = [IO.FileInfo]::new($identity.NodePath)
                    if ($targetPath -ine $identity.Target -or -not $node.Exists -or
                        $node.Length -ne $identity.NodeLength -or $node.LastWriteTimeUtc.Ticks -ne $identity.NodeWriteUtc -or
                        [Diagnostics.FileVersionInfo]::GetVersionInfo($identity.NodePath).ProductVersion -cne $identity.NodeVersion) {
                        $state.RejectedRuntimeIdentity++
                        return
                    }
                    foreach ($entry in $identity.Files.GetEnumerator()) {
                        $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($entry.Key)))
                        if ($hash -cne $entry.Value) {
                            $state.RejectedRuntimeIdentity++
                            return
                        }
                    }
                } catch {
                    $state.RejectedRuntimeIdentity++
                    return
                }
            }
            $eventArgs.Command = $state.Candidate
            $state.Redirects++
        } catch { $state.RejectedChangedFiles++ }
    }.GetNewClosure()
    $handler = [System.EventHandler[System.Management.Automation.CommandLookupEventArgs]]$body
    $lookup.PostCommandLookupAction = $handler
    [pscustomobject]@{Lookup=$lookup;Handler=$handler;State=$state}
}
function Stop-MarchSignalNpxLookupCandidate {
    param([Parameter(Mandatory)]$Registration)
    # Never remove a handler installed by someone else after our registration.
    if ([object]::ReferenceEquals($Registration.Lookup.PostCommandLookupAction,$Registration.Handler)) {
        $Registration.Lookup.PostCommandLookupAction = $null
        return $true
    }
    return $false
}
