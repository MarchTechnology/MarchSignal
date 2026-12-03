# M4-B1/B2 offline diagnostic. Stable MarchSignal stays installed.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('BaselineDecline','Decline','No','Yes','Accept')][string]$Case,[switch]$Bridge,[ValidateSet('Direct','npm','npx','ChildNpm','ChildNpx')][string]$Launcher='Direct')
$ErrorActionPreference = 'Stop'
if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or [Console]::IsInputRedirected) { throw 'Interactive Windows ConsoleHost required.' }
if ((MarchSignal status).Version -ne '1.2.0') { throw 'Expected installed MarchSignal 1.2.0.' }
$npx = Get-Command npx -CommandType ExternalScript -ErrorAction Stop | Select-Object -First 1
$dir = Split-Path -Parent $npx.Source
$nodeExe = Join-Path $dir 'node.exe'
$root = Join-Path $dir 'node_modules\npm'
if (-not (Test-Path -LiteralPath $nodeExe -PathType Leaf)) { throw 'Node executable not found alongside npx. Do not substitute a custom function.' }
if (-not (Test-Path -LiteralPath (Join-Path $root 'bin\npm-cli.js') -PathType Leaf)) { throw 'npm CLI not found alongside npx.' }
$harness = Join-Path $PSScriptRoot 'Invoke-NpmPromptProbe.cjs'
if ($Launcher -ne 'Direct' -and (-not $Bridge -or $Case -eq 'BaselineDecline')) { throw 'Launcher probe requires -Bridge and an instrumented case.' }
if (-not $Bridge) {
    & $nodeExe $harness $root $Case
    if ($LASTEXITCODE -ne 0) { throw "Probe $Case did not meet the expected contract; retain the output." }
    return
}
if ($Case -eq 'BaselineDecline') { throw 'BaselineDecline deliberately has no instrumentation; omit -Bridge.' }
$status = MarchSignal status
if (-not $status.Enabled -or -not $status.InteractionEnabled) { throw 'Enable MarchSignal and InteractionEnabled for this diagnostic.' }
if ($global:MarchSignalScopedMonitorActive) { throw 'Run directly, not inside another interaction scope.' }
if ($global:MarchSignalSessionToken -cnotmatch '^[0-9a-f]{32}$') { throw 'Missing stable session token.' }
Initialize-MarchSignalDirectActivation
$directory = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-bridge-' + [guid]::NewGuid().ToString('N'))
$trace = Join-Path $directory 'trace.jsonl'
$stop = $null
$ready = $null
$runspace = $null
$worker = $null
$async = $null
$bridgeResult = $null
$nativeExit = $null
try {
    $null = [IO.Directory]::CreateDirectory($directory)
    $stop = [Threading.ManualResetEventSlim]::new($false)
    $ready = [Threading.ManualResetEventSlim]::new($false)
    $runspace = [runspacefactory]::CreateRunspace([System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault2())
    $runspace.Name = 'MarchSignal.CliProbe.' + [guid]::NewGuid().ToString('N')
    $runspace.ApartmentState = [Threading.ApartmentState]::MTA
    $runspace.ThreadOptions = [System.Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
    $runspace.Open()
    $worker = [powershell]::Create()
    $worker.Runspace = $runspace
    $null = $worker.AddCommand((Join-Path $PSScriptRoot 'Watch-NpmPromptProbe.ps1'))
    $null = $worker.AddParameter('InstalledRoot',$global:MarchSignalRoot)
    $null = $worker.AddParameter('Token',$global:MarchSignalSessionToken)
    $null = $worker.AddParameter('TracePath',$trace)
    $null = $worker.AddParameter('StopSignal',$stop)
    $null = $worker.AddParameter('ReadySignal',$ready)
    $async = $worker.BeginInvoke()
    if (-not $ready.Wait(5000)) { throw 'Bridge did not initialize.' }
    if ($Launcher -eq 'Direct') {
        & $nodeExe $harness $root $Case $trace
    } else {
        & (Join-Path $PSScriptRoot 'Invoke-NpmLauncherFixture.ps1') -Launcher $Launcher -Case $Case -NodeExe $nodeExe -NpmRoot $root -TracePath $trace
    }
    $nativeExit = $LASTEXITCODE
} finally {
    try {
        if ($stop) { $stop.Set() }
        if ($async) {
            if (-not $async.AsyncWaitHandle.WaitOne(8000)) {
                Write-Warning 'Bridge shutdown deadline exceeded.'
                $worker.Stop()
            }
            $bridgeResult = @($worker.EndInvoke($async))
            if ($worker.Streams.Error.Count) { Write-Warning "Bridge worker errors: $($worker.Streams.Error.Count)" }
            if ($bridgeResult.Count -eq 1) {
                Write-Host '=== Bridge result ==='
                $bridgeResult[0] | ConvertTo-Json -Depth 5 | Write-Host
            }
        }
    } finally {
        if ($worker) { $worker.Dispose() }
        if ($runspace) { $runspace.Dispose() }
        if ($ready) { $ready.Dispose() }
        if ($stop) { $stop.Dispose() }
        if (Test-Path -LiteralPath $directory) { Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction SilentlyContinue }
        if ($null -ne $nativeExit) { $global:LASTEXITCODE = $nativeExit }
    }
}
$expected = if ($Case -in 'Decline','Accept') { 1 } else { 0 }
if ($nativeExit -ne 0 -or $bridgeResult.Count -ne 1 -or
    $bridgeResult[0].ErrorType -or $bridgeResult[0].BeginCount -ne $expected -or
    $bridgeResult[0].EndCount -ne $expected -or $bridgeResult[0].MonitorStarts -ne $expected -or
    $bridgeResult[0].MonitorStops -ne $expected -or
    $bridgeResult[0].StopReason -ne 'ParentFinished') {
    throw "Bridge probe $Case did not meet the expected contract; retain the output."
}
Write-Host "PASS: Bridge $Case." -ForegroundColor Green
