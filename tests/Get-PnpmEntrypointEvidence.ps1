# M4-C2-B1: inspect declared cache entrypoints, without executing or modifying them.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$oldExit = $global:LASTEXITCODE
try {
    $status = MarchSignal status
    if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or
        $status.Version -ne '1.3.0-rc.3' -or -not $status.NpxLookup.Active -or
        -not $status.NpmProfileCooperative) { throw 'Expected active installed rc.3.' }
    $registration = $global:MarchSignalNpxRegistration
    $candidate = $global:MarchSignalNpxCandidatePath
    $pathBefore = $env:PATH
    $configHash = (Get-FileHash -LiteralPath $status.ConfigPath).Hash
    $profileHash = (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash
    $cacheHome = if ($env:COREPACK_HOME) { [IO.Path]::GetFullPath($env:COREPACK_HOME) } else { Join-Path $env:LOCALAPPDATA 'node\corepack' }

    function Get-PnpmFileEvidence {
        param([string]$Path)
        if (-not [IO.File]::Exists($Path)) { return }
        $item = Get-Item -LiteralPath $Path -Force
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            return [pscustomobject]@{ Path=$Path; Format='ReparsePoint'; Bytes=$item.Length; Inspected=$false }
        }
        $stream = [IO.File]::OpenRead($Path)
        try {
            $buffer = [byte[]]::new(4096)
            $count = $stream.Read($buffer,0,$buffer.Length)
        } finally { $stream.Dispose() }
        $prefix = [Convert]::ToHexString($buffer,0,[Math]::Min($count,8))
        $head = [Text.Encoding]::UTF8.GetString($buffer,0,$count)
        $format = if ($prefix.StartsWith('4D5A')) { 'MZ executable candidate' }
            elseif ($prefix.StartsWith('7F454C46')) { 'ELF executable' }
            elseif ($prefix -match '^(FEEDFACE|FEEDFACF|CEFAEDFE|CFFAEDFE|CAFEBABE|BEBAFECA)') { 'Mach-O or fat binary candidate' }
            elseif ($prefix.StartsWith('504B0304')) { 'ZIP archive' }
            elseif ($head -match '^\uFEFF?#![^\r\n]*(?:node|bun)(?:\s|$)') { 'JavaScript runtime shebang' }
            elseif ($head -match '^#![^\r\n]*(?:node|bun)(?:\s|$)') { 'JavaScript runtime shebang' }
            elseif ($head -match '^#!') { 'Other shebang script' }
            elseif ($count -eq 0) { 'Empty' }
            elseif ($head.Contains([char]0) -or $head.Contains([char]0xFFFD)) { 'Binary or unknown encoding' }
            else { 'Text candidate' }
        $scan = $format -in 'JavaScript runtime shebang','Other shebang script','Text candidate' -and $item.Length -le 64MB
        $source = if ($scan) { [IO.File]::ReadAllText($Path) } else { '' }
        # Extract only fixed lexical indicators, never source or prompt text.
        [pscustomobject]@{
            Path=$Path; Format=$format; Bytes=$item.Length; SHA256=(Get-FileHash -LiteralPath $Path).Hash
            Inspected=$true; MarkerScan=$scan
            MentionsNode=($source -match '\bnode(?:\.exe)?\b')
            MentionsBun=($source -match '\bbun(?:\.exe)?\b')
            MentionsSpawn=($source -match '\b(?:spawnSync|spawn|execFileSync|execFile)\b')
            MentionsRequire=($source -match '\brequire\s*\(')
            MentionsImport=($source -match '\bimport\b')
            MentionsExe=($source -match '\.exe\b')
            ApproveBuilds=($source -match 'approve-builds')
            Readline=($source -match 'readline')
            Enquirer=($source -match 'enquirer')
            Clack=($source -match '@clack/prompts')
            Confirm=($source -match '\bconfirm\b')
            MultiSelect=($source -match 'multi.?select')
            SelectPrompt=($source -match 'SelectPrompt')
        }
    }

    $packages = foreach ($version in @('12.6.0','12.7.0')) {
        $root = Join-Path $cacheHome "v1\pnpm\$version"
        $manifestPath = Join-Path $root 'package.json'
        $meta = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
        if ($meta.name -ne 'pnpm' -or $meta.version -ne $version) { throw "Unexpected cached package identity: $version" }
        $entries = foreach ($name in @('pnpm','pn','pnpx','pnx')) {
            $relative = $meta.bin[$name]
            # The audited manifest declares single extensionless file names.
            # Refuse unexpected paths instead of following arbitrary references.
            if ($relative -cne $name) { throw "Unexpected declared bin path: $name in $version" }
            $file = Join-Path $root $relative
            if (-not [IO.File]::Exists($file)) { throw "Missing declared bin: $name in $version" }
            Get-PnpmFileEvidence -Path $file
        }
        $children = @(Get-ChildItem -LiteralPath $root -Force | Select-Object -First 100 Name,PSIsContainer,Length)
        $nested = foreach ($relative in @('bin','dist','lib','node_modules')) {
            $dir = Join-Path $root $relative
            if (-not [IO.Directory]::Exists($dir)) { continue }
            $item = Get-Item -LiteralPath $dir -Force
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            [pscustomobject]@{ Directory=$relative; Entries=@(Get-ChildItem -LiteralPath $dir -Force | Select-Object -First 100 Name,PSIsContainer,Length) }
        }
        $dependencyNames = foreach ($section in @('dependencies','optionalDependencies')) {
            if ($meta[$section] -is [System.Collections.IDictionary]) {
                foreach ($name in $meta[$section].Keys) {
                    if ($name -match '^(?:@pnpm/|@clack/|enquirer$|inquirer$|prompts$)') {
                        [pscustomobject]@{ Section=$section; Name=$name }
                    }
                }
            }
        }
        [pscustomobject]@{
            Version=$version; Root=$root; ManifestSHA256=(Get-FileHash -LiteralPath $manifestPath).Hash
            DeclaredEntries=@($entries); RootEntries=$children; NestedEntries=@($nested)
            RelevantDependencyNames=@($dependencyNames)
        }
    }
    $standaloneRoot = Join-Path $env:LOCALAPPDATA 'pnpm'
    $standalone = foreach ($relative in @('','bin','.tools','.tools\pnpm','.tools\pnpm\12.7.0','.tools\pnpm\12.6.0')) {
        $dir = if ($relative) { Join-Path $standaloneRoot $relative } else { $standaloneRoot }
        if (-not [IO.Directory]::Exists($dir)) { continue }
        $item = Get-Item -LiteralPath $dir -Force
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        [pscustomobject]@{ Directory=$dir; Entries=@(Get-ChildItem -LiteralPath $dir -Force | Select-Object -First 100 Name,PSIsContainer,Length) }
    }
    $after = MarchSignal status
    $integrity = [pscustomobject]@{
        HandlerUnchanged=[object]::ReferenceEquals($registration,$global:MarchSignalNpxRegistration)
        CandidateUnchanged=($candidate -ceq $global:MarchSignalNpxCandidatePath -and [IO.File]::Exists($candidate))
        CountersUnchanged=($status.NpxLookup.Redirects -eq $after.NpxLookup.Redirects -and $status.NpxLookup.RuntimeIdentityRejections -eq $after.NpxLookup.RuntimeIdentityRejections -and $status.NpxLookup.ChangedFileRejections -eq $after.NpxLookup.ChangedFileRejections)
        Active=$after.NpxLookup.Active
        PathUnchanged=($pathBefore -ceq $env:PATH)
        ConfigUnchanged=($configHash -ceq (Get-FileHash -LiteralPath $status.ConfigPath).Hash)
        ProfileUnchanged=($profileHash -ceq (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash)
    }
    [pscustomobject]@{ Packages=@($packages); StandaloneDirectories=@($standalone); NodeOptionsPresent=(Test-Path Env:NODE_OPTIONS); Integrity=$integrity } | ConvertTo-Json -Depth 12
    if ($integrity.PSObject.Properties.Value -contains $false) { throw 'Inventory integrity failed.' }
    Write-Host 'PASS: Read-only declared pnpm entrypoint audit; no package manager invoked.'
} finally {
    $global:LASTEXITCODE = $oldExit
}
