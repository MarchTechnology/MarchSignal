# No real npm invocation or changes to NODE_OPTIONS. Isolated random names.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ProbeEnvironment.ps1')
$prefix = 'MARCHSIGNAL_ENVTEST_' + [guid]::NewGuid().ToString('N')
$absent = $prefix + '_ABSENT'
$empty = $prefix + '_EMPTY'
$value = $prefix + '_VALUE'
$names = @($absent,$empty,$value)
$initial = Get-ProbeEnvironmentSnapshot -Names $names
try {
    Set-Item -LiteralPath "Env:$empty" -Value ''
    Set-Item -LiteralPath "Env:$value" -Value 'Original value'
    $snapshot = Get-ProbeEnvironmentSnapshot -Names $names
    if ($snapshot[$absent].Exists -or -not $snapshot[$empty].Exists -or
        $snapshot[$empty].Value -cne '' -or -not $snapshot[$value].Exists -or
        $snapshot[$value].Value -cne 'Original value') {
        throw 'Failed to establish absent/empty/nonempty states.'
    }
    foreach ($name in $names) { Set-Item -LiteralPath "Env:$name" -Value 'Temporary value' }
    if (Test-ProbeEnvironmentSnapshot -Snapshot $snapshot) { throw 'Changed state accepted.' }
    Restore-ProbeEnvironment -Snapshot $snapshot
    if (-not (Test-ProbeEnvironmentSnapshot -Snapshot $snapshot)) { throw 'Restoration failed.' }
    if (Test-Path -LiteralPath "Env:$absent") { throw 'Absent variable still present.' }
    if (-not (Test-Path -LiteralPath "Env:$empty")) { throw 'Empty variable removed incorrectly.' }
    # Outer finally may restore again. Must remain idempotent.
    Restore-ProbeEnvironment -Snapshot $snapshot
    if (-not (Test-ProbeEnvironmentSnapshot -Snapshot $snapshot)) { throw 'Repeated restoration failed.' }
    $caught = $false
    try {
        try {
            foreach ($name in $names) { Set-Item -LiteralPath "Env:$name" -Value 'Exception fixture' }
            throw 'Synthetic fixture failure.'
        } finally {
            Restore-ProbeEnvironment -Snapshot $snapshot
        }
    } catch {
        if ($_.Exception.Message -cne 'Synthetic fixture failure.') { throw }
        $caught = $true
    }
    if (-not $caught -or -not (Test-ProbeEnvironmentSnapshot -Snapshot $snapshot)) { throw 'Exception restoration failed.' }
} finally {
    Restore-ProbeEnvironment -Snapshot $initial
}
if (-not (Test-ProbeEnvironmentSnapshot -Snapshot $initial)) { throw 'Final test cleanup failed.' }
Write-Host 'PASS: Environment absence, empty value, nonempty value, exact restoration, idempotence and exception cleanup.'
