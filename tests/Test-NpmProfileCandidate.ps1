# Pure AST/dispatch contracts in a disposable no-profile process.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'NpmProfileCandidate.ps1')
foreach ($case in @(
    @{ Statement='npm exec --offline --package=fixture'; Expected=$true }
    @{ Statement='npm @nativeArgs'; Expected=$true }
    @{ Statement='npm exec "local file"'; Expected=$true }
    @{ Statement='npm exec foo | Out-String'; Expected=$false }
    @{ Statement='npm exec foo > out.txt'; Expected=$false }
    @{ Statement='$result = npm exec foo'; Expected=$false }
    @{ Statement='npm exec $dynamicValue'; Expected=$false }
    @{ Statement='npm exec "$(Get-Date)"'; Expected=$false }
    @{ Statement='npm exec foo; npm --version'; Expected=$false }
    @{ Statement='& npm exec foo'; Expected=$false }
)) {
    if ((Test-MarchSignalNpmInvocation -Statement $case.Statement -ExpectingInput $false) -ne $case.Expected) {
        throw "Invocation shape contract failed: $($case.Statement)"
    }
}
if (Test-MarchSignalNpmInvocation -Statement 'npm exec foo' -ExpectingInput $true) { throw 'Pipeline input accepted.' }
# Synthetic equivalent of the original MarchJson branching structure.
$original = {
    $npmCmd = Resolve-MarchNativeCommand 'npm.cmd'
    $useJsonWrapper = $args.Count -ge 2 -and $args[0] -eq 'run' -and $args[1] -in $global:MarchJsonNpmScripts
    if ($useJsonWrapper) {
        Invoke-MarchJsonAwareNative -FilePath $npmCmd -ArgumentList $args -MergeStdErr
        return
    }
    & $npmCmd @args
}
function Resolve-MarchNativeCommand { 'Invoke-TestNativeNpm' }
function Invoke-TestNativeNpm { $global:LASTEXITCODE = 7; 'native' }
function Invoke-MarchJsonAwareNative { param($FilePath,$ArgumentList,[switch]$MergeStdErr) $global:LASTEXITCODE = 3; 'json' }
function Resolve-MarchSignalCooperativeLaunch { param($Launcher,$ShimPath,$ArgumentList) $script:plans++; [pscustomobject]@{NodeExe='fixture';CliPath='fixture';ArgumentList=$ArgumentList} }
function Invoke-MarchSignalNpm { param($NodeExe,$CliPath,$ArgumentList) $global:LASTEXITCODE=5; 'adapter' }
$global:MarchJsonNpmScripts = @('synthetic-json')
$script:plans=0
Set-Item -LiteralPath Function:npm -Value (New-MarchSignalNpmProfileCandidate -Original $original)
# Capture after a simple command without altering invocation shape: use a
# mock guard for dispatch tests; AST guard is tested separately above.
function Test-MarchSignalNpmInvocation { return $true }
$result = npm run synthetic-json
if ($result -cne 'json' -or $global:LASTEXITCODE -ne 3 -or $script:plans -ne 0) { throw 'MarchJson dispatch changed.' }
$result = npm --version
if ($result -cne 'native' -or $global:LASTEXITCODE -ne 7 -or $script:plans -ne 0) { throw 'Native dispatch changed.' }
$result = npm exec fixture
if ($result -cne 'adapter' -or $global:LASTEXITCODE -ne 5 -or $script:plans -ne 1) { throw 'Adapter dispatch failed.' }
Write-Host 'PASS: Invocation shape, cooperative insertion, MarchJson precedence and native passthrough (mocked).'
