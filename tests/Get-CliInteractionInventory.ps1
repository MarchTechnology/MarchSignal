# Read-only local inventory. No package install, global hook, registry access,
# credential/config dump, or changes to the installed MarchSignal runtime.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost') {
    throw 'Run in the ordinary Windows PowerShell console.'
}
$oldExit = $global:LASTEXITCODE
try {
    $status = MarchSignal status
    if ($status.Version -ne '1.2.0') { throw 'Expected installed MarchSignal 1.2.0.' }
    $commands = foreach ($name in 'node','npm','npx','pnpm') {
        $command = Get-Command $name -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $command) {
            [pscustomobject]@{ Name=$name; Found=$false; Type=$null; Version=$null; Source=$null; VersionExitCode=$null }
            continue
        }
        $version = $null
        $exitCode = $null
        # Do not invoke an unknown custom function or alias.
        if ($command.CommandType -in 'Application','ExternalScript') {
            try {
                $global:LASTEXITCODE = 0
                $output = @(& $command.Source --version 2>$null)
                $exitCode = $LASTEXITCODE
                $version = @($output | Where-Object { [string]$_ -match '^v?\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$' } | Select-Object -First 1)[0]
            } catch { $exitCode = -1 }
        }
        [pscustomobject]@{ Name=$name; Found=$true; Type=[string]$command.CommandType; Version=$version; Source=$command.Source; VersionExitCode=$exitCode }
    }
    $roots = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($command in $commands) {
        if ($command.Name -notin 'node','npm','npx' -or $command.Type -notin 'Application','ExternalScript' -or -not $command.Source) { continue }
        $dir = Split-Path -Parent $command.Source
        if ($dir) { $null = $roots.Add((Join-Path $dir 'node_modules\npm')) }
    }
    $npmSources = foreach ($root in $roots) {
        $manifest = Join-Path $root 'package.json'
        if (-not (Test-Path -LiteralPath $manifest -PathType Leaf)) { continue }
        $package = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
        if ($package.name -ne 'npm') { continue }
        $files = foreach ($relative in @(
            'lib\commands\exec.js',
            'lib\commands\init.js',
            'node_modules\libnpmexec\lib\index.js',
            'node_modules\read\dist\commonjs\read.js',
            'node_modules\read\lib\read.js',
            'node_modules\read\lib\read.mjs'
        )) {
            $path = Join-Path $root $relative
            if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
            $source = Get-Content -LiteralPath $path -Raw
            # Emit markers only, not code, prompt text, input or configuration.
            [pscustomobject]@{
                RelativePath=$relative
                SHA256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
                MentionsReadline=($source -match 'readline')
                MentionsReadModule=($source -match '["'']read["'']')
                MentionsQuestion=($source -match '\.question\s*\(')
                MentionsYes=($source -match '\byes\b')
            }
        }
        $deps = foreach ($dep in 'libnpmexec','read','init-package-json') {
            $manifestPath = Join-Path $root "node_modules\$dep\package.json"
            if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
                $meta = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
                [pscustomobject]@{ Name=$dep; Version=$meta.version; Main=$meta.main; Type=$meta.type }
            }
        }
        [pscustomobject]@{ Root=$root; Version=$package.version; Dependencies=@($deps); Files=@($files) }
    }
    [pscustomobject]@{
        MarchSignalVersion=$status.Version
        PowerShellVersion=[string]$PSVersionTable.PSVersion
        Host=$Host.Name
        HostApartment=[Threading.Thread]::CurrentThread.GetApartmentState().ToString()
        InputRedirected=[Console]::IsInputRedirected
        Commands=@($commands)
        NpmSourceCandidates=@($npmSources)
        NodeOptionsPresent=[bool]$env:NODE_OPTIONS
        CIEnvironmentPresent=[bool]$env:CI
    } | ConvertTo-Json -Depth 8
} finally {
    $global:LASTEXITCODE = $oldExit
}
