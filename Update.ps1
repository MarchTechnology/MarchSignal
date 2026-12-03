# Explicit, user-initiated update from the checkout used by Install.ps1.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$record = Join-Path $PSScriptRoot 'source-repo.txt'
if (-not (Test-Path -LiteralPath $record -PathType Leaf)) { throw 'No Git checkout recorded. Clone the official repository and run Install.ps1.' }
$repo = (Get-Content -LiteralPath $record -Raw).Trim()
if (-not (Test-Path -LiteralPath (Join-Path $repo '.git'))) { throw 'Recorded Git checkout missing.' }
$git = (Get-Command git.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$remote = & $git -C $repo remote get-url origin
if ($LASTEXITCODE -ne 0 -or $remote -notin 'https://github.com/MarchTechnology/MarchSignal.git','https://github.com/MarchTechnology/MarchSignal','git@github.com:MarchTechnology/MarchSignal.git') { throw 'Unexpected origin; update refused.' }
$branch = & $git -C $repo branch --show-current
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($branch)) { throw 'Detached checkout; update refused.' }
$dirty = @(& $git -C $repo status --porcelain)
if ($LASTEXITCODE -ne 0 -or $dirty.Count) { throw 'Checkout must be clean before updating.' }
# Never switch branches, force a reset, or follow an arbitrary upstream.
& $git -C $repo pull --ff-only origin $branch
if ($LASTEXITCODE -ne 0) { throw 'Git synchronization failed.' }
& (Join-Path $PSHOME 'pwsh.exe') -NoLogo -NoProfile -File (Join-Path $repo 'Install.ps1')
if ($LASTEXITCODE -ne 0) { throw 'Installation failed; see installer output and backup.' }
