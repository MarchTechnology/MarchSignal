# Mock contract: no Node execution, no real toast, no installed changes.
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'NpmIntegration.ps1')
$script:eligible = $true
$script:setupFails = $false
$script:launches = 0
$script:stops = 0
$script:starts = 0
$script:throws = $false
$script:observed = @()
function global:Test-MarchSignalNpmEligibility { return $script:eligible }
function global:Start-MarchSignalNpmBridge {
    $script:starts++
    if ($script:setupFails) { throw 'Synthetic setup failure.' }
    return @{Flags=@('--env-file=fixture','--require=fixture')}
}
function global:Stop-MarchSignalNpmBridge { $script:stops++ }
function global:Write-MarchSignalNpmLifecycle {}
function global:Invoke-NpmNativeFixture {
    $script:launches++
    $script:observed = @($args)
    $global:LASTEXITCODE = 7
    if ($script:throws) { throw 'Synthetic native failure.' }
    'native-output'
}
function Assert-Result([string[]]$Expected,[int]$Starts,[int]$Stops,[int]$Launches) {
    if (($script:observed -join '|') -cne ($Expected -join '|') -or $script:starts -ne $Starts -or
        $script:stops -ne $Stops -or $script:launches -ne $Launches -or $global:LASTEXITCODE -ne 7) {
        throw 'Adapter dispatch contract failed.'
    }
}
$arguments = @('exec','--package=local file','--','sample')
$output = Invoke-MarchSignalNpm -NodeExe Invoke-NpmNativeFixture -CliPath npm-cli.js -ArgumentList $arguments
if ($output -cne 'native-output') { throw 'Native output changed.' }
Assert-Result (@('--env-file=fixture','--require=fixture','npm-cli.js')+$arguments) 1 1 1
$script:eligible = $false
$null = Invoke-MarchSignalNpm -NodeExe Invoke-NpmNativeFixture -CliPath npm-cli.js -ArgumentList $arguments
Assert-Result (@('npm-cli.js')+$arguments) 1 1 2
$script:eligible = $true
$script:setupFails = $true
$null = Invoke-MarchSignalNpm -NodeExe Invoke-NpmNativeFixture -CliPath npm-cli.js -ArgumentList $arguments
Assert-Result (@('npm-cli.js')+$arguments) 2 1 3
$script:setupFails = $false
$script:throws = $true
$caught = $false
try { Invoke-MarchSignalNpm -NodeExe Invoke-NpmNativeFixture -CliPath npm-cli.js -ArgumentList $arguments }
catch {
    if ($_.Exception.Message -cne 'Synthetic native failure.') { throw }
    $caught = $true
}
if (-not $caught) { throw 'Native error swallowed.' }
Assert-Result (@('--env-file=fixture','--require=fixture','npm-cli.js')+$arguments) 3 2 4
Write-Host 'PASS: Cooperative npm dispatch, output/exit preservation, setup fallback, native error cleanup and no retry (mocked).'
