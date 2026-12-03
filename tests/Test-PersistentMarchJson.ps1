# Actual MarchJson compatibility check in a disposable offline npm project.
# No changes to profile, whitelist, existing projects or installed runtime.
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$status = MarchSignal status
if ($status.Version -ne '1.3.0-rc.2' -or -not $status.NpmProfileCooperative) { throw 'Expected installed cooperative rc.2.' }
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'NpmProfilePatch.ps1')
. (Join-Path $PSScriptRoot 'ProbeEnvironment.ps1')
$expectedHash = 'BBCC133B507D6AF1B08CA250BC20CFED2ACEB28D38E7DFC15F28C575B146C930'
if ((Get-MarchSignalNpmBodyHash (Get-Command npm -CommandType Function -ErrorAction Stop).Definition) -cne $expectedHash) { throw 'Installed npm function differs from accepted candidate.' }
$null = Get-Command Invoke-MarchJsonAwareNative -CommandType Function -ErrorAction Stop
$whitelistBefore = @($global:MarchJsonNpmScripts)
$name = $whitelistBefore | Where-Object {
    $_ -is [string] -and $_ -cmatch '^[A-Za-z0-9][A-Za-z0-9_:-]{0,79}$' -and $_ -notin 'preinstall','install','postinstall','prepare','prepublish','prepublishOnly','prepack','postpack','publish','postpublish','dependencies','restart','stop','start'
} | Select-Object -First 1
if (-not $name) { throw 'No safe existing whitelisted script name; no fixture executed.' }
$plainName = 'marchsignal-native-regression-' + [guid]::NewGuid().ToString('N').Substring(0,12)
if ($plainName -in $whitelistBefore) { throw 'Unexpected fixture name collision.' }
if ((Test-Path Env:NODE_OPTIONS) -or $env:CI -or @(Get-ChildItem Env: | Where-Object Name -Match '^(npm_config_|MARCHSIGNAL_(NPM_|PROBE_))').Count) { throw 'Existing configuration/diagnostic environment present.' }
$envBefore = Get-ProbeEnvironmentSnapshot -Names @('NODE_OPTIONS','MARCHSIGNAL_NPM_ROOT','MARCHSIGNAL_NPM_TRACE','MARCHSIGNAL_NPM_CONTEXT','MARCHSIGNAL_NPM_PRELOAD')
$npmCmd = Resolve-MarchNativeCommand 'npm.cmd'
if (-not [IO.Path]::IsPathFullyQualified([string]$npmCmd)) { throw 'Expected absolute npm.cmd.' }
$work = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-json-regression-' + [guid]::NewGuid().ToString('N'))
$oldExit = $global:LASTEXITCODE
$log = Join-Path $env:LOCALAPPDATA 'MarchSignal\npm-bridge.log'
$pushed = $false
try {
    $null = [IO.Directory]::CreateDirectory($work)
    $scripts = @{}
    $scripts[$name] = 'node emit.cjs'
    $scripts[$plainName] = 'node emit.cjs'
    @{name='marchsignal-json-regression';version='1.0.0';private=$true;scripts=$scripts} |
        ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $work 'package.json') -Encoding utf8
    [IO.File]::WriteAllText((Join-Path $work 'emit.cjs'), 'console.log(JSON.stringify({marchsignalRegression:true,items:[1,2,3]}));')
    $userConfig = Join-Path $work 'user.npmrc'
    $globalConfig = Join-Path $work 'global.npmrc'
    [IO.File]::WriteAllText($userConfig,'')
    [IO.File]::WriteAllText($globalConfig,'')
    $flags = @('--silent','--offline','--ignore-scripts','--no-audit','--no-fund','--no-update-notifier',"--userconfig=$userConfig","--globalconfig=$globalConfig","--cache=$(Join-Path $work 'cache')")
    $whiteArgs = @('run',$name)+$flags
    $plainArgs = @('run',$plainName)+$flags
    Push-Location -LiteralPath $work
    $pushed = $true
    $start = [DateTimeOffset]::UtcNow
    # Direct references and actual profile calls. Same synthetic payload only.
    $global:LASTEXITCODE = -9999
    $referenceJson = @(Invoke-MarchJsonAwareNative -FilePath $npmCmd -ArgumentList $whiteArgs -MergeStdErr *>&1)
    $referenceJsonExit = $global:LASTEXITCODE
    $global:LASTEXITCODE = -9999
    $actualJson = @(npm @whiteArgs *>&1)
    $actualJsonExit = $global:LASTEXITCODE
    $global:LASTEXITCODE = -9999
    $referenceNative = @(& $npmCmd @plainArgs *>&1)
    $referenceNativeExit = $global:LASTEXITCODE
    $global:LASTEXITCODE = -9999
    $actualNative = @(npm @plainArgs *>&1)
    $actualNativeExit = $global:LASTEXITCODE
    function Convert-FixtureOutput([object[]]$Records) {
        # Ignore ANSI color differences while retaining line boundaries and text.
        (($Records | ForEach-Object { $_.ToString() }) -join [Environment]::NewLine) -replace '\x1b\[[0-9;]*m',''
    }
    $jsonRef = Convert-FixtureOutput $referenceJson
    $jsonActual = Convert-FixtureOutput $actualJson
    $nativeRef = Convert-FixtureOutput $referenceNative
    $nativeActual = Convert-FixtureOutput $actualNative
    $payloadPresent = $jsonActual -match 'marchsignalRegression' -and $nativeActual -match 'marchsignalRegression'
    $sameJson = $jsonActual -ceq $jsonRef
    $sameNative = $nativeActual -ceq $nativeRef
    $distinct = $jsonRef -cne $nativeRef
    $records = if (Test-Path -LiteralPath $log -PathType Leaf) {
        @(Get-Content -LiteralPath $log -Tail 100 | ForEach-Object {
            try { ConvertFrom-Json -InputObject $_ -DateKind String } catch {}
        } | Where-Object { $_.Pid -eq $PID -and [DateTimeOffset]::Parse($_.Utc) -ge $start })
    } else { @() }
    $whitelistSame = (@($global:MarchJsonNpmScripts) -join [char]0) -ceq ($whitelistBefore -join [char]0)
    $envSame = Test-ProbeEnvironmentSnapshot -Snapshot $envBefore
    $profileSame = (Get-MarchSignalNpmBodyHash (Get-Command npm -CommandType Function).Definition) -ceq $expectedHash
    $remaining = @(Get-Runspace | Where-Object { $_.Name -like 'MarchSignal.Npm.*' -or $_.Name -like 'MarchSignal.ReadHost.*' }).Count
    $pass = $payloadPresent -and $sameJson -and $sameNative -and $referenceJsonExit -eq 0 -and $actualJsonExit -eq 0 -and $referenceNativeExit -eq 0 -and $actualNativeExit -eq 0 -and @($records).Count -eq 0 -and $whitelistSame -and $envSame -and $profileSame -and $remaining -eq 0
    [pscustomobject]@{
        WhitelistedScript=$name; PayloadPresent=[bool]$payloadPresent
        MarchJsonOutputMatchesReference=$sameJson; NativeOutputMatchesReference=$sameNative
        ReferenceRoutesDistinguishable=$distinct
        ReferenceJsonExit=$referenceJsonExit; ActualJsonExit=$actualJsonExit
        ReferenceNativeExit=$referenceNativeExit; ActualNativeExit=$actualNativeExit
        NewBridgeRecords=@($records).Count; WhitelistUnchanged=$whitelistSame
        EnvironmentUnchanged=$envSame; ProfileFunctionUnchanged=$profileSame
        RemainingRunspaces=$remaining; Pass=[bool]$pass
    } | ConvertTo-Json
    if (-not $pass) { throw 'Actual MarchJson/native regression failed.' }
    if (-not $distinct) { Write-Host 'NOTE: Outputs match references, but reference routes are not distinguishable by output alone.' }
    Write-Host 'PASS: Actual npm run output/exit parity with MarchJson and native references, no bridge.'
} finally {
    if ($pushed) { Pop-Location }
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
    $global:LASTEXITCODE = $oldExit
}
