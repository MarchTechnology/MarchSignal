# Test-only offline fixture invoked from the existing bridge. Do not dot-source.
param(
    [Parameter(Mandatory)][ValidateSet('npm','npx','ChildNpm','ChildNpx')][string]$Launcher,
    [Parameter(Mandatory)][ValidateSet('Decline','Accept','No','Yes')][string]$Case,
    [Parameter(Mandatory)][string]$NodeExe,
    [Parameter(Mandatory)][string]$NpmRoot,
    [Parameter(Mandatory)][string]$TracePath
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
. (Join-Path $PSScriptRoot 'ProbeEnvironment.ps1')
if ((Test-Path -LiteralPath 'Env:NODE_OPTIONS') -or $env:CI -or @(Get-ChildItem Env: | Where-Object Name -Match '^(npm_config_|MARCHSIGNAL_PROBE_)').Count) {
    throw 'Existing Node/npm diagnostic/config environment present; refuse to modify it.'
}
$childOnly = $Launcher -in 'ChildNpm','ChildNpx'
$launcherType = 'DirectNode'
if (-not $childOnly) {
    $command = Get-Command $Launcher -ErrorAction Stop | Select-Object -First 1
    if ($command.CommandType -notin 'Function','ExternalScript','Application') { throw 'Unexpected launcher type.' }
    $launcherType = [string]$command.CommandType
}
$cli = Join-Path $NpmRoot 'bin\npm-cli.js'
$meta = Get-Content -LiteralPath (Join-Path $NpmRoot 'package.json') -Raw | ConvertFrom-Json
if ($meta.name -ne 'npm' -or $meta.version -ne '11.19.0') { throw 'Expected npm 11.19.0.' }
$work = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-launcher-' + [guid]::NewGuid().ToString('N'))
$fixture = Join-Path $work 'fixture'
$project = Join-Path $work 'project'
$userConfig = Join-Path $work 'user.npmrc'
$globalConfig = Join-Path $work 'global.npmrc'
$tar = Join-Path $work 'marchsignal-local-probe-1.0.0.tgz'
$preload = (Join-Path $PSScriptRoot 'NpmLauncherPreload.cjs').Replace('\','/')
if ($preload.Contains('"')) { throw 'Unsupported diagnostic path.' }
$option = '--require="' + $preload + '"'
$values = @{
    NODE_OPTIONS=$option
    MARCHSIGNAL_PROBE_NPM_ROOT=$NpmRoot
    MARCHSIGNAL_PROBE_TRACE=$TracePath
    MARCHSIGNAL_PROBE_FIXTURE=$tar
    MARCHSIGNAL_PROBE_NODE_OPTIONS=$option
}
$contextFile = Join-Path $work 'context.env'
$childPreload = Join-Path $PSScriptRoot 'NpmChildPreload.cjs'
if ($childOnly) {
    # No assignment to parent process environment in this path.
    $values.Remove('NODE_OPTIONS')
    $values.Remove('MARCHSIGNAL_PROBE_NODE_OPTIONS')
    $values.MARCHSIGNAL_PROBE_ENV_FILE = $contextFile
    $values.MARCHSIGNAL_PROBE_PRELOAD = $childPreload
}
$previous = Get-ProbeEnvironmentSnapshot -Names (@('NODE_OPTIONS') + @($values.Keys) | Select-Object -Unique)
$oldExit = $global:LASTEXITCODE
$exitCode = $null
$pushed = $false
$restored = $false
try {
    $null = [IO.Directory]::CreateDirectory($fixture)
    $null = [IO.Directory]::CreateDirectory($project)
    [IO.File]::WriteAllText($userConfig,'')
    [IO.File]::WriteAllText($globalConfig,'')
    [IO.File]::WriteAllText((Join-Path $fixture 'package.json'),'{"name":"marchsignal-local-probe","version":"1.0.0","description":"Synthetic offline fixture"}')
    [IO.File]::WriteAllText((Join-Path $project 'package.json'),'{"name":"marchsignal-probe-project","version":"1.0.0","private":true}')
    $flags = @('--offline','--ignore-scripts','--no-audit','--no-fund','--no-update-notifier',"--userconfig=$userConfig","--globalconfig=$globalConfig","--cache=$(Join-Path $work 'cache')")
    Push-Location -LiteralPath $project
    $pushed = $true
    & $NodeExe $cli @flags pack $fixture "--pack-destination=$work" --quiet
    if ($LASTEXITCODE -ne 0 -or -not [IO.File]::Exists($tar)) { throw 'Local fixture pack failed.' }
    $choice = @()
    if ($Case -eq 'No') { $choice = @('--yes=false') }
    if ($Case -eq 'Yes') { $choice = @('--yes=true') }
    $nativeArgs = @($flags) + $choice + @("--package=$tar",'--call=echo MARCHSIGNAL_FIXTURE_EXECUTED')
    if ($childOnly) {
        $nativeArgs = @($flags) + $choice + @("--package=$tar",'--call=node child-check.cjs')
        $contextLines = foreach ($key in $values.Keys) {
            if ($values[$key] -match '["\r\n]') { throw 'Unsupported diagnostic context path.' }
            $key + '="' + $values[$key] + '"'
        }
        [IO.File]::WriteAllLines($contextFile,[string[]]$contextLines)
        [IO.File]::WriteAllText((Join-Path $project 'child-check.cjs'), @'
const fs = require('node:fs');
if (Object.keys(process.env).some(k => /^MARCHSIGNAL_PROBE_/i.test(k)) ||
    Object.hasOwn(process.env,'NODE_OPTIONS') ||
    process.execArgv.some(a => a.includes('NpmChildPreload.cjs') || a.includes('context.env'))) {
    throw new Error('Diagnostic context propagated to package child');
}
fs.writeFileSync('child-check.ok','ok');
console.log('MARCHSIGNAL_FIXTURE_EXECUTED');
console.log('PASS: Package child has no diagnostic preload or context.');
'@)
    }
    Write-Host "Launcher probe: $Launcher ($launcherType), case $Case. Local fixture only."
    if ($Case -in 'Accept','Decline') {
        $answer = if ($Case -eq 'Accept') { 'y' } else { 'n' }
        Write-Host "Switch away when prompt appears, click INTERACTION, then type $answer."
    }
    if ($childOnly) {
        $entry = if ($Launcher -eq 'ChildNpx') { Join-Path $NpmRoot 'bin\npx-cli.js' } else { $cli }
        $nodeFlags = @("--env-file=$contextFile","--require=$childPreload")
        $global:LASTEXITCODE = -9999
        if ($Launcher -eq 'ChildNpm') { & $NodeExe @nodeFlags $entry exec @nativeArgs }
        else { & $NodeExe @nodeFlags $entry @nativeArgs }
        $exitCode = $global:LASTEXITCODE
        $restored = Test-ProbeEnvironmentSnapshot -Snapshot $previous
    } else {
        # Legacy actual-launcher diagnostic only; scope is process-wide.
        foreach ($key in $values.Keys) { [Environment]::SetEnvironmentVariable($key,$values[$key],'Process') }
        try {
            $global:LASTEXITCODE = -9999
            if ($Launcher -eq 'npm') { & $command exec @nativeArgs }
            else { & $command @nativeArgs }
            $exitCode = $global:LASTEXITCODE
        } finally {
            Restore-ProbeEnvironment -Snapshot $previous
            $restored = Test-ProbeEnvironmentSnapshot -Snapshot $previous
        }
    }
    . (Join-Path $PSScriptRoot 'NpmProbeTraceState.ps1')
    $snapshot = if ([IO.File]::Exists($TracePath)) { [IO.File]::ReadAllText($TracePath) } else { '' }
    $state = Get-NpmProbeTraceState -Snapshot $snapshot
    $expected = if ($Case -in 'Decline','Accept') { 1 } else { 0 }
    $expectedExit = if ($Case -in 'Yes','Accept') { 0 } else { 1 }
    $childCheckPassed = $null
    if ($childOnly -and $Case -in 'Yes','Accept') {
        $childCheckPassed = [IO.File]::Exists((Join-Path $project 'child-check.ok'))
    }
    $pass = ($childCheckPassed -ne $false) -and $restored -and $state.ProcessId -gt 0 -and $state.ActiveId -eq 0 -and
        $state.BeginCount -eq $expected -and $state.EndCount -eq $expected -and $exitCode -eq $expectedExit
    [pscustomobject]@{
        Launcher=$Launcher; LauncherType=$launcherType; Case=$Case
        NativeExitCode=$exitCode; Ready=($state.ProcessId -gt 0)
        BeginCount=$state.BeginCount; EndCount=$state.EndCount; ActiveAtExit=$state.ActiveId
        EnvironmentRestored=$restored; ChildOnly=$childOnly; ChildCheckPassed=$childCheckPassed; Pass=[bool]$pass
    } | ConvertTo-Json | Write-Host
    if (-not $pass) { throw 'Actual launcher did not meet diagnostic contract; do not retry automatically.' }
} finally {
    try {
        if (-not $childOnly) { Restore-ProbeEnvironment -Snapshot $previous }
        if (-not (Test-ProbeEnvironmentSnapshot -Snapshot $previous)) { throw 'Diagnostic environment restoration failed.' }
    } finally {
        if ($pushed) { Pop-Location }
        if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
        $global:LASTEXITCODE = $oldExit
    }
}
# Parent expects harness success, separately from the observed native exit code.
$global:LASTEXITCODE = 0
