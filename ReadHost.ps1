# Opt-out proxy for the native Read-Host cmdlet. Never inspect the prompt or answer.
function global:Start-MarchSignalReadHostMonitor {
    if (-not $global:MarchSignalConfig.Enabled -or -not $global:MarchSignalConfig.ReadHostEnabled -or [Console]::IsInputRedirected) { return }
    $oldExit = $global:LASTEXITCODE
    $process = $null
    try {
        # Register before the input blocks this runspace. The .NET delegate is unchanged.
        Initialize-MarchSignalDirectActivation
        $psi = [Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = Join-Path $PSHOME 'pwsh.exe'
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        foreach ($arg in @('-NoLogo','-NoProfile','-NonInteractive','-File', (Join-Path $global:MarchSignalRoot 'ReadHostMonitor.ps1'), '-Token', $global:MarchSignalSessionToken)) {
            $psi.ArgumentList.Add($arg)
        }
        $process = [Diagnostics.Process]::Start($psi)
        $null = $process.StandardOutput.ReadToEndAsync()
        $null = $process.StandardError.ReadToEndAsync()
        return $process
    } catch {
        if ($process) {
            try { $process.StandardInput.Close() } catch {}
            $process.Dispose()
        }
        # A notification failure must not prevent the normal prompt.
        Write-Verbose "MarchSignal Read-Host monitor: $($_.Exception.Message)"
    } finally { $global:LASTEXITCODE = $oldExit }
}
function global:Stop-MarchSignalReadHostMonitor {
    param([Diagnostics.Process]$Monitor)
    if ($null -eq $Monitor) { return }
    try {
        # EOF signals the independent monitor to remove its toast and exit.
        $Monitor.StandardInput.Close()
        $null = $Monitor.WaitForExit(1000)
    } catch {} finally { $Monitor.Dispose() }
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
