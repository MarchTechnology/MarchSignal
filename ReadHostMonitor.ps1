# Hidden helper; stdin is a lifetime pipe, NOT the user's input stream.
param([Parameter(Mandatory)][string]$Token)
$ErrorActionPreference = 'Stop'
$sent = $false
$id = 'mr-' + [guid]::NewGuid().ToString('N').Substring(0,13)
$pipe = $null
try {
    if ($Token -cnotmatch '^[0-9a-f]{32}$') { return }
    $pipe = [Console]::OpenStandardInput()
    $stop = $pipe.ReadAsync([byte[]]::new(1), 0, 1)
    if ($stop.IsCompleted) { return }
    . "$PSScriptRoot\ConsoleWindow.ps1"
    . "$PSScriptRoot\Interaction.ps1"
    $c = Get-MarchSignalConfig
    if (-not $c.Enabled -or -not $c.ReadHostEnabled) { return }
    $next = [datetime]::MinValue
    while (-not $stop.IsCompleted) {
        $target = Get-MarchSignalTarget -Token $Token
        if ($null -eq $target) { break }
        if ((Test-MarchSignalUnfocused -Window $target) -and [datetime]::UtcNow -ge $next -and -not $stop.IsCompleted) {
            Show-MarchSignalToast -Token $Token -Title 'ACTION REQUIRED - PowerShell' -Message 'Read-Host is waiting for your input.' -Detail 'Click to return to PowerShell' -Id $id -Action
            $sent = $true
            $next = if ($c.ReminderSeconds -gt 0) { [datetime]::UtcNow.AddSeconds($c.ReminderSeconds) } else { [datetime]::MaxValue }
        }
        Start-Sleep -Milliseconds 250
    }
} catch {
    # No prompt text, answer, credentials or command line are logged here.
} finally {
    if ($sent) { Remove-MarchSignalToast -Id $id }
    if ($pipe) { $pipe.Dispose() }
}
