# Process-only diagnostic environment snapshot. Presence is independent of value.
function Get-ProbeEnvironmentSnapshot {
    param([Parameter(Mandatory)][string[]]$Names)
    $snapshot = @{}
    foreach ($name in $Names) {
        if ($name -cnotmatch '^[A-Za-z_][A-Za-z0-9_]*$') { throw 'Invalid environment name.' }
        $path = "Env:$name"
        $exists = Test-Path -LiteralPath $path
        $value = if ($exists) { (Get-Item -LiteralPath $path -ErrorAction Stop).Value } else { $null }
        $snapshot[$name] = @{ Exists = [bool]$exists; Value = $value }
    }
    return $snapshot
}

function Restore-ProbeEnvironment {
    param([Parameter(Mandatory)][hashtable]$Snapshot)
    foreach ($name in $Snapshot.Keys) {
        $path = "Env:$name"
        $record = $Snapshot[$name]
        if ($record.Exists) {
            # PowerShell 7.5+ supports existing empty environment values.
            Set-Item -LiteralPath $path -Value ([string]$record.Value) -ErrorAction Stop
        } elseif (Test-Path -LiteralPath $path) {
            # Explicit deletion; never pass a PowerShell null to a .NET string parameter.
            Remove-Item -LiteralPath $path -ErrorAction Stop
        }
    }
}

function Test-ProbeEnvironmentSnapshot {
    param([Parameter(Mandatory)][hashtable]$Snapshot)
    $actual = Get-ProbeEnvironmentSnapshot -Names @($Snapshot.Keys)
    foreach ($name in $Snapshot.Keys) {
        if ($actual[$name].Exists -ne $Snapshot[$name].Exists) { return $false }
        if ($Snapshot[$name].Exists -and $actual[$name].Value -cne $Snapshot[$name].Value) { return $false }
    }
    return $true
}
