# M3 feasibility only. Run with & in an ordinary installed MarchSignal 1.1.0 console.
# No installation, profile mutation, automatic answers, host replacement or input logging.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('ReadHost','NativeConfirm','Mandatory','Choice','Prompt','ShouldContinue','ScopedChoice')]
    [string]$Case
)
$ErrorActionPreference = 'Stop'
if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or [Console]::IsInputRedirected) {
    throw 'Run this probe in an interactive Windows PowerShell 7 ConsoleHost.'
}
if (-not (Get-Command MarchSignal -ErrorAction Ignore)) {
    throw 'MarchSignal 1.1.0 must already be installed and loaded.'
}
$status = MarchSignal status
if ($status.Version -ne '1.1.0' -or -not $status.Enabled -or -not $status.ReadHostEnabled -or -not $status.ReadHostHookActive) {
    throw 'Expected active MarchSignal 1.1.0 with Read-Host enabled.'
}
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
        # Only a unique disposable fixture is ever targeted; no user data is touched.
        $fixture = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-probe-' + [guid]::NewGuid().ToString('N') + '.tmp')
        try {
            [IO.File]::WriteAllText($fixture,'MarchSignal synthetic fixture')
            Write-Host 'Choose N (No) to preserve the synthetic fixture.'
            Microsoft.PowerShell.Management\Remove-Item -LiteralPath $fixture -Confirm:$true
            $accepted = [IO.File]::Exists($fixture)
        } finally {
            if ([IO.File]::Exists($fixture)) { [IO.File]::Delete($fixture) }
        }
    }
    'Mandatory' {
        Write-Host 'Enter dummy value OK when PowerShell requests ProbeValue.'
        $accepted = Invoke-ProbeMandatory
    }
    'Choice' {
        $accepted = Invoke-ProbeChoice
    }
    'Prompt' {
        $fields = [System.Collections.ObjectModel.Collection[System.Management.Automation.Host.FieldDescription]]::new()
        $field = [System.Management.Automation.Host.FieldDescription]::new('ProbeValue')
        $field.SetParameterType([string])
        $fields.Add($field)
        $result = $Host.UI.Prompt('MarchSignal M3 probe','Enter dummy value OK.',$fields)
        $accepted = ($null -ne $result -and $result.ContainsKey('ProbeValue') -and [string]$result['ProbeValue'] -ceq 'OK')
    }
    'ShouldContinue' {
        $accepted = Invoke-ProbeShouldContinue
    }
    'ScopedChoice' {
        # Explicit cooperative boundary, not automatic detection.
        # Reuse the existing Read-Host monitor only to establish feasibility.
        # It intentionally emits the existing READHOST label and log kind.
        $monitor = $null
        try {
            $monitor = Start-MarchSignalReadHostMonitor
            if ($null -eq $monitor) { throw 'Existing monitor did not initialize.' }
            $accepted = Invoke-ProbeChoice
        } finally {
            Stop-MarchSignalReadHostMonitor -Monitor $monitor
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
