# Independent in-process runspace. No host input, prompt text or answer.
param(
    [Parameter(Mandatory)][string]$Token,
    [Parameter(Mandatory)][Threading.ManualResetEventSlim]$StopSignal,
    [Parameter(Mandatory)][string]$Id,
    [ValidateSet('ReadHost','Interaction')][string]$Kind = 'ReadHost'
)
$ErrorActionPreference = 'Stop'
$sent = $false
$sequence = 0
$stage = 'INIT'
function Write-Trace([string]$Event,[string]$Detail = '') {
    try {
        $dir = Join-Path $env:LOCALAPPDATA 'MarchSignal'
        $null = [IO.Directory]::CreateDirectory($dir)
        $line = '{0:yyyy-MM-dd HH:mm:ss.fff} PID={1} MONITOR={2} EVENT={3} {4}' -f (Get-Date),$PID,$Id,$Event,$Detail
        for ($attempt=0; $attempt -lt 3; $attempt++) {
            try {
                [IO.File]::AppendAllText((Join-Path $dir 'readhost-monitor.log'),$line.TrimEnd() + [Environment]::NewLine)
                break
            } catch [IO.IOException] { if ($attempt -lt 2) { [Threading.Thread]::Sleep(20) } }
        }
    } catch {}
}
try {
    $idPattern = if ($Kind -eq 'Interaction') { '^mi-[0-9a-f]{13}$' } else { '^mr-[0-9a-f]{13}$' }
    if ($Token -cnotmatch '^[0-9a-f]{32}$' -or $Id -cnotmatch $idPattern) { return }
    Write-Trace 'STARTED'
    if ($StopSignal.IsSet) { return }
    . "$PSScriptRoot\ConsoleWindow.ps1"
    . "$PSScriptRoot\Interaction.ps1"
    $c = Get-MarchSignalConfig
    if (-not $c.Enabled -or ($Kind -eq 'ReadHost' -and -not $c.ReadHostEnabled) -or ($Kind -eq 'Interaction' -and -not $c.InteractionEnabled)) { Write-Trace 'DISABLED'; return }
    $stage = 'IMPORT'
    # Runspace-local commands; the native callback registration is process-wide.
    Import-Module BurntToast -MinimumVersion 1.1.0 -ErrorAction Stop
    if (-not [MarchSignal.DirectToast103]::Registered) { throw 'Parent callback not registered.' }
    $stage = 'POLL'
    $next = [datetime]::MinValue
    $last = $null
    Write-Trace 'READY'
    while (-not $StopSignal.IsSet) {
        $target = Get-MarchSignalTarget -Token $Token
        if ($null -eq $target) { Write-Trace 'TARGET_INVALID'; break }
        $foreground = [MarchSignal.NativeWindowV1]::GetForegroundWindow()
        $unfocused = [MarchSignal.NativeWindowV1]::IsWindowVisible($target) -and $foreground -ne $target
        if ($null -eq $last -or $last -ne $unfocused) {
            Write-Trace 'FOCUS' "UNFOCUSED=$unfocused TARGET_HWND=$target FOREGROUND=$foreground"
            $last = $unfocused
        }
        # Do not show while foreground is unknown (e.g. during a window transition).
        if ($unfocused -and $foreground -ne [IntPtr]::Zero -and [datetime]::UtcNow -ge $next -and -not $StopSignal.IsSet) {
            $stage = 'SEND'
            $sequence++
            Write-Trace 'SEND_REQUEST' "SEQ=$sequence"
            if ($Kind -eq 'Interaction') {
                Show-MarchSignalToast -Token $Token -Title 'INTERACTION - PowerShell' -Message 'A monitored operation may need your attention.' -Detail 'Click to return to PowerShell' -Id $Id -Action -Interaction -StopSignal $StopSignal
            } else {
                Show-MarchSignalToast -Token $Token -Title 'ACTION REQUIRED - PowerShell' -Message 'Read-Host is waiting for your input.' -Detail 'Click to return to PowerShell' -Id $Id -Action -ReadHost -StopSignal $StopSignal
            }
            $sent = $true
            Write-Trace 'SENT' "SEQ=$sequence"
            $next = if ($c.ReminderSeconds -gt 0) { [datetime]::UtcNow.AddSeconds($c.ReminderSeconds) } else { [datetime]::MaxValue }
            $stage = 'POLL'
        }
        $null = $StopSignal.Wait(250)
    }
} catch {
    if ($StopSignal.IsSet) { Write-Trace 'SEND_CANCELLED' ('STAGE=' + $stage) }
    else { Write-Trace 'ERROR' ('STAGE=' + $stage + ' TYPE=' + $_.Exception.GetBaseException().GetType().Name) }
} finally {
    if ($sent) {
        try {
            Remove-MarchSignalTransport -Id $Id
            Write-Trace 'REMOVED'
        } catch { Write-Trace 'REMOVE_ERROR' ('TYPE=' + $_.Exception.GetType().Name) }
    }
    Write-Trace 'STOPPED'
}
