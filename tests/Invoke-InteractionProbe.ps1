# M3 feasibility and explicit-scope prototype only. Run with & in an ordinary installed MarchSignal console.
# No installation, profile mutation, automatic answers, host replacement or input logging.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('ReadHost','NativeConfirm','Mandatory','Choice','Prompt','ShouldContinue','ScopedChoice','ScopedConfirm','ScopedMandatory','ScopedPrompt','ScopedShouldContinue','ScopedError')]
    [string]$Case
)
$ErrorActionPreference = 'Stop'
if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or [Console]::IsInputRedirected) {
    throw 'Run this probe in an interactive Windows PowerShell 7 ConsoleHost.'
}
if (-not (Get-Command MarchSignal -ErrorAction Ignore)) {
    throw 'MarchSignal must already be installed and loaded.'
}
$status = MarchSignal status
if ($status.Version -notin '1.1.0','1.2.0-rc.1','1.2.0' -or -not $status.Enabled -or -not $status.ReadHostEnabled -or -not $status.ReadHostHookActive) {
    throw 'Expected active MarchSignal 1.1.0, 1.2.0-rc.1 or 1.2.0 with Read-Host enabled.'
}
if ($status.Version -in '1.2.0-rc.1','1.2.0' -and -not $status.InteractionEnabled) { throw 'Enable InteractionEnabled for the candidate probe.' }
$PSDefaultParameterValues = @{}
$log = Join-Path (Join-Path $env:LOCALAPPDATA 'MarchSignal') 'readhost-monitor.log'
function Get-ProbeMonitorCount {
    if (-not (Test-Path -LiteralPath $log -PathType Leaf)) { return 0 }
    return @(Get-Content -LiteralPath $log | Where-Object {
        $_ -match "(?:^| )PID=$PID " -and $_ -match ' EVENT=START_REQUEST(?: |$)'
    }).Count
}
function Invoke-ProbeMandatory {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ProbeValue)
    return ($ProbeValue -ceq 'OK')
}
function Invoke-ProbeScoped {
    param([scriptblock]$Operation)
    if ($status.Version -in '1.2.0-rc.1','1.2.0') {
        Invoke-MarchSignalInteraction -ScriptBlock $Operation
        return
    }
    # Explicit caller-declared scope, not automatic detection.
    # Keep the current native input APIs and existing stable monitor untouched.
    $probeMonitor = $null
    try {
        $probeMonitor = Start-MarchSignalReadHostMonitor
        if ($null -eq $probeMonitor) { throw 'Existing monitor did not initialize.' }
        & $Operation
    } finally {
        Stop-MarchSignalReadHostMonitor -Monitor $probeMonitor
    }
}
function Invoke-ProbeConfirm {
    # Only a uniquely created synthetic fixture is targeted.
    $fixture = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-probe-' + [guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::WriteAllText($fixture,'MarchSignal synthetic fixture')
        Write-Host 'Choose N (No) to preserve the synthetic fixture.'
        Microsoft.PowerShell.Management\Remove-Item -LiteralPath $fixture -Confirm:$true
        return [IO.File]::Exists($fixture)
    } finally {
        if ([IO.File]::Exists($fixture)) { [IO.File]::Delete($fixture) }
    }
}
function Invoke-ProbePrompt {
    $fields = [System.Collections.ObjectModel.Collection[System.Management.Automation.Host.FieldDescription]]::new()
    $field = [System.Management.Automation.Host.FieldDescription]::new('ProbeValue')
    $field.SetParameterType([string])
    $fields.Add($field)
    $result = $Host.UI.Prompt('MarchSignal M3 probe','Enter dummy value OK.',$fields)
    return ($null -ne $result -and $result.ContainsKey('ProbeValue') -and [string]$result['ProbeValue'] -ceq 'OK')
}
function Invoke-ProbeChoice {
    $choices = [System.Collections.ObjectModel.Collection[System.Management.Automation.Host.ChoiceDescription]]::new()
    $choices.Add([System.Management.Automation.Host.ChoiceDescription]::new('&Yes','Synthetic choice only.'))
    $choices.Add([System.Management.Automation.Host.ChoiceDescription]::new('&No','Synthetic choice only.'))
    return ($Host.UI.PromptForChoice('MarchSignal M3 probe','Choose No. No operation will be executed.',$choices,1) -eq 1)
}
function Invoke-ProbeShouldContinue {
    [CmdletBinding()]
    param()
    return (-not $PSCmdlet.ShouldContinue('Choose No. No operation will be executed.','MarchSignal M3 probe'))
}
$before = Get-ProbeMonitorCount
Write-Host "M3 probe: $Case. Switch away only when the native prompt is visible."
Write-Host 'If no ACTION REQUIRED toast appears within 10 seconds, return manually. Ignore completion toasts.'
$accepted = $false
switch ($Case) {
    'ReadHost' {
        $accepted = ((Read-Host 'Enter dummy value OK') -ceq 'OK')
    }
    'NativeConfirm' {
        $accepted = Invoke-ProbeConfirm
    }
    'Mandatory' {
        Write-Host 'Enter dummy value OK when PowerShell requests ProbeValue.'
        $accepted = Invoke-ProbeMandatory
    }
    'Choice' {
        $accepted = Invoke-ProbeChoice
    }
    'Prompt' {
        $accepted = Invoke-ProbePrompt
    }
    'ShouldContinue' {
        $accepted = Invoke-ProbeShouldContinue
    }
    'ScopedChoice' {
        $accepted = Invoke-ProbeScoped { Invoke-ProbeChoice }
    }
    'ScopedConfirm' {
        $accepted = Invoke-ProbeScoped { Invoke-ProbeConfirm }
    }
    'ScopedMandatory' {
        Write-Host 'Enter dummy value OK when PowerShell requests ProbeValue.'
        $accepted = Invoke-ProbeScoped { Invoke-ProbeMandatory }
    }
    'ScopedPrompt' {
        $accepted = Invoke-ProbeScoped { Invoke-ProbePrompt }
    }
    'ScopedShouldContinue' {
        $accepted = Invoke-ProbeScoped { Invoke-ProbeShouldContinue }
    }
    'ScopedError' {
        # Remain focused. Verify error propagation and finally cleanup without a prompt.
        try {
            Invoke-ProbeScoped { throw [InvalidOperationException]::new('MarchSignal synthetic scope failure') }
        } catch {
            if ($_.Exception.Message -cne 'MarchSignal synthetic scope failure') { throw }
            $accepted = $true
        }
    }
}
$after = Get-ProbeMonitorCount
[pscustomobject]@{
    Case = $Case
    NativeResultAccepted = [bool]$accepted
    MonitorStarts = $after - $before
    RemainingMonitorRunspaces = @(Get-Runspace | Where-Object Name -Like 'MarchSignal.ReadHost.*').Count
    Host = $Host.Name
    HostApartment = [Threading.Thread]::CurrentThread.GetApartmentState().ToString()
    Version = $status.Version
}
