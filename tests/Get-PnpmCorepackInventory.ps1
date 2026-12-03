# M4-C2-A: bounded read-only Corepack/cache inventory; never invoke a package manager.
[CmdletBinding()]
param([string]$ProjectPath = (Get-Location).Path)
$ErrorActionPreference = 'Stop'
$oldExit = $global:LASTEXITCODE
try {
    $status = MarchSignal status
    if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or
        $status.Version -ne '1.3.0-rc.3' -or -not $status.NpxLookup.Active -or
        -not $status.NpmProfileCooperative) { throw 'Expected active installed rc.3.' }
    $registration = $global:MarchSignalNpxRegistration
    $candidate = $global:MarchSignalNpxCandidatePath
    $beforePath = $env:PATH
    $beforeConfig = (Get-FileHash -LiteralPath $status.ConfigPath).Hash
    $beforeProfile = (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash

    function Get-AuditFile([string]$Path) {
        if (-not [IO.File]::Exists($Path)) { return }
        $item = Get-Item -LiteralPath $Path
        $scan = $item.Extension -in '.js','.cjs','.mjs','.ps1' -and $item.Length -le 64MB
        $source = if ($scan) { [IO.File]::ReadAllText($Path) } else { '' }
        [pscustomobject]@{
            Path=$Path; Bytes=$item.Length; SHA256=(Get-FileHash -LiteralPath $Path).Hash
            ProductVersion=if ($item.Extension -eq '.exe') { $item.VersionInfo.ProductVersion } else { $null }
            MarkerScan=$scan
            ApproveBuilds=($source -match 'approve-builds')
            Readline=($source -match 'readline')
            Enquirer=($source -match 'enquirer')
            Clack=($source -match '@clack/prompts')
            Confirm=($source -match '\bconfirm\b')
            MultiSelect=($source -match 'multi.?select')
            SelectPrompt=($source -match 'SelectPrompt')
        }
    }

    $corepack = Join-Path $env:FNM_MULTISHELL_PATH 'node_modules\corepack'
    $coreMeta = Get-Content -LiteralPath (Join-Path $corepack 'package.json') -Raw | ConvertFrom-Json
    if ($coreMeta.name -ne 'corepack' -or $coreMeta.version -ne '0.36.0') { throw 'Corepack identity changed; re-inventory first.' }
    $coreFiles = foreach ($relative in @('dist\pnpm.js','dist\pnpx.js','dist\lib\corepack.cjs')) {
        Get-AuditFile (Join-Path $corepack $relative)
    }
    $homePath = if ($env:COREPACK_HOME) { [IO.Path]::GetFullPath($env:COREPACK_HOME) } else { Join-Path $env:LOCALAPPDATA 'node\corepack' }
    $cacheRoot = Join-Path $homePath 'v1\pnpm'
    $lkgPath = Join-Path $homePath 'lastKnownGood.json'
    $lkg = $null
    if ([IO.File]::Exists($lkgPath)) {
        $lkg = (Get-Content -LiteralPath $lkgPath -Raw | ConvertFrom-Json).pnpm
        if ($lkg -and $lkg -notmatch '^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$') { $lkg = '<nonstandard reference omitted>' }
    }

    $versions = foreach ($dir in @(Get-ChildItem -LiteralPath $cacheRoot -Directory -ErrorAction SilentlyContinue)) {
        if ($dir.Name -notmatch '^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$') { continue }
        $root = $dir.FullName
        $metaPath = Join-Path $root 'package.json'
        $meta = if ([IO.File]::Exists($metaPath)) { Get-Content -LiteralPath $metaPath -Raw | ConvertFrom-Json } else { $null }
        $files = foreach ($relative in @('package.json','.corepack','bin\pnpm.cjs','bin\pnpx.cjs','bin\pnpm.js','bin\pnpx.js','dist\pnpm.cjs','dist\pnpm.js','dist\pnpm.mjs','dist\pnpm.exe','pnpm.exe')) {
            Get-AuditFile (Join-Path $root $relative)
        }
        [pscustomobject]@{ Root=$root; DirectoryVersion=$dir.Name; PackageName=$meta.name; PackageVersion=$meta.version; Bin=$meta.bin; Files=@($files) }
    }
    # Inspect only package-manager spec fields; never print project configuration or .env contents.
    $project = Get-Item -LiteralPath $ProjectPath
    if (-not $project.PSIsContainer) { throw 'ProjectPath must be a directory.' }
    $ancestors = while ($null -ne $project) {
        $manifest = Join-Path $project.FullName 'package.json'
        $meta = if ([IO.File]::Exists($manifest)) { Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json } else { $null }
        if ($null -ne $meta -or [IO.File]::Exists((Join-Path $project.FullName '.corepack.env'))) {
            $spec = $meta.packageManager
            if ($spec -and $spec -notmatch '^(pnpm|npm|yarn)@\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$') { $spec = '<nonstandard reference omitted>' }
            $devName = $meta.devEngines.packageManager.name
            $devVersion = $meta.devEngines.packageManager.version
            if ($devName -and $devName -notin 'pnpm','npm','yarn') { $devName = '<other>' }
            if ($devVersion -and $devVersion -notmatch '^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$') { $devVersion = '<range or nonstandard reference omitted>' }
            [pscustomobject]@{ Directory=$project.FullName; PackageManager=$spec; DevManager=$devName; DevVersion=$devVersion; CorepackEnvPresent=[IO.File]::Exists((Join-Path $project.FullName '.corepack.env')) }
        }
        $project = $project.Parent
    }
    $standalone = foreach ($relative in @('pnpm.exe','bin\pnpm.exe','pnpm.ps1','bin\pnpm.ps1')) {
        Get-AuditFile (Join-Path (Join-Path $env:LOCALAPPDATA 'pnpm') $relative)
    }
    $after = MarchSignal status
    $integrity = [pscustomobject]@{
        HandlerUnchanged=[object]::ReferenceEquals($registration,$global:MarchSignalNpxRegistration)
        CandidateUnchanged=($candidate -ceq $global:MarchSignalNpxCandidatePath -and [IO.File]::Exists($candidate))
        CountersUnchanged=($status.NpxLookup.Redirects -eq $after.NpxLookup.Redirects -and $status.NpxLookup.RuntimeIdentityRejections -eq $after.NpxLookup.RuntimeIdentityRejections -and $status.NpxLookup.ChangedFileRejections -eq $after.NpxLookup.ChangedFileRejections)
        Active=$after.NpxLookup.Active
        PathUnchanged=($beforePath -ceq $env:PATH)
        ConfigUnchanged=($beforeConfig -ceq (Get-FileHash -LiteralPath $status.ConfigPath).Hash)
        ProfileUnchanged=($beforeProfile -ceq (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash)
    }
    [pscustomobject]@{
        CorepackVersion=$coreMeta.version; CorepackFiles=@($coreFiles)
        CacheHome=$homePath; CacheRootExists=[IO.Directory]::Exists($cacheRoot)
        LastKnownGoodPnpm=$lkg; CachedPnpmVersions=@($versions)
        ProjectCandidates=@($ancestors); StandaloneFiles=@($standalone)
        CustomCorepackEnvFilePresent=[bool]$env:COREPACK_ENV_FILE
        NodeOptionsPresent=(Test-Path Env:NODE_OPTIONS)
        Integrity=$integrity
    } | ConvertTo-Json -Depth 12
    if ($integrity.PSObject.Properties.Value -contains $false) { throw 'Inventory integrity failed.' }
    Write-Host 'PASS: Read-only Corepack cache inventory; no package manager invoked.'
} finally {
    $global:LASTEXITCODE = $oldExit
}
