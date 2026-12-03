# Read-only audit of the active shims. Executes only the exact upstream prefix
# helper if its shim and helper fingerprints match; never executes npm exec/npx,
# prints npm configuration, edits profiles, modifies environment or installs packages.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost') { throw 'Run in normal Windows ConsoleHost.' }
if ((MarchSignal status).Version -ne '1.3.0-rc.1') { throw 'Expected installed rc.1.' }
function Get-NormalizedGitBlobHash([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
    $value = [IO.File]::ReadAllText($Path).Replace([string][char]13+[char]10,[string][char]10).Replace([string][char]13,[string][char]10)
    $bytes = [Text.Encoding]::UTF8.GetBytes($value)
    $header = [Text.Encoding]::ASCII.GetBytes("blob $($bytes.Length)" + [char]0)
    $data = [byte[]]($header + $bytes)
    [Convert]::ToHexString([Security.Cryptography.SHA1]::HashData($data)).ToLowerInvariant()
}
function Get-ShimCompatibility([string]$Name,[string]$ExpectedHash,[string]$EntryName) {
    $command = if ($Name -eq 'npm.cmd') {
        Get-Command $Name -CommandType Application -All -ErrorAction SilentlyContinue |
            Where-Object { $_.Source -and (Test-Path -LiteralPath $_.Source -PathType Leaf) } | Select-Object -First 1
    } else {
        Get-Command npx -ErrorAction SilentlyContinue | Select-Object -First 1
    }
    if (-not $command -or $command.CommandType -notin 'Application','ExternalScript') {
        return [pscustomobject]@{ Shim=$Name; Resolved=$false }
    }
    $shim = $command.Source
    $dir = Split-Path -Parent $shim
    $node = Join-Path $dir 'node.exe'
    $npmRoot = Join-Path $dir 'node_modules\npm'
    $prefixHelper = Join-Path $npmRoot 'bin\npm-prefix.js'
    $bundled = Join-Path $npmRoot "bin\$EntryName"
    $shimHash = Get-NormalizedGitBlobHash $shim
    $prefixHash = Get-NormalizedGitBlobHash $prefixHelper
    $shimMatchesUpstream = [bool]($shimHash -ceq $ExpectedHash)
    $prefixMatches = [bool]($prefixHash -ceq 'b0b0ace6a92ab96a53f0f97288bc2883cfbbf8ef')
    $nodeVersion = if (Test-Path -LiteralPath $node -PathType Leaf) { (Get-Item -LiteralPath $node).VersionInfo.ProductVersion } else { $null }
    $prefixStatus = 'NotRun'
    $selectedKind = $null
    $selectedVersion = $null
    if ($shimMatchesUpstream -and $prefixMatches -and $nodeVersion -match '^v?24\.21\.0(?:\.0)?$' -and
        -not (Test-Path -LiteralPath 'Env:NODE_OPTIONS') -and (Test-Path -LiteralPath $bundled -PathType Leaf)) {
        $oldExit = $global:LASTEXITCODE
        try {
            $lines = @(& $node $prefixHelper 2>$null)
            $exitCode = $LASTEXITCODE
            if ($exitCode -ne 0) { $prefixStatus = 'NativeError' }
            elseif ($lines.Count -ne 1 -or [string]::IsNullOrWhiteSpace([string]$lines[0]) -or
                    -not [IO.Path]::IsPathFullyQualified([string]$lines[0])) { $prefixStatus = 'UnexpectedOutput' }
            else {
                $prefixRoot = Join-Path ([string]$lines[0]) 'node_modules\npm'
                $candidate = Join-Path $prefixRoot "bin\$EntryName"
                $selected = $bundled
                $selectedKind = 'Bundled'
                if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                    $selected = $candidate
                    $selectedKind = if ([IO.Path]::GetFullPath($candidate) -ieq [IO.Path]::GetFullPath($bundled)) { 'PrefixSamePath' } else { 'PrefixOverride' }
                }
                $selectedRoot = Split-Path -Parent (Split-Path -Parent $selected)
                $meta = Get-Content -LiteralPath (Join-Path $selectedRoot 'package.json') -Raw | ConvertFrom-Json
                $selectedVersion = [string]$meta.version
                $prefixStatus = 'Resolved'
            }
        } catch { $prefixStatus = 'ResolutionError' }
        finally { $global:LASTEXITCODE = $oldExit }
    }
    [pscustomobject]@{
        Shim=$Name; Resolved=$true; Type=[string]$command.CommandType
        NormalizedGitBlobHash=$shimHash; MatchesUpstream11190=$shimMatchesUpstream
        PrefixHelperHash=$prefixHash; PrefixHelperMatchesUpstream=$prefixMatches
        NodeProductVersion=$nodeVersion; PrefixResolution=$prefixStatus
        SelectedEntryKind=$selectedKind; SelectedNpmVersion=$selectedVersion
    }
}
$npm = Get-Command npm -ErrorAction Stop
$bodyHash = $null
if ($npm.CommandType -eq 'Function') {
    $body = $npm.ScriptBlock.ToString().Replace([string][char]13+[char]10,[string][char]10).Trim()
    $bodyHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($body)))
}
[pscustomobject]@{
    NpmCommandType=[string]$npm.CommandType
    NpmFunctionBodySHA256=$bodyHash
    NodeCommandType=[string](Get-Command node).CommandType
    NpxCommandType=[string](Get-Command npx).CommandType
    NativeArgumentPassing=[string]$PSNativeCommandArgumentPassing
    Shims=@(
        Get-ShimCompatibility 'npm.cmd' '68af4b0fca09f97b0386b322e4bb0a8f161da2e7' 'npm-cli.js'
        Get-ShimCompatibility 'npx.ps1' '3fe7b5435763a090786df787b29cd21dc1cedc87' 'npx-cli.js'
    )
} | ConvertTo-Json -Depth 4
