# Explicit cooperative launcher; never replaces the native Python command.
function global:Invoke-MarchSignalPython {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$PythonExe,
        [Parameter(Mandatory)][string]$ScriptPath,
        [AllowEmptyCollection()][string[]]$ArgumentList=@(),
        [switch]$NoBytecode,
        [switch]$DisableInteraction,
        [ValidateRange(0,3600)][int]$TimeoutSeconds=0,
        [hashtable]$Evidence
    )
    $oldExit = $global:LASTEXITCODE
    $bridge = $null
    $process = $null
    $started = $false
    $exitCode = $null
    $directory = $null
    $trace = $null
    $traceRecords = @()
    $result = $null
    $mode = 'Passthrough'
    try {
        if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or
            [Console]::IsInputRedirected -or [Console]::IsOutputRedirected -or [Console]::IsErrorRedirected -or
            $MyInvocation.PipelineLength -ne 1 -or $MyInvocation.ExpectingInput -or
            (Get-Location).Provider.Name -ne 'FileSystem') {
            throw 'Explicit Python launcher requires a standalone native console.'
        }
        if (-not [IO.Path]::IsPathFullyQualified($PythonExe) -or -not [IO.Path]::IsPathFullyQualified($ScriptPath) -or
            [IO.Path]::GetFileName($PythonExe) -ine 'python.exe' -or [IO.Path]::GetExtension($ScriptPath) -ine '.py') {
            throw 'Explicit absolute python.exe and .py script paths required.'
        }
        foreach ($path in @($PythonExe,$ScriptPath)) {
            $item = Get-Item -LiteralPath $path -Force -ErrorAction Stop
            if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                throw 'Regular executable and script files required.'
            }
        }
        $psi = [Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = $PythonExe
        $psi.WorkingDirectory = (Get-Location).ProviderPath
        $psi.UseShellExecute = $false
        if ($NoBytecode) { $psi.ArgumentList.Add('-B') }
        $psi.ArgumentList.Add($ScriptPath)
        foreach ($arg in $ArgumentList) { $psi.ArgumentList.Add($arg) }
        # Never inherit a stale parent trace. Only the launched process sees this context.
        $null = $psi.Environment.Remove('MARCHSIGNAL_PYTHON_TRACE')
        $eligible = (-not $DisableInteraction -and $global:MarchSignalConfig.Enabled -and
            $global:MarchSignalConfig.InteractionEnabled -and $global:MarchSignalConfig.PythonIntegrationEnabled -and -not $global:MarchSignalScopedMonitorActive -and
            -not $env:CI -and -not (Test-Path Env:MARCHSIGNAL_PYTHON_TRACE) -and
            @(Get-Runspace | Where-Object { $_.Name -like 'MarchSignal.ReadHost.*' -or $_.Name -like 'MarchSignal.Npm.*' -or $_.Name -like 'MarchSignal.Python*' }).Count -eq 0)
        if ($eligible) {
            try {
                $null = Initialize-MarchSignalDirectActivation
                $directory = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-python-' + [guid]::NewGuid().ToString('N'))
                $null = [IO.Directory]::CreateDirectory($directory)
                $trace = Join-Path $directory 'trace.jsonl'
                $bridge = @{ Directory=$directory; Stop=$null; Ready=$null; Runspace=$null; Worker=$null; Async=$null; Result=@() }
                $bridge.Stop = [Threading.ManualResetEventSlim]::new($false)
                $bridge.Ready = [Threading.ManualResetEventSlim]::new($false)
                $bridge.Runspace = [runspacefactory]::CreateRunspace([Management.Automation.Runspaces.InitialSessionState]::CreateDefault2())
                $bridge.Runspace.Name = 'MarchSignal.Python.' + [guid]::NewGuid().ToString('N')
                $bridge.Runspace.ApartmentState = [Threading.ApartmentState]::MTA
                $bridge.Runspace.ThreadOptions = [Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
                $bridge.Runspace.Open()
                $bridge.Worker = [powershell]::Create()
                $bridge.Worker.Runspace = $bridge.Runspace
                $null = $bridge.Worker.AddCommand((Join-Path $global:MarchSignalRoot 'NpmMonitor.ps1'))
                $null = $bridge.Worker.AddParameter('InstalledRoot',$global:MarchSignalRoot)
                $null = $bridge.Worker.AddParameter('Token',$global:MarchSignalSessionToken)
                $null = $bridge.Worker.AddParameter('TracePath',$trace)
                $null = $bridge.Worker.AddParameter('StopSignal',$bridge.Stop)
                $null = $bridge.Worker.AddParameter('ReadySignal',$bridge.Ready)
                $bridge.Async = $bridge.Worker.BeginInvoke()
                if (-not $bridge.Ready.Wait(5000)) { throw 'Bridge startup timeout.' }
                $psi.Environment['MARCHSIGNAL_PYTHON_TRACE'] = $trace
                $mode = 'Bridge'
            } catch {
                if ($null -ne $bridge) { Stop-MarchSignalNpmBridge -Bridge $bridge }
                $bridge = $null
                $null = $psi.Environment.Remove('MARCHSIGNAL_PYTHON_TRACE')
            }
        }
        # Exactly one process start. Never retry the script on a nonzero exit or bridge failure.
        $process = [Diagnostics.Process]::new()
        $process.StartInfo = $psi
        $started = $process.Start()
        if (-not $started) { throw 'Python start failed.' }
        $timer = [Diagnostics.Stopwatch]::StartNew()
        while (-not $process.WaitForExit(100)) {
            if ($TimeoutSeconds -gt 0 -and $timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) {
                throw 'Explicit Python launch timed out.'
            }
        }
        $exitCode = $process.ExitCode
    } finally {
        try {
            if ($started -and -not $process.HasExited) {
                $process.Kill($true)
                $process.WaitForExit()
            }
        } finally {
            try {
                if ($null -ne $process) { $process.Dispose() }
                if ($null -ne $bridge) {
                    # Snapshot only the validated metadata contract, never arbitrary trace fields.
                    if ([IO.File]::Exists($trace) -and ([IO.FileInfo]::new($trace)).Length -le 16384) {
                        try {
                            . (Join-Path $global:MarchSignalRoot 'NpmTraceState.ps1')
                            $state = Get-MarchSignalNpmTraceState -Snapshot ([IO.File]::ReadAllText($trace))
                            $traceRecords = @($state.Lines | ForEach-Object { ConvertFrom-Json -InputObject $_ -DateKind String })
                        } catch {}
                    }
                    Stop-MarchSignalNpmBridge -Bridge $bridge
                    if (@($bridge.Result).Count -eq 1) { $result = $bridge.Result[0] }
                }
                if ($directory -and [IO.Directory]::Exists($directory)) {
                    Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction SilentlyContinue
                }
                if ($null -ne $Evidence) {
                    $Evidence.Mode = $mode
                    $Evidence.ExitCode = $exitCode
                    $Evidence.Trace = $traceRecords
                    $Evidence.BridgeResult = $result
                    $Evidence.TemporaryDirectoryRemoved = (-not $directory -or -not [IO.Directory]::Exists($directory))
                }
            } finally {
                $global:LASTEXITCODE = if ($null -ne $exitCode) { $exitCode } else { $oldExit }
            }
        }
    }
}
