# M4-B1 offline diagnostic. Stable MarchSignal stays installed.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('BaselineDecline','Decline','No','Yes')][string]$Case)
$ErrorActionPreference = 'Stop'
if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or [Console]::IsInputRedirected) { throw 'Interactive Windows ConsoleHost required.' }
if ((MarchSignal status).Version -ne '1.2.0') { throw 'Expected installed MarchSignal 1.2.0.' }
$npx = Get-Command npx -CommandType ExternalScript -ErrorAction Stop | Select-Object -First 1
$dir = Split-Path -Parent $npx.Source
$nodeExe = Join-Path $dir 'node.exe'
$root = Join-Path $dir 'node_modules\npm'
if (-not (Test-Path -LiteralPath $nodeExe -PathType Leaf)) { throw 'Node executable not found alongside npx. Do not substitute a custom function.' }
if (-not (Test-Path -LiteralPath (Join-Path $root 'bin\npm-cli.js') -PathType Leaf)) { throw 'npm CLI not found alongside npx.' }
& $nodeExe (Join-Path $PSScriptRoot 'Invoke-NpmPromptProbe.cjs') $root $Case
if ($LASTEXITCODE -ne 0) { throw "Probe $Case did not meet the expected contract; retain the output." }
