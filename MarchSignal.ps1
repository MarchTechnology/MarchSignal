# Loaded at the end of the interactive PowerShell profile, after Oh My Posh.
if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost') { return }
try {
    . "$PSScriptRoot\ConsoleWindow.ps1"
    . "$PSScriptRoot\Interaction.ps1"
    . "$PSScriptRoot\ReadHost.ps1"
    . "$PSScriptRoot\NpmIntegration.ps1"
    . "$PSScriptRoot\NpmLauncher.ps1"
    . "$PSScriptRoot\NpxRouting.ps1"
    . "$PSScriptRoot\NpxIntegration.ps1"
    $mnWindow = [MarchSignal.NativeWindowV1]::GetConsoleWindow()
    if ($mnWindow -eq [IntPtr]::Zero -or -not [MarchSignal.NativeWindowV1]::IsWindowVisible($mnWindow)) {
        return # Deliberately do not guess the HWND for pseudoconsole hosts.
    }
    $global:MarchSignalRoot = $PSScriptRoot
    $global:MarchSignalConfig = Get-MarchSignalConfig
    if (-not (Get-Command Invoke-MarchSignalPython -ErrorAction Ignore)) {
        . (Join-Path $PSScriptRoot 'PythonIntegration.ps1')
    }
    $global:MarchSignalLastHistoryId = (Get-History -Count 1 -ErrorAction Ignore).Id
    if (-not $global:MarchSignalSessionToken -or $null -eq (Get-MarchSignalTarget -Token $global:MarchSignalSessionToken)) {
        $global:MarchSignalSessionToken = [guid]::NewGuid().ToString('N')
    }
    $mnSessions = Get-MarchSignalSessionDirectory
    $null = New-Item -ItemType Directory -Path $mnSessions -Force -ErrorAction Stop
    # Clean stale sessions, not merely old sessions that are still running.
    foreach ($mnFile in @(Get-ChildItem -LiteralPath $mnSessions -Filter '*.json' -File -ErrorAction SilentlyContinue)) {
        if ($mnFile.BaseName -cmatch '^[0-9a-f]{32}$' -and $null -eq (Get-MarchSignalTarget -Token $mnFile.BaseName)) {
            Remove-Item -LiteralPath $mnFile.FullName -ErrorAction SilentlyContinue
        }
    }
    $mnRecord = @{
        ProcessId = $PID
        StartTicks = (Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks.ToString()
        Window = $mnWindow.ToInt64().ToString()
        WindowOwner = [MarchSignal.NativeWindowV1]::Owner($mnWindow)
    }
    $mnRecord | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $mnSessions "$global:MarchSignalSessionToken.json") -Encoding utf8 -ErrorAction Stop
    $env:MARCHSIGNAL_SESSION = $global:MarchSignalSessionToken
    $env:MARCHSIGNAL_PWSH = (Join-Path $PSHOME 'pwsh.exe').Replace('\','/')
    $env:MARCHSIGNAL_GIT_SCRIPT = (Join-Path $PSScriptRoot 'GitAskYesNo.ps1').Replace('\','/')
    $global:MarchSignalGitHook = (Join-Path $PSScriptRoot 'git-ask-yesno.sh').Replace('\','/')
} catch {
    Write-Warning "MarchSignal initialization: $($_.Exception.Message)"
    return
}

function global:Update-MarchSignalGitHook {
    if ($global:MarchSignalConfig.Enabled -and $global:MarchSignalConfig.GitEnabled) {
        if (-not $env:GIT_ASK_YESNO -or $env:GIT_ASK_YESNO -eq $global:MarchSignalGitHook) {
            $env:GIT_ASK_YESNO = $global:MarchSignalGitHook
        } else {
            Write-Warning 'MarchSignal: existing GIT_ASK_YESNO preserved; Git integration not enabled in this session.'
        }
    } elseif ($env:GIT_ASK_YESNO -eq $global:MarchSignalGitHook) {
        Remove-Item Env:GIT_ASK_YESNO -ErrorAction Ignore
    }
}

function global:Invoke-MarchSignalCompletion {
    param([int]$ExitCode = 0)
    $originalExitCode = $global:LASTEXITCODE
    try {
        $history = Get-History -Count 1 -ErrorAction Ignore
        if ($null -eq $history -or $history.Id -eq $global:MarchSignalLastHistoryId) { return }
        # Mark only finished history records, not active or transient prompt redraws.
        if ([string]$history.ExecutionStatus -notin 'Completed','Failed','Stopped') { return }
        $global:MarchSignalLastHistoryId = $history.Id
        $c = $global:MarchSignalConfig
        if (-not $c.Enabled) { return }
        $duration = $history.EndExecutionTime - $history.StartExecutionTime
        if ($duration.TotalSeconds -lt $c.MinimumSeconds) { return }
        $window = [MarchSignal.NativeWindowV1]::GetConsoleWindow()
        if (-not (Test-MarchSignalUnfocused -Window $window)) { return }
        $status = if ($history.ExecutionStatus -eq 'Stopped') { 'CANCELLED' }
            elseif ($ExitCode -ne 0 -or $history.ExecutionStatus -eq 'Failed') { 'FAILED' }
            else { 'SUCCESS' }
        $command = 'PowerShell command'
        if ($c.ShowCommandLine) {
            $command = ($history.CommandLine -replace '[\x00-\x1f\x7f]+',' ').Trim()
            if ($command.Length -gt 120) { $command = $command.Substring(0,117) + '...' }
        } elseif ($history.CommandLine -match '^\s*([\w.\\/-]+)') {
            $command = $Matches[1]
        } elseif ($history.CommandLine -match '^\s*&\s*\{') { $command = 'PowerShell script block' }
        $elapsed = '{0:00}:{1:00}:{2:00}' -f [Math]::Floor($duration.TotalHours),$duration.Minutes,$duration.Seconds
        $id = 'mc-' + [guid]::NewGuid().ToString('N').Substring(0,13)
        Show-MarchSignalToast -Token $global:MarchSignalSessionToken -Title "$status - $(Get-MarchSignalProject)" -Message "Command: $command" -Detail "Duration: $elapsed | Status: $ExitCode" -Id $id
    } catch { Write-Verbose "MarchSignal completion: $($_.Exception.Message)" }
    finally { $global:LASTEXITCODE = $originalExitCode }
}

function global:MarchSignal {
    [CmdletBinding()]
    param([Parameter(Position=0)][string]$Command = 'help', [Parameter(Position=1)][string]$Value, [Alias('h')][switch]$Help)
    if ($Help) { $Command = 'help' }
    $path = Join-Path $global:MarchSignalRoot 'config.json'
    switch ($Command.ToLowerInvariant()) {
        'help' {
            @'
MarchSignal 1.3.0-rc.4 - PowerShell notifications
  MarchSignal status
  MarchSignal enable | disable
  MarchSignal edit | reload
  MarchSignal update
  MarchSignal test success | failed | action | focus
  Invoke-MarchSignalInteraction { <operation> }
  Invoke-MarchSignalPython -PythonExe <path> -ScriptPath <path> -ArgumentList <array>
  Invoke-MarchSignalNpm -NodeExe <path> -CliPath <path> -ArgumentList <array>
  MarchSignal -h
Use test action to simulate the Git retry hook without deleting anything.
Use test focus to send a clickable notification after 5 seconds.
'@
        }
        'status' {
            [pscustomobject]@{
                Version = '1.3.0-rc.4'
                ConfigPath = $path
                Enabled = $global:MarchSignalConfig.Enabled
                MinimumSeconds = $global:MarchSignalConfig.MinimumSeconds
                GitEnabled = $global:MarchSignalConfig.GitEnabled
                GitHookActive = ($env:GIT_ASK_YESNO -eq $global:MarchSignalGitHook)
                GitHook = $env:GIT_ASK_YESNO
                ReadHostEnabled = $global:MarchSignalConfig.ReadHostEnabled
                ReadHostHookActive = (Test-MarchSignalReadHostHook)
                InteractionEnabled = $global:MarchSignalConfig.InteractionEnabled
                NpmAdapterAvailable = [bool](Get-Command Invoke-MarchSignalNpm -CommandType Function -ErrorAction Ignore)
                NpmLauncherResolverAvailable = [bool](Get-Command Resolve-MarchSignalCooperativeLaunch -CommandType Function -ErrorAction Ignore)
                NpmProfileCooperative = [bool]((Get-Command npm -CommandType Function -ErrorAction Ignore).Definition -like '*# >>> MarchSignal cooperative npm >>>*')
                PythonIntegrationEnabled = $global:MarchSignalConfig.PythonIntegrationEnabled
                PythonLauncherAvailable = ((Get-Command Invoke-MarchSignalPython -CommandType Function -ErrorAction Ignore).ScriptBlock.File -ieq (Join-Path $global:MarchSignalRoot 'PythonIntegration.ps1'))
                NpxLookupEnabled = $global:MarchSignalConfig.NpxLookupEnabled
                NpxLookup = Get-MarchSignalNpxHookStatus
                ReminderSeconds = $global:MarchSignalConfig.ReminderSeconds
                ShowCommandLine = $global:MarchSignalConfig.ShowCommandLine
                ShowGitQuestion = $global:MarchSignalConfig.ShowGitQuestion
                CompletionHookActive = ((Get-Alias Set-PoshContext -ErrorAction Ignore).Definition -in 'Invoke-MarchSignalCompletion','Invoke-MarchSignalPoshContext')
                ActivationMode = 'Direct .NET foreground callback (MTA registrar + transport)'
                DirectCallbackRegistered = ([bool](('MarchSignal.DirectToast103' -as [type]) -and [MarchSignal.DirectToast103]::Registered))
                HostApartment = [Threading.Thread]::CurrentThread.GetApartmentState().ToString()
                CallbackRegistrationApartment = if ('MarchSignal.DirectToast103' -as [type]) { [MarchSignal.DirectToast103]::RegistrationApartment } else { 'Not initialized' }
                CallbackRegistrationThread = if ('MarchSignal.DirectToast103' -as [type]) { [MarchSignal.DirectToast103]::RegistrationThreadId } else { 0 }
                LegacyProtocolRegistered = (Test-Path 'HKCU:\Software\Classes\marchnotify-local\shell\open\command')
            }
        }
        { $_ -in 'enable','disable' } {
            $c = Get-MarchSignalConfig
            $c.Enabled = ($Command -eq 'enable')
            $temp = "$path.$PID.tmp"
            $c | ConvertTo-Json | Set-Content -LiteralPath $temp -Encoding utf8 -ErrorAction Stop
            Move-Item -LiteralPath $temp -Destination $path -Force -ErrorAction Stop
            $global:MarchSignalConfig = $c
            Update-MarchSignalGitHook
            Update-MarchSignalNpxHook
            Write-Host "MarchSignal $Command`: OK"
        }
        'edit' { notepad.exe $path }
        'reload' {
            $global:MarchSignalConfig = Get-MarchSignalConfig
            Update-MarchSignalGitHook
            Update-MarchSignalNpxHook
            Write-Host 'MarchSignal configuration reloaded.'
        }
        'update' {
            & (Join-Path $global:MarchSignalRoot 'Update.ps1')
        }
        'test' {
            switch ($Value) {
                { $_ -in 'success','failed' } {
                    $label = if ($Value -eq 'success') { 'SUCCESS' } else { 'FAILED' }
                    Show-MarchSignalToast -Token $global:MarchSignalSessionToken -Title "$label - MarchSignal test" -Message 'Manual test notification' -Detail 'Click to return to PowerShell' -Id ('mt-' + [guid]::NewGuid().ToString('N').Substring(0,13))
                }
                'action' {
                    if (-not $global:MarchSignalConfig.Enabled -or -not $global:MarchSignalConfig.GitEnabled) { throw 'Enable MarchSignal and GitEnabled first.' }
                    if ($env:GIT_ASK_YESNO -ne $global:MarchSignalGitHook) { throw 'MarchSignal Git hook not active.' }
                    Write-Host 'Simulating Git retry in 7 seconds. Switch to another application now.'
                    Start-Sleep -Seconds 7
                    # Git shell alias invokes the actual configured hook; no changes to a repository.
                    $git = Get-Command git.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1
                    & $git.Source -c 'alias.marchsignal-test=!"$GIT_ASK_YESNO" "MarchSignal test: Should I try again?"' marchsignal-test
                    $answerCode = $LASTEXITCODE
                    Write-Host "Git hook exit code: $answerCode (0 = yes, 1 = no)"
                    $global:LASTEXITCODE = $answerCode
                }
                'focus' {
                    Write-Host 'Switch to another application within 5 seconds.'
                    Start-Sleep -Seconds 5
                    Show-MarchSignalToast -Token $global:MarchSignalSessionToken -Title "FOCUS - MarchSignal test" -Message "Click this notification" -Detail "Return to the sending PowerShell" -Id ('mf-' + [guid]::NewGuid().ToString('N').Substring(0,13))
                }
                default { throw 'Usage: MarchSignal test success | failed | action | focus' }
            }
        }
        default { throw 'Unknown command. Run MarchSignal -h.' }
    }
}

Update-MarchSignalGitHook
$mnAlias = Get-Alias -Name Set-PoshContext -ErrorAction Ignore

if (
    $mnAlias -and
    $mnAlias.Definition -notin @(
        'Invoke-MarchSignal',
        'Invoke-MarchSignalCompletion',
        'Invoke-MarchSignalPoshContext'
    )
) {
    Write-Warning 'MarchSignal: existing custom alias preserved.'
}
else {
    $mnContext = Get-Command `
        Set-PoshContext `
        -CommandType Function `
        -ErrorAction Ignore

    if ($mnContext) {
        $global:MarchSignalOriginalPoshContext =
            $mnContext.ScriptBlock
    }
    else {
        $global:MarchSignalOriginalPoshContext = $null
    }

    function global:Invoke-MarchSignalPoshContext {
        param([int]$ExitCode = 0)

        if ($global:MarchSignalOriginalPoshContext) {
            & $global:MarchSignalOriginalPoshContext $ExitCode
        }

        Invoke-MarchSignalCompletion -ExitCode $ExitCode
    }

    Set-Alias `
        -Name Set-PoshContext `
        -Value Invoke-MarchSignalPoshContext `
        -Scope Global `
        -Force
}

Initialize-MarchSignalReadHostHook
Update-MarchSignalNpxHook
