# Cooperative native launch adapter. No replacement of node/npm/npx commands.
# Source candidate: not loaded by the stable profile or installer yet.
function global:Test-MarchSignalNpmEligibility {
    param([string]$NodeExe,[string]$CliPath,[AllowEmptyCollection()][string[]]$ArgumentList)
    if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or [Console]::IsInputRedirected -or [Console]::IsOutputRedirected) { return $false }
    if (-not $global:MarchSignalConfig.Enabled -or -not $global:MarchSignalConfig.InteractionEnabled -or $global:MarchSignalScopedMonitorActive) { return $false }
    if ((Test-Path -LiteralPath 'Env:NODE_OPTIONS') -or $env:CI -or @(Get-ChildItem Env: | Where-Object Name -Like 'MARCHSIGNAL_NPM_*').Count) { return $false }
    if (-not [IO.Path]::IsPathFullyQualified($NodeExe) -or -not [IO.Path]::IsPathFullyQualified($CliPath)) { return $false }
    if ([IO.Path]::GetFileName($NodeExe) -ine 'node.exe' -or -not (Test-Path -LiteralPath $NodeExe -PathType Leaf) -or -not (Test-Path -LiteralPath $CliPath -PathType Leaf)) { return $false }
    $version = [string](Get-Item -LiteralPath $NodeExe -ErrorAction Stop).VersionInfo.ProductVersion
    if ($version -notmatch '^v?24\.21\.0(?:\.0)?$') { return $false }
    $name = [IO.Path]::GetFileName($CliPath)
    return ($name -ieq 'npx-cli.js' -or ($name -ieq 'npm-cli.js' -and $ArgumentList.Count -gt 0 -and $ArgumentList[0] -ceq 'exec'))
}

function global:Write-MarchSignalNpmContext {
    param([string]$Path,[hashtable]$Values)
    $lines = foreach ($key in $Values.Keys) {
        if ($key -cnotmatch '^MARCHSIGNAL_NPM_(ROOT|TRACE|CONTEXT|PRELOAD)$' -or
            $Values[$key] -isnot [string] -or [string]::IsNullOrEmpty($Values[$key]) -or $Values[$key] -match "['\x00\r\n]") { throw 'Unsupported npm context field.' }
        "$key='$($Values[$key])'"
    }
    [IO.File]::WriteAllLines($Path,[string[]]$lines,[Text.UTF8Encoding]::new($false))
}

function global:Stop-MarchSignalNpmBridge {
    param([hashtable]$Bridge)
    $oldExit = $global:LASTEXITCODE
    try {
        if ($Bridge.Stop) { $Bridge.Stop.Set() }
        if ($Bridge.Async) {
            if (-not $Bridge.Async.AsyncWaitHandle.WaitOne(8000)) { $Bridge.Worker.Stop() }
            $null = $Bridge.Worker.EndInvoke($Bridge.Async)
        }
    } catch {} finally {
        try { if ($Bridge.Worker) { $Bridge.Worker.Dispose() } } catch {}
        try { if ($Bridge.Runspace) { $Bridge.Runspace.Dispose() } } catch {}
        try { if ($Bridge.Ready) { $Bridge.Ready.Dispose() } } catch {}
        try { if ($Bridge.Stop) { $Bridge.Stop.Dispose() } } catch {}
        try { if ($Bridge.Directory) { Remove-Item -LiteralPath $Bridge.Directory -Recurse -Force -ErrorAction Stop } } catch {}
        $global:LASTEXITCODE = $oldExit
    }
}

function global:Start-MarchSignalNpmBridge {
    param([string]$CliPath,[string]$AdapterRoot)
    $oldExit = $global:LASTEXITCODE
    $bridge = @{ Directory=$null; Stop=$null; Ready=$null; Runspace=$null; Worker=$null; Async=$null; Flags=@() }
    $started = $false
    try {
        $root = Split-Path -Parent (Split-Path -Parent $CliPath)
        $meta = Get-Content -LiteralPath (Join-Path $root 'package.json') -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($meta.name -ne 'npm' -or $meta.version -ne '11.19.0') { return }
        $preload = Join-Path $AdapterRoot 'NpmPreload.cjs'
        if (-not (Test-Path -LiteralPath $preload -PathType Leaf)) { return }
        Initialize-MarchSignalDirectActivation
        $directory = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-npm-' + [guid]::NewGuid().ToString('N'))
        $null = [IO.Directory]::CreateDirectory($directory)
        $bridge.Directory = $directory
        $trace = Join-Path $directory 'trace.jsonl'
        $context = Join-Path $directory 'context.env'
        Write-MarchSignalNpmContext -Path $context -Values @{
            MARCHSIGNAL_NPM_ROOT=$root; MARCHSIGNAL_NPM_TRACE=$trace
            MARCHSIGNAL_NPM_CONTEXT=$context; MARCHSIGNAL_NPM_PRELOAD=$preload
        }
        $bridge.Stop = [Threading.ManualResetEventSlim]::new($false)
        $bridge.Ready = [Threading.ManualResetEventSlim]::new($false)
        $bridge.Runspace = [runspacefactory]::CreateRunspace([System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault2())
        $bridge.Runspace.Name = 'MarchSignal.Npm.' + [guid]::NewGuid().ToString('N')
        $bridge.Runspace.ApartmentState = [Threading.ApartmentState]::MTA
        $bridge.Runspace.ThreadOptions = [System.Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
        $bridge.Runspace.Open()
        $bridge.Worker = [powershell]::Create()
        $bridge.Worker.Runspace = $bridge.Runspace
        $null = $bridge.Worker.AddCommand((Join-Path $AdapterRoot 'NpmMonitor.ps1'))
        $null = $bridge.Worker.AddParameter('InstalledRoot',$global:MarchSignalRoot)
        $null = $bridge.Worker.AddParameter('Token',$global:MarchSignalSessionToken)
        $null = $bridge.Worker.AddParameter('TracePath',$trace)
        $null = $bridge.Worker.AddParameter('StopSignal',$bridge.Stop)
        $null = $bridge.Worker.AddParameter('ReadySignal',$bridge.Ready)
        $bridge.Async = $bridge.Worker.BeginInvoke()
        if (-not $bridge.Ready.Wait(5000)) { return }
        $bridge.Flags = @("--env-file=$context","--require=$preload")
        $started = $true
        return $bridge
    } catch { # Fail open before native execution.
    } finally {
        if (-not $started) { Stop-MarchSignalNpmBridge -Bridge $bridge }
        $global:LASTEXITCODE = $oldExit
    }
}

# Call at an existing launcher's native invocation point. ArgumentList is explicit;
# native PowerShell argument-passing mode remains unchanged. Interactive use only.
function global:Invoke-MarchSignalNpm {
    param(
        [Parameter(Mandatory)][string]$NodeExe,
        [Parameter(Mandatory)][string]$CliPath,
        [AllowEmptyCollection()][string[]]$ArgumentList = @()
    )
    $bridge = $null
    try {
        if (Test-MarchSignalNpmEligibility -NodeExe $NodeExe -CliPath $CliPath -ArgumentList $ArgumentList) {
            $bridge = Start-MarchSignalNpmBridge -CliPath $CliPath -AdapterRoot $PSScriptRoot
        }
    } catch {}
    try {
        if ($null -ne $bridge) {
            $nodeFlags = $bridge.Flags
            & $NodeExe @nodeFlags $CliPath @ArgumentList
        } else {
            & $NodeExe $CliPath @ArgumentList
        }
    } finally {
        # Never retry the native operation, including nonzero exit, cancellation,
        # or a Node bootstrap error. Preserve the native exit code.
        if ($null -ne $bridge) { Stop-MarchSignalNpmBridge -Bridge $bridge }
    }
}
