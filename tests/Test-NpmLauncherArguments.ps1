$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'NpmLauncher.ps1')
foreach ($case in @(
    @{Args=@('exec','--offline','--package=C:\Probe\fixture.tgz','--call=node child-check.cjs'); Expected=$true}
    @{Args=@('--package=@scope/test','--','foo-bar'); Expected=$true}
    @{Args=@('exec','C:\directory with spaces\file.js'); Expected=$true}
    @{Args=@(); Expected=$false}
    @{Args=@('exec',''); Expected=$false}
    @{Args=@('exec',123); Expected=$false}
    @{Args=@('exec','a&b'); Expected=$false}
    @{Args=@('exec','%PATH%'); Expected=$false}
    @{Args=@('exec','foo"bar'); Expected=$false}
    @{Args=@('exec',' foo'); Expected=$false}
    @{Args=@('exec','a b\'); Expected=$false}
    @{Args=@('exec','a|b'); Expected=$false}
)) {
    if ((Test-MarchSignalLauncherArguments -ArgumentList $case.Args) -ne $case.Expected) { throw 'Conservative launcher argument contract failed.' }
}
# Early rejection requires no actual shim or native process.
foreach ($case in @(
    @{Launcher='npm';ShimPath='invalid';ArgumentList=@('run','test')}
    @{Launcher='npm';ShimPath='invalid';ArgumentList=@('exec','test');ExpectingInput=$true}
    @{Launcher='npm';ShimPath='invalid';ArgumentList=@('exec','test');PipelineLength=2}
    @{Launcher='npm';ShimPath='invalid';ArgumentList=@('exec','test');HasRedirection=$true}
    @{Launcher='npx';ShimPath='invalid';ArgumentList=@('--version')}
)) {
    if ($null -ne (Resolve-MarchSignalCooperativeLaunch @case)) { throw 'Unsupported launcher invocation accepted.' }
}
Write-Host 'PASS: Conservative launcher argument and early passthrough contracts.'
