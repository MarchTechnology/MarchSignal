# M4-D2-A: explicit audited Python launchers, synthetic input only.
[CmdletBinding()]
param(
    [switch]$ValidateIntegrityAssertionOnly,
    [switch]$CancellationAndSecureInput
)
$ErrorActionPreference = 'Stop'

function Test-PythonProbeIntegrity {
    param([psobject]$Evidence)
    $flags = @('HandlerUnchanged','CandidateUnchanged','CountersUnchanged','Active',
        'PathUnchanged','ConfigUnchanged','ProfileUnchanged','NodeOptionsAbsent',
        'PythonResolutionUnchanged','ExecutableHashesUnchanged')
    foreach ($name in $flags) {
        $property = $Evidence.PSObject.Properties[$name]
        if ($null -eq $property -or $property.Value -isnot [bool] -or -not $property.Value) {
            return $false
        }
    }
    $count = $Evidence.PSObject.Properties['RemainingMonitorRunspaces']
    return ($null -ne $count -and $count.Value -is [int] -and $count.Value -eq 0)
}

function Test-PythonProbeIntegrityContract {
    $sample = [ordered]@{
        HandlerUnchanged=$true; CandidateUnchanged=$true; CountersUnchanged=$true; Active=$true
        PathUnchanged=$true; ConfigUnchanged=$true; ProfileUnchanged=$true; NodeOptionsAbsent=$true
        PythonResolutionUnchanged=$true; ExecutableHashesUnchanged=$true; RemainingMonitorRunspaces=0
    }
    if (-not (Test-PythonProbeIntegrity ([pscustomobject]$sample))) { throw 'Valid mixed-type evidence rejected.' }
    $sample.RemainingMonitorRunspaces = 1
    if (Test-PythonProbeIntegrity ([pscustomobject]$sample)) { throw 'Runspace leak accepted.' }
    $sample.RemainingMonitorRunspaces = $false
    if (Test-PythonProbeIntegrity ([pscustomobject]$sample)) { throw 'Boolean count accepted.' }
    $sample.RemainingMonitorRunspaces = 0
    $sample.Active = $false
    if (Test-PythonProbeIntegrity ([pscustomobject]$sample)) { throw 'False flag accepted.' }
    $sample.Active = 0
    if (Test-PythonProbeIntegrity ([pscustomobject]$sample)) { throw 'Numeric flag accepted.' }
    $sample.Remove('Active')
    if (Test-PythonProbeIntegrity ([pscustomobject]$sample)) { throw 'Missing flag accepted.' }
    Write-Host 'PASS: Integrity assertion contract 6/6.'
}
$oldExit = $global:LASTEXITCODE
try {
    if ($ValidateIntegrityAssertionOnly -and $CancellationAndSecureInput) { throw 'Choose a single diagnostic mode.' }
    Test-PythonProbeIntegrityContract
    if ($ValidateIntegrityAssertionOnly) { return }
    $status = MarchSignal status
    if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or
        [Console]::IsInputRedirected -or [Console]::IsOutputRedirected -or
        $status.Version -ne '1.3.0-rc.3' -or -not $status.NpxLookup.Active -or
        -not $status.NpmProfileCooperative -or (Test-Path Env:NODE_OPTIONS)) {
        throw 'Expected active rc.3 in an interactive console without NODE_OPTIONS.'
    }
    $registration = $global:MarchSignalNpxRegistration
    $candidate = $global:MarchSignalNpxCandidatePath
    $beforePath = $env:PATH
    $configHash = (Get-FileHash -LiteralPath $status.ConfigPath).Hash
    $profileHash = (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash
    $probe = if ($CancellationAndSecureInput) {
        Join-Path $PSScriptRoot 'PythonCancellationSecureProbe.py'
    } else {
        Join-Path $PSScriptRoot 'PythonInputBoundaryProbe.py'
    }
    $runtimes = @(
        @{ Name='PlatformIO'; Path=(Join-Path $HOME '.platformio\penv\Scripts\python.exe'); Version='3.12.7'; Hash='137C474A645A9471AB3A369084E7CD573CD8B7FF8F81CB85363FFFDF5904106C' },
        @{ Name='CPython312'; Path=(Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312\python.exe'); Version='3.12.7'; Hash='CA60CF785B2314A6D6599ECED15BDF094E6DB171BEC996B97A70B995942C3C37' },
        @{ Name='CPython314'; Path=(Join-Path $env:LOCALAPPDATA 'Programs\Python\Python314\python.exe'); Version='3.14.0'; Hash='467014615A5255ACA450AE88100DD2CAF887DA87657F00E3C2171EC44A685AEC' }
    )
    $resolved = Get-Command python -ErrorAction Stop
    if ($resolved.CommandType -ne 'Application' -or $resolved.Path -ine $runtimes[0].Path) {
        throw 'Primary Python resolution changed; re-inventory before running.'
    }
    foreach ($runtime in $runtimes) {
        $item = Get-Item -LiteralPath $runtime.Path -Force
        if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            $item.VersionInfo.ProductVersion -ne $runtime.Version -or
            (Get-FileHash -LiteralPath $runtime.Path).Hash -cne $runtime.Hash) {
            throw "Audited executable identity changed: $($runtime.Name)"
        }
    }
    foreach ($runtime in $runtimes) {
        Write-Host "=== Python boundary: $($runtime.Name) ==="
        if ($runtime.Name -eq 'PlatformIO') {
            & $runtime.Path -I -S -B $probe --interactive
        } else {
            & $runtime.Path -I -S -B $probe
        }
        if ($LASTEXITCODE -ne 0) { throw "Python boundary diagnostic failed: $($runtime.Name)" }
    }
    $after = MarchSignal status
    $integrity = [pscustomobject]@{
        HandlerUnchanged=[object]::ReferenceEquals($registration,$global:MarchSignalNpxRegistration)
        CandidateUnchanged=($candidate -ceq $global:MarchSignalNpxCandidatePath -and [IO.File]::Exists($candidate))
        CountersUnchanged=($status.NpxLookup.Redirects -eq $after.NpxLookup.Redirects -and $status.NpxLookup.RuntimeIdentityRejections -eq $after.NpxLookup.RuntimeIdentityRejections -and $status.NpxLookup.ChangedFileRejections -eq $after.NpxLookup.ChangedFileRejections)
        Active=$after.NpxLookup.Active
        PathUnchanged=($beforePath -ceq $env:PATH)
        ConfigUnchanged=($configHash -ceq (Get-FileHash -LiteralPath $status.ConfigPath).Hash)
        ProfileUnchanged=($profileHash -ceq (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash)
        NodeOptionsAbsent=(-not (Test-Path Env:NODE_OPTIONS))
        PythonResolutionUnchanged=((Get-Command python -ErrorAction Stop).Path -ceq $resolved.Path)
        ExecutableHashesUnchanged=(@($runtimes | Where-Object { (Get-FileHash -LiteralPath $_.Path).Hash -cne $_.Hash }).Count -eq 0)
        RemainingMonitorRunspaces=@(Get-Runspace | Where-Object { $_.Name -like 'MarchSignal.ReadHost.*' -or $_.Name -like 'MarchSignal.Npm.*' }).Count
    }
    $integrity | ConvertTo-Json
    if (-not (Test-PythonProbeIntegrity $integrity)) {
        throw 'Existing runtime integrity failed.'
    }
    if ($CancellationAndSecureInput) {
        Write-Host 'PASS: Three audited Python launchers; cancellation simulation and secure input diagnostic only.'
    } else {
        Write-Host 'PASS: Three audited Python launchers; synthetic input boundary diagnostic only.'
    }
} finally {
    $global:LASTEXITCODE = $oldExit
}
