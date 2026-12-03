# Native Read-Host proxy. Monitor has its own runspace, not its own process.
# Neither prompt text nor answer is passed to the monitor.
function global:Write-MarchSignalReadHostTrace {
    param([string]$Id,[string]$Event,[string]$Detail = '')
    try {
        $dir = Join-Path $env:LOCALAPPDATA 'MarchSignal'
        $null = [IO.Directory]::CreateDirectory($dir)
        $line = '{0:yyyy-MM-dd HH:mm:ss.fff} PID={1} MONITOR={2} EVENT={3} {4}' -f (Get-Date),$PID,$Id,$Event,$Detail
        for ($attempt = 0; $attempt -lt 3; $attempt++) {
            try {
                [IO.File]::AppendAllText((Join-Path $dir 'readhost-monitor.log'),$line.TrimEnd() + [Environment]::NewLine)
                break
            } catch [IO.IOException] {
                if ($attempt -lt 2) { [Threading.Thread]::Sleep(20) }
            }
        }
    } catch {}
}

function global:Start-MarchSignalReadHostMonitor {
    param([ValidateSet('ReadHost','Interaction')][string]$Kind = 'ReadHost')
    if (-not $global:MarchSignalConfig.Enabled -or [Console]::IsInputRedirected) { return }
    if ($Kind -eq 'ReadHost' -and (-not $global:MarchSignalConfig.ReadHostEnabled -or $global:MarchSignalScopedMonitorActive)) { return }
    if ($Kind -eq 'Interaction' -and -not $global:MarchSignalConfig.InteractionEnabled) { return }
    $oldExit = $global:LASTEXITCODE
    $prefix = if ($Kind -eq 'Interaction') { 'mi-' } else { 'mr-' }
    $id = $prefix + [guid]::NewGuid().ToString('N').Substring(0,13)
    $runspace = $null
    $worker = $null
    $signal = $null
    try {
        # Register the direct callback once in the interactive process before blocking.
        Initialize-MarchSignalDirectActivation
        $signal = [Threading.ManualResetEventSlim]::new($false)
        $runspace = [runspacefactory]::CreateRunspace([System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault2())
        $runspace.Name = "MarchSignal.ReadHost.$id"
        $runspace.ApartmentState = [Threading.ApartmentState]::MTA
        $runspace.ThreadOptions = [System.Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
        $runspace.Open()
        $worker = [powershell]::Create()
        $worker.Runspace = $runspace
        $null = $worker.AddCommand((Join-Path $global:MarchSignalRoot 'ReadHostMonitor.ps1'))
        $null = $worker.AddParameter('Token',$global:MarchSignalSessionToken)
        $null = $worker.AddParameter('StopSignal',$signal)
        $null = $worker.AddParameter('Id',$id)
        $null = $worker.AddParameter('Kind',$Kind)
        Write-MarchSignalReadHostTrace -Id $id -Event 'START_REQUEST'
        $async = $worker.BeginInvoke()
        return @{ Id=$id; Worker=$worker; Runspace=$runspace; Signal=$signal; Async=$async }
    } catch {
        Write-MarchSignalReadHostTrace -Id $id -Event 'START_ERROR' -Detail ('TYPE=' + $_.Exception.GetType().Name)
        if ($signal) { $signal.Set() }
        if ($worker) { $worker.Dispose() }
        if ($runspace) { $runspace.Dispose() }
        if ($signal) { $signal.Dispose() }
        # Failure must not prevent native input.
    } finally { $global:LASTEXITCODE = $oldExit }
}
function global:Stop-MarchSignalReadHostMonitor {
    param([hashtable]$Monitor)
    if ($null -eq $Monitor) { return }
    $oldExit = $global:LASTEXITCODE
    try {
        Write-MarchSignalReadHostTrace -Id $Monitor.Id -Event 'STOP_REQUEST'
        $Monitor.Signal.Set()
        if (-not $Monitor.Async.AsyncWaitHandle.WaitOne(2000)) {
            Write-MarchSignalReadHostTrace -Id $Monitor.Id -Event 'STOP_TIMEOUT'
            $Monitor.Worker.Stop()
        }
        $null = $Monitor.Worker.EndInvoke($Monitor.Async)
        if ($Monitor.Worker.Streams.Error.Count -gt 0) {
            Write-MarchSignalReadHostTrace -Id $Monitor.Id -Event 'WORKER_ERRORS' -Detail ('COUNT=' + $Monitor.Worker.Streams.Error.Count)
        }
    } catch {
        Write-MarchSignalReadHostTrace -Id $Monitor.Id -Event 'STOP_ERROR' -Detail ('TYPE=' + $_.Exception.GetType().Name)
    } finally {
        try { $Monitor.Worker.Dispose() } catch {}
        try { $Monitor.Runspace.Dispose() } catch {}
        try { $Monitor.Signal.Dispose() } catch {}
        Write-MarchSignalReadHostTrace -Id $Monitor.Id -Event 'DISPOSED'
        $global:LASTEXITCODE = $oldExit
    }
}
function global:Test-MarchSignalReadHostHook {
    $cmd = Get-Command Read-Host -ErrorAction Ignore
    return [bool]($cmd -and $cmd.CommandType -eq 'Function' -and $global:MarchSignalReadHostProxy -and $cmd.ScriptBlock -eq $global:MarchSignalReadHostProxy)
}
function global:Initialize-MarchSignalReadHostHook {
    if (Test-MarchSignalReadHostHook) { return }
    $command = Get-Command Read-Host -ErrorAction Stop
    if ($command.CommandType -ne 'Cmdlet' -or $command.ModuleName -ne 'Microsoft.PowerShell.Utility') {
        Write-Warning 'MarchSignal: existing Read-Host customization preserved.'
        return
    }
    try {
        $metadata = [System.Management.Automation.CommandMetadata]::new($command)
        # Derive the native binding attributes and parameter block, including
        # Prompt, MaskInput, AsSecureString and remaining-argument semantics.
        $binding = [System.Management.Automation.ProxyCommand]::GetCmdletBindingAttribute($metadata)
        $parameters = [System.Management.Automation.ProxyCommand]::GetParamBlock($metadata)
        $body = @'
process {
    $mnReadHostMonitor = $null
    try {
        $mnReadHostMonitor = Start-MarchSignalReadHostMonitor
        Microsoft.PowerShell.Utility\Read-Host @PSBoundParameters
    } finally {
        Stop-MarchSignalReadHostMonitor -Monitor $mnReadHostMonitor
    }
}
'@
        $proxy = [scriptblock]::Create("$binding`nparam(`n$parameters`n)`n$body")
        Set-Item -Path Function:\global:Read-Host -Value $proxy -ErrorAction Stop
        $global:MarchSignalReadHostProxy = (Get-Command Read-Host -CommandType Function -ErrorAction Stop).ScriptBlock
    } catch { Write-Warning "MarchSignal: Read-Host integration inactive: $($_.Exception.Message)" }
}

# Explicit scope only: no promise that a native prompt is actually active.
# Invoke once, propagate output/errors, never answer or inspect input.
function global:Invoke-MarchSignalInteraction {
    [CmdletBinding(PositionalBinding=$false)]
    param([Parameter(Mandatory,Position=0)][scriptblock]$ScriptBlock)
    if ($global:MarchSignalScopedMonitorActive) {
        & $ScriptBlock
        return
    }
    $mnScopedMonitor = $null
    try {
        $mnScopedMonitor = Start-MarchSignalReadHostMonitor -Kind Interaction
        if ($null -ne $mnScopedMonitor) { $global:MarchSignalScopedMonitorActive = $true }
        & $ScriptBlock
    } finally {
        if ($null -ne $mnScopedMonitor) {
            try { Stop-MarchSignalReadHostMonitor -Monitor $mnScopedMonitor }
            finally { $global:MarchSignalScopedMonitorActive = $false }
        }
    }
}
