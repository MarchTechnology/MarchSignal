# M4-C1 read-only local audit. No package execution, installation, or hook changes.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$oldExit = $global:LASTEXITCODE
try {
    $status = MarchSignal status
    if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or
        $status.Version -ne '1.3.0-rc.3' -or -not $status.NpxLookup.Active -or
        -not $status.NpmProfileCooperative) { throw 'Expected active installed rc.3 in the normal Windows console.' }
    $registration = $global:MarchSignalNpxRegistration
    $candidate = $global:MarchSignalNpxCandidatePath
    $beforePath = $env:PATH
    $beforeConfig = (Get-FileHash -LiteralPath $status.ConfigPath).Hash
    $beforeProfile = (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash

    $directories = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($dir in @($env:FNM_MULTISHELL_PATH,$env:PNPM_HOME,(Join-Path $env:LOCALAPPDATA 'pnpm\bin'))) {
        if ($dir -and [IO.Directory]::Exists($dir)) { $null = $directories.Add($dir) }
    }
    $commands = foreach ($name in @('pnpm','pnpm.ps1','pnpm.cmd','pnpm.exe','pnpx','pnpx.ps1','pnpx.cmd','pnpx.exe')) {
        $rank = 0
        foreach ($command in @(Get-Command -Name $name -All -ErrorAction SilentlyContinue)) {
            $rank++
            $path = $null
            if ($command.CommandType -in 'ExternalScript','Application') {
                $path = $command.Path
                if ($path -and [IO.File]::Exists($path)) {
                    $null = $directories.Add([IO.Path]::GetDirectoryName($path))
                }
            }
            [pscustomobject]@{ Query=$name; Rank=$rank; Name=$command.Name; Type=[string]$command.CommandType; Path=$path }
        }
    }

    $paths = @($commands | Where-Object Path | Select-Object -ExpandProperty Path -Unique)
    $launchers = foreach ($path in $paths) {
        if (-not [IO.File]::Exists($path)) { continue }
        $item = Get-Item -LiteralPath $path
        $source = ''
        if ($item.Length -le 65536 -and $item.Extension -in '.ps1','.cmd','.bat','') {
            $source = [IO.File]::ReadAllText($path)
        }
        [pscustomobject]@{
            Path=$path; Bytes=$item.Length; SHA256=(Get-FileHash -LiteralPath $path).Hash
            ProductVersion=$item.VersionInfo.ProductVersion
            MentionsNode=($source -match 'node(?:\.exe)?')
            MentionsPnpmCjs=($source -match 'pnpm\.cjs')
            MentionsPnpmExe=($source -match 'pnpm\.exe')
            MentionsCorepack=($source -match 'corepack')
        }
    }

    $roots = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($dir in $directories) {
        foreach ($root in @($dir,(Split-Path -Parent $dir),(Join-Path $dir 'node_modules\pnpm'),(Join-Path $dir 'node_modules\@pnpm\exe'),(Join-Path $dir 'node_modules\corepack'))) {
            if ($root -and [IO.Directory]::Exists($root)) { $null = $roots.Add($root) }
        }
    }
    $packages = foreach ($root in $roots) {
        $manifest = Join-Path $root 'package.json'
        if (-not [IO.File]::Exists($manifest)) { continue }
        $meta = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
        if ($meta.name -notin 'pnpm','@pnpm/exe','corepack') { continue }
        $files = foreach ($relative in @('bin\pnpm.cjs','bin\pnpx.cjs','bin\pnpm.js','dist\pnpm.cjs','dist\pnpm.js','dist\pnpm.mjs','dist\lib\pnpm.cjs','dist\pnpm.exe','pnpm.exe')) {
            $file = Join-Path $root $relative
            if (-not [IO.File]::Exists($file)) { continue }
            $item = Get-Item -LiteralPath $file
            $scan = $item.Extension -in '.js','.cjs','.mjs' -and $item.Length -le 64MB
            $source = if ($scan) { [IO.File]::ReadAllText($file) } else { '' }
            [pscustomobject]@{
                RelativePath=$relative; Bytes=$item.Length; SHA256=(Get-FileHash -LiteralPath $file).Hash; MarkerScan=$scan
                ApproveBuilds=($source -match 'approve-builds'); Readline=($source -match 'readline')
                Enquirer=($source -match 'enquirer'); Clack=($source -match '@clack/prompts')
                Confirm=($source -match '\bconfirm\b'); MultiSelect=($source -match 'multi.?select')
            }
        }
        [pscustomobject]@{ Root=$root; Name=$meta.name; Version=$meta.version; Bin=$meta.bin; ManifestSHA256=(Get-FileHash -LiteralPath $manifest).Hash; Files=@($files) }
    }
    $after = MarchSignal status
    $integrity = [pscustomobject]@{
        HandlerUnchanged=[object]::ReferenceEquals($registration,$global:MarchSignalNpxRegistration)
        CandidateUnchanged=($candidate -ceq $global:MarchSignalNpxCandidatePath -and [IO.File]::Exists($candidate))
        RedirectsUnchanged=($status.NpxLookup.Redirects -eq $after.NpxLookup.Redirects)
        Active=$after.NpxLookup.Active
        PathUnchanged=($beforePath -ceq $env:PATH)
        ConfigUnchanged=($beforeConfig -ceq (Get-FileHash -LiteralPath $status.ConfigPath).Hash)
        ProfileUnchanged=($beforeProfile -ceq (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash)
    }
    [pscustomobject]@{
        MarchSignalVersion=$status.Version; PowerShellVersion=[string]$PSVersionTable.PSVersion
        Commands=@($commands); Launchers=@($launchers); PackageCandidates=@($packages)
        NodeOptionsPresent=(Test-Path Env:NODE_OPTIONS); CIEnvironmentPresent=[bool]$env:CI
        Integrity=$integrity
    } | ConvertTo-Json -Depth 10
    if ($integrity.PSObject.Properties.Value -contains $false) { throw 'Inventory integrity failed.' }
    Write-Host 'PASS: Read-only pnpm inventory; no package command invoked.'
} finally {
    $global:LASTEXITCODE = $oldExit
}
