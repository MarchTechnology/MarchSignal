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
Set-Item -LiteralPath Function:global:npm -Value (New-MarchSignalNpmProfileCandidate -Original $original)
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

# Actual scope regression, using the same runner as the live fixture.
# All definitions are confined to the disposable test process.
function global:npm { 'original-function'; $global:LASTEXITCODE=9 }
$originalHash = Get-NpmProfileBodyHash -Body (Get-Command npm -CommandType Function).ScriptBlock
$scoped = New-MarchSignalNpmScopedInvocation -Candidate (New-MarchSignalNpmProfileCandidate -Original $original)
# Keep invocation guard mocked as above; verify that the candidate is used
# and that the visible npm after runner exit is still the original.
$result = & $scoped -NativeArgs @('exec','fixture')
if ($result -cne 'adapter' -or $global:LASTEXITCODE -ne 5) { throw 'Scoped adapter dispatch failed.' }
if ((Get-NpmProfileBodyHash -Body (Get-Command npm -CommandType Function).ScriptBlock) -cne $originalHash) { throw 'Scoped invocation changed original function.' }
$result = & $scoped -NativeArgs @('--version')
if ($result -cne 'native' -or $global:LASTEXITCODE -ne 7) { throw 'Scoped native dispatch failed.' }
$result = & $scoped -NativeArgs @('run','synthetic-json')
if ($result -cne 'json' -or $global:LASTEXITCODE -ne 3) { throw 'Scoped MarchJson dispatch failed.' }
$throwing = New-MarchSignalNpmScopedInvocation -Candidate { throw 'Synthetic candidate failure.' }
$caught = $false
try { & $throwing -NativeArgs @('exec','fixture') }
catch {
    if ($_.Exception.Message -cne 'Synthetic candidate failure.') { throw }
    $caught = $true
}
if (-not $caught -or (Get-NpmProfileBodyHash -Body (Get-Command npm -CommandType Function).ScriptBlock) -cne $originalHash) { throw 'Scoped exception cleanup failed.' }
$result = npm --version
if ($result -cne 'original-function' -or $global:LASTEXITCODE -ne 9) { throw 'Original function not callable after scope exit.' }
Write-Host 'PASS: Child-scope candidate, original function identity and exception cleanup (mocked).'
