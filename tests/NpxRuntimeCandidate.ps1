# Test-only temporary vendor-derived shim. Never change the original shim.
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
