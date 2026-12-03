# Installed candidate test, fresh offline synthetic package and private cache.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('npm','npx')][string]$Launcher,
    [Parameter(Mandatory)][ValidateSet('Decline','Accept','No','Yes','Passthrough')][string]$Case,
    [switch]$Cooperative,
    [switch]$ActualNpm,
    [switch]$PersistentNpm,
    [switch]$TemporaryNpx,
    [switch]$LookupNpx,
    [switch]$PersistentNpx
)
$ErrorActionPreference = 'Stop'
if ($LookupNpx) { $TemporaryNpx = $true }
if ($PersistentNpx -and ($Launcher -ne 'npx' -or $Cooperative -or $ActualNpm -or $PersistentNpm -or $TemporaryNpx)) { throw 'PersistentNpx requires npx and no other launch mode.' }
if ($ActualNpm -and ($Cooperative -or $Launcher -ne 'npm')) { throw 'ActualNpm requires npm and cannot be combined with Cooperative.' }
if ($TemporaryNpx -and ($ActualNpm -or $Cooperative -or $PersistentNpm -or $Launcher -ne 'npx')) { throw 'TemporaryNpx requires npx and no other launch mode.' }
$PSNativeCommandUseErrorActionPreference = $false
$status = MarchSignal status
if ($status.Version -notin '1.3.0-rc.1','1.3.0-rc.2','1.3.0-rc.3') { throw 'Expected installed candidate rc.1, rc.2 or rc.3.' }
if ($PersistentNpx -and ($status.Version -ne '1.3.0-rc.3' -or -not $status.NpxLookupEnabled -or -not $status.NpxLookup.Active)) { throw 'PersistentNpx requires active installed rc.3 opt-in.' }
if ($TemporaryNpx -and $status.Version -eq '1.3.0-rc.3' -and $status.NpxLookup.Active) { throw 'Disable persistent lookup before temporary routing tests.' }
if ($PersistentNpm -and ($ActualNpm -or $Cooperative -or $Launcher -ne 'npm' -or $status.Version -notin '1.3.0-rc.2','1.3.0-rc.3' -or -not $status.NpmProfileCooperative -or -not $status.NpmLauncherResolverAvailable)) { throw 'PersistentNpm requires the installed rc.2 or rc.3 cooperative profile.' }
if ($TemporaryNpx -and ($status.Version -ne '1.3.0-rc.2' -or -not $status.NpmLauncherResolverAvailable)) { throw 'TemporaryNpx requires installed rc.2.' }
if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or [Console]::IsInputRedirected -or [Console]::IsOutputRedirected) { throw 'Interactive Windows ConsoleHost required.' }
if ((Test-Path Env:NODE_OPTIONS) -or $env:CI -or @(Get-ChildItem Env: | Where-Object Name -Match '^(npm_config_|MARCHSIGNAL_(NPM_|PROBE_))').Count) { throw 'Existing configuration/diagnostic environment present.' }
. (Join-Path $PSScriptRoot 'ProbeEnvironment.ps1')
$names = @('NODE_OPTIONS','MARCHSIGNAL_NPM_ROOT','MARCHSIGNAL_NPM_TRACE','MARCHSIGNAL_NPM_CONTEXT','MARCHSIGNAL_NPM_PRELOAD')
$before = Get-ProbeEnvironmentSnapshot -Names $names
$npx = Get-Command npx -CommandType ExternalScript -ErrorAction Stop | Select-Object -First 1
$nodeDir = Split-Path -Parent $npx.Source
$nodeExe = Join-Path $nodeDir 'node.exe'
$root = Join-Path $nodeDir 'node_modules\npm'
$npmCli = Join-Path $root 'bin\npm-cli.js'
$entry = if ($Launcher -eq 'npm') { $npmCli } else { Join-Path $root 'bin\npx-cli.js' }
if ($TemporaryNpx) {
    . (Join-Path $PSScriptRoot 'NpxInvocationGuard.ps1')
    . (Join-Path $PSScriptRoot 'NpxRuntimeCandidate.ps1')
    if ($LookupNpx) { . (Join-Path $PSScriptRoot 'NpxLookupCandidate.ps1') }
    if ((Get-Command npx -ErrorAction Stop).CommandType -ne 'ExternalScript') { throw 'Original npx must be an external script.' }
}
if ($Cooperative -or $ActualNpm) {
    if ($Cooperative -and $Case -eq 'Passthrough') { throw 'Use the original runtime probe for Passthrough; cooperative probe requires a supported fixture.' }
    . (Join-Path (Split-Path -Parent $PSScriptRoot) 'NpmLauncher.ps1')
    $activeNpm = Get-Command npm -CommandType Function -ErrorAction Stop
    $body = $activeNpm.ScriptBlock.ToString().Replace([string][char]13+[char]10,[string][char]10).Trim()
    $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($body)))
    if ($hash -cne 'DB198D0265BE240FE38923817FBEA660583DDD821668A81DC45B4EF86009E6FD') { throw 'Active npm function changed since audit.' }
    if ($ActualNpm) { . (Join-Path $PSScriptRoot 'NpmProfileCandidate.ps1') }
    if ($Launcher -eq 'npm') {
        $shimPath = Resolve-MarchNativeCommand 'npm.cmd'
    } else {
        $shimPath = $npx.Source
    }
}
$work = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-runtime-probe-' + [guid]::NewGuid().ToString('N'))
$fixture = Join-Path $work 'fixture'
$project = Join-Path $work 'project'
$tar = Join-Path $work 'marchsignal-local-probe-1.0.0.tgz'
$log = Join-Path $env:LOCALAPPDATA 'MarchSignal\npm-bridge.log'
$pushed = $false
$oldExit = $global:LASTEXITCODE
try {
    $null = [IO.Directory]::CreateDirectory($fixture)
    $null = [IO.Directory]::CreateDirectory($project)
    $userConfig = Join-Path $work 'user.npmrc'
    $globalConfig = Join-Path $work 'global.npmrc'
    [IO.File]::WriteAllText($userConfig,'')
    [IO.File]::WriteAllText($globalConfig,'')
    [IO.File]::WriteAllText((Join-Path $fixture 'package.json'),'{"name":"marchsignal-local-probe","version":"1.0.0","description":"Synthetic offline fixture"}')
    [IO.File]::WriteAllText((Join-Path $project 'package.json'),'{"name":"marchsignal-probe-project","version":"1.0.0","private":true}')
    [IO.File]::WriteAllText((Join-Path $project 'child-check.cjs'), @'
const fs = require('node:fs');
if (Object.keys(process.env).some(k => /^MARCHSIGNAL_(NPM_|PROBE_)/i.test(k)) ||
    Object.hasOwn(process.env,'NODE_OPTIONS') ||
    process.execArgv.some(a => a.includes('NpmPreload.cjs') || a.includes('context.env'))) {
  throw new Error('Unexpected diagnostic context');
}
fs.writeFileSync('child-check.ok','ok');
console.log('PASS: Package child has no diagnostic context.');
'@)
    $flags = @('--offline','--ignore-scripts','--no-audit','--no-fund','--no-update-notifier',"--userconfig=$userConfig","--globalconfig=$globalConfig","--cache=$(Join-Path $work 'cache')")
    Push-Location -LiteralPath $project
    $pushed = $true
    & $nodeExe $npmCli @flags pack $fixture "--pack-destination=$work" --quiet
    if ($LASTEXITCODE -ne 0 -or -not [IO.File]::Exists($tar)) { throw 'Fixture pack failed.' }
    $nativeArgs = @()
    if ($Case -eq 'Passthrough') {
        if ($Launcher -ne 'npm' -and -not $TemporaryNpx -and -not $PersistentNpx) { throw 'Use npm, TemporaryNpx or PersistentNpx for Passthrough.' }
        $nativeArgs = @('--version')
    } else {
        if ($Launcher -eq 'npm') { $nativeArgs += 'exec' }
        $nativeArgs += $flags
        if ($Case -eq 'No') { $nativeArgs += '--yes=false' }
        if ($Case -eq 'Yes') { $nativeArgs += '--yes=true' }
        $nativeArgs += @("--package=$tar",'--call=node child-check.cjs')
    }
    if ($Case -in 'Decline','Accept') {
        $answer = if ($Case -eq 'Decline') { 'n' } else { 'y' }
        Write-Host "At prompt, switch away, click INTERACTION once, then type $answer."
    }
    $start = [DateTimeOffset]::UtcNow
    $global:LASTEXITCODE = -9999
    if ($PersistentNpx) {
        # Use only the loaded installed functions/handler; no temporary registration.
        $owned = $global:MarchSignalNpxRegistration
        $candidatePath = $global:MarchSignalNpxCandidatePath
        $originalShimHash = Get-MarchSignalLauncherFingerprint $npx.Source
        $beforeHook = Get-MarchSignalNpxHookStatus
        if ($Case -eq 'Passthrough') {
            $runner = { $versionFlag = '--version'; npx $versionFlag }
        } else {
            if (-not (Test-MarchSignalLauncherArguments -ArgumentList $nativeArgs)) { throw 'Unsupported synthetic fixture arguments.' }
            $statement = 'npx ' + (($nativeArgs | ForEach-Object { "'" + $_ + "'" }) -join ' ')
            if (-not (Test-MarchSignalNpxLiteralInvocation -Statement $statement -ArgumentList $nativeArgs)) { throw 'Synthetic literal fixture rejected.' }
            $runner = [scriptblock]::Create($statement)
        }
        & $runner
        $actualExit = $global:LASTEXITCODE
        try {
            $afterHook = Get-MarchSignalNpxHookStatus
            $after = Get-Command npx -ErrorAction Stop
            if (-not $afterHook.Active -or -not [object]::ReferenceEquals($owned,$global:MarchSignalNpxRegistration) -or
                $candidatePath -cne $global:MarchSignalNpxCandidatePath -or -not [IO.File]::Exists($candidatePath) -or
                ($afterHook.Redirects-$beforeHook.Redirects) -ne 1 -or
                $afterHook.RuntimeIdentityRejections -ne $beforeHook.RuntimeIdentityRejections -or
                $afterHook.ChangedFileRejections -ne $beforeHook.ChangedFileRejections -or
                $after.CommandType -ne 'ExternalScript' -or $after.Source -cne $npx.Source -or
                (Get-MarchSignalLauncherFingerprint $after.Source) -cne $originalShimHash) { throw 'Persistent npx routing or ownership contract differs.' }
            Write-Host 'PASS: Installed persistent npx redirected once; same owned handler and candidate preserved.'
            Write-Host 'PASS: Original npx resolution and shim fingerprint preserved.'
        } finally { $global:LASTEXITCODE = $actualExit }
    } elseif ($TemporaryNpx) {
        $originalShimHash = Get-MarchSignalLauncherFingerprint $npx.Source
        $candidatePath = Join-Path $work 'npx-candidate.ps1'
        New-MarchSignalNpxRuntimeCandidate -ShimPath $npx.Source -Destination $candidatePath
        if ($Case -eq 'Passthrough') {
            # Exercise stock reparse of an actual dynamic invocation.
            $runner = { $versionFlag = '--version'; npx $versionFlag }
        } else {
            # Generate only a literal statement from the harness-owned fixture
            # arguments. Never evaluate or replay arbitrary user command text.
            if (-not (Test-MarchSignalLauncherArguments -ArgumentList $nativeArgs)) { throw 'Unsupported synthetic fixture arguments.' }
            $statement = 'npx ' + (($nativeArgs | ForEach-Object { "'" + $_ + "'" }) -join ' ')
            if (-not (Test-MarchSignalNpxLiteralInvocation -Statement $statement -ArgumentList $nativeArgs)) { throw 'Synthetic literal fixture rejected.' }
            $runner = [scriptblock]::Create($statement)
        }
        $lookupRegistration = $null
        $lookupRemoved = $false
        try {
            if ($LookupNpx) {
                $candidateCommand = Get-Command -Name $candidatePath -CommandType ExternalScript -ErrorAction Stop
                $lookupRegistration = Start-MarchSignalNpxLookupCandidate -Original $npx -Candidate $candidateCommand -RequireRuntimeIdentity
                & $runner
            } else {
                & {
                    Set-Alias -Name npx -Value $candidatePath -Scope Local -ErrorAction Stop
                    & $runner
                }
            }
        } finally {
            $actualExit = $global:LASTEXITCODE
            try {
                if ($null -ne $lookupRegistration) {
                    $lookupRemoved = Stop-MarchSignalNpxLookupCandidate -Registration $lookupRegistration
                    if (-not $lookupRemoved) { throw 'Owned lookup handler was not restored; inspect handler ownership.' }
                }
                $after = Get-Command npx -ErrorAction Stop
                if ($after.CommandType -ne 'ExternalScript' -or $after.Source -cne $npx.Source -or
                    (Get-MarchSignalLauncherFingerprint $after.Source) -cne $originalShimHash) { throw 'Original npx shim or resolution changed.' }
            } finally { $global:LASTEXITCODE = $actualExit }
        }
        if ($LookupNpx) {
            if ($null -eq $lookupRegistration -or $lookupRegistration.State.Redirects -ne 1 -or
                $lookupRegistration.State.RejectedChangedFiles -ne 0 -or $lookupRegistration.State.RejectedRuntimeIdentity -ne 0 -or -not $lookupRemoved) {
                throw 'Unexpected lookup routing count or cleanup result.'
            }
            Write-Host 'PASS: Actual npx lookup redirected once; owned handler removed.'
        }
        Write-Host 'PASS: Original npx resolution and shim fingerprint preserved.'
    } elseif ($PersistentNpm) {
        npm @nativeArgs
    } elseif ($ActualNpm) {
        $originalCommand = Get-Command npm -CommandType Function -ErrorAction Stop
        if ($originalCommand.Options -band [Management.Automation.ScopedItemOptions]::AllScope) {
            throw 'AllScope npm function is unsupported by the temporary candidate.'
        }
        $original = $originalCommand.ScriptBlock
        $candidate = New-MarchSignalNpmProfileCandidate -Original $original
        $originalHash = Get-NpmProfileBodyHash -Body $original
        if ($originalHash -cne 'DB198D0265BE240FE38923817FBEA660583DDD821668A81DC45B4EF86009E6FD') { throw 'Unexpected original npm function.' }
        $runner = New-MarchSignalNpmScopedInvocation -Candidate $candidate
        try {
            # Scope exits naturally, even on error. Never dot-source the runner.
            & $runner -NativeArgs $nativeArgs
        } finally {
            $actualExit = $global:LASTEXITCODE
            try {
                $afterCommand = Get-Command npm -CommandType Function -ErrorAction Stop
                $afterHash = Get-NpmProfileBodyHash -Body $afterCommand.ScriptBlock
                if ($afterHash -cne $originalHash -or $afterCommand.Options -ne $originalCommand.Options) {
                    throw "Original npm function verification failed. Expected hash=$originalHash; observed hash=$afterHash."
                }
            } finally { $global:LASTEXITCODE = $actualExit }
        }
        Write-Host 'PASS: Original npm function unchanged after temporary candidate invocation.'
    } elseif ($Cooperative) {
        # Candidate launch boundary only, no replacement of live functions.
        $plan = Resolve-MarchSignalCooperativeLaunch -Launcher $Launcher -ShimPath $shimPath -ArgumentList $nativeArgs
        if ($null -eq $plan) { throw 'Cooperative launch plan declined; no fixture command executed.' }
        if ($plan.NodeExe -ine $nodeExe -or $plan.CliPath -ine $entry) { throw 'Unexpected native launch selection.' }
        Write-Host 'PASS: Cooperative launch plan selected audited native entry.'
        Invoke-MarchSignalNpm -NodeExe $plan.NodeExe -CliPath $plan.CliPath -ArgumentList $plan.ArgumentList
    } else {
        Invoke-MarchSignalNpm -NodeExe $nodeExe -CliPath $entry -ArgumentList $nativeArgs
    }
    $exitCode = $global:LASTEXITCODE
    $records = @(Get-Content -LiteralPath $log -Tail 100 -ErrorAction Stop | ForEach-Object {
        try { ConvertFrom-Json -InputObject $_ -DateKind String } catch {}
    } | Where-Object { $_.Pid -eq $PID -and [DateTimeOffset]::Parse($_.Utc) -ge $start })
    if (($ActualNpm -or $PersistentNpm -or $TemporaryNpx -or $PersistentNpx) -and $Case -eq 'Passthrough') {
        if ($records.Count -ne 0) { throw 'Original native passthrough unexpectedly invoked adapter.' }
        $record = [pscustomobject]@{Mode='OriginalNative';Ready=$false;BeginCount=0;EndCount=0;ActiveAtExit=0;MonitorStarts=0;MonitorStops=0;MonitorIds=@();StopReason='NotStarted';ErrorType=$null}
    } else {
        if ($records.Count -ne 1) { throw "Expected one new bridge lifecycle record; found $($records.Count)." }
        $record = $records[0]
    }
    $expected = if ($Case -in 'Decline','Accept') { 1 } else { 0 }
    $expectedExit = if ($Case -in 'Decline','No') { 1 } else { 0 }
    $childOK = if ($Case -in 'Accept','Yes') { [IO.File]::Exists((Join-Path $project 'child-check.ok')) } else { $null }
    $envOK = Test-ProbeEnvironmentSnapshot -Snapshot $before
    $remaining = @(Get-Runspace | Where-Object { $_.Name -like 'MarchSignal.Npm.*' -or $_.Name -like 'MarchSignal.ReadHost.*' }).Count
    $modeOK = if ($Case -eq 'Passthrough') { $record.Mode -eq $(if ($ActualNpm -or $PersistentNpm -or $TemporaryNpx -or $PersistentNpx) { 'OriginalNative' } else { 'Passthrough' }) -and -not $record.Ready -and $record.StopReason -eq 'NotStarted' } else { $record.Mode -eq 'Bridge' -and $record.Ready -and $record.StopReason -eq 'ParentFinished' }
    $pass = $modeOK -and -not $record.ErrorType -and $exitCode -eq $expectedExit -and $record.BeginCount -eq $expected -and
        $record.EndCount -eq $expected -and $record.ActiveAtExit -eq 0 -and $record.MonitorStarts -eq $expected -and
        $record.MonitorStops -eq $expected -and $childOK -ne $false -and $envOK -and $remaining -eq 0
    [pscustomobject]@{
        Launcher=$Launcher; Case=$Case; NativeExitCode=$exitCode; ChildCheckPassed=$childOK
        EnvironmentUnchanged=$envOK; RemainingRunspaces=$remaining; Lifecycle=$record; Pass=[bool]$pass
    } | ConvertTo-Json -Depth 6 | Write-Host
    if (-not $pass) { throw 'Runtime adapter contract failed; retain output. Foreground success must be checked separately.' }
    Write-Host 'PASS: Installed runtime adapter contract.'
} finally {
    if ($pushed) { Pop-Location }
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
    $global:LASTEXITCODE = $oldExit
}
