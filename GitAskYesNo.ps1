# Git's Windows retry hook: exit 0 = yes, nonzero = no.
# No automatic retry. EOF/noninteractive input is treated as no, like Git.
param([Parameter(Position=0)][string]$Question)
if ([string]::IsNullOrWhiteSpace($Question) -or [Console]::IsInputRedirected) { exit 1 }
$ErrorActionPreference = 'Stop'
$notify = $false
$sent = $false
$target = [IntPtr]::Zero
$id = 'ma-' + [guid]::NewGuid().ToString('N').Substring(0,13)
$token = $env:MARCHSIGNAL_SESSION
try {
    . "$PSScriptRoot\ConsoleWindow.ps1"
    . "$PSScriptRoot\Interaction.ps1"
    $c = Get-MarchSignalConfig
    $candidate = Get-MarchSignalTarget -Token $token
    if ($null -ne $candidate -and $candidate -eq [MarchSignal.NativeWindowV1]::GetConsoleWindow()) {
        $target = $candidate
        $notify = $c.Enabled -and $c.GitEnabled
    }
} catch { $notify = $false }
$exitCode = 1
$nextToast = [datetime]::MinValue
$question = $Question.Trim()
try {
    while ($true) {
        [Console]::Error.Write("$question (y/n) ")
        if (-not $notify) {
            $answer = [Console]::ReadLine()
        } else {
            $read = [MarchSignal.NativeWindowV1]::ReadLineAsync()
            while (-not $read.IsCompleted) {
                if ((Test-MarchSignalUnfocused -Window $target) -and [datetime]::UtcNow -ge $nextToast) {
                    try {
                        $message = 'Git is waiting for your response (y/n).'
                        if ($c.ShowGitQuestion) {
                            $message = ($question -replace '[\x00-\x1f\x7f]', ' ')
                            if ($message.Length -gt 170) { $message = $message.Substring(0,167) + '...' }
                        }
                        Show-MarchSignalToast -Token $token -Title "ACTION REQUIRED - $(Get-MarchSignalProject)" -Message $message -Detail 'Click to return to PowerShell' -Id $id -Action
                        $sent = $true
                    } catch { $notify = $false }
                    if ($c.ReminderSeconds -gt 0) { $nextToast = [datetime]::UtcNow.AddSeconds($c.ReminderSeconds) }
                    else { $nextToast = [datetime]::MaxValue }
                }
                Start-Sleep -Milliseconds 300
            }
            $answer = $read.GetAwaiter().GetResult()
        }
        if ($null -eq $answer) { break }
        switch ($answer.Trim().ToLowerInvariant()) {
            { $_ -in 'y','yes' } { $exitCode = 0; break }
            { $_ -in 'n','no' } { $exitCode = 1; break }
            default { [Console]::Error.WriteLine("Sorry, please type 'y' or 'n'."); continue }
        }
        if ($answer.Trim().ToLowerInvariant() -in 'y','yes','n','no') { break }
    }
} catch {
    [Console]::Error.WriteLine("MarchSignal Git prompt: $($_.Exception.Message)")
} finally {
    if ($sent) { Remove-MarchSignalToast -Id $id }
}
exit $exitCode
