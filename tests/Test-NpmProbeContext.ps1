# Exercise the same PowerShell writer as the actual launcher with Node's own parser.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$NodeExe)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ProbeEnvironment.ps1')
$dir = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-context-test-' + [guid]::NewGuid().ToString('N'))
$null = [IO.Directory]::CreateDirectory($dir)
try {
    $context = Join-Path $dir 'context.env'
    $sample = 'C:\Probe directory\node_modules\npm'
    $values = @{ MARCHSIGNAL_PROBE_NPM_ROOT = $sample }
    Write-NpmProbeContextFile -Path $context -Values $values
    $check = 'const assert=require("node:assert/strict"); const fs=require("node:fs"); const {parseEnv}=require("node:util"); const p=parseEnv(fs.readFileSync(process.argv[1],"utf8")); assert.equal(p.MARCHSIGNAL_PROBE_NPM_ROOT,process.argv[2]); assert.equal(Object.keys(p).length,1);'
    & $NodeExe -e $check $context $sample
    if ($LASTEXITCODE -ne 0) { throw 'PowerShell context round-trip failed.' }
    $rejected = $false
    try { Write-NpmProbeContextFile -Path $context -Values @{ MARCHSIGNAL_PROBE_NPM_ROOT = "C:\O'Brien\npm" } }
    catch {
        if ($_.Exception.Message -ne 'Unsupported diagnostic context field.') { throw }
        $rejected = $true
    }
    if (-not $rejected) { throw 'Unsupported delimiter was accepted.' }
    Write-Host 'PASS: PowerShell context writer preserves Windows paths through Node dotenv parser and rejects unsupported delimiters.'
} finally {
    Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction Stop
}
