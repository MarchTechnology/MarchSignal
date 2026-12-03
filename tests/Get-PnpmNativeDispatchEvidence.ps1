# M4-C2-B2: bounded vendor dispatcher evidence and native PE identity; read-only.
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
    $beforePath = $env:PATH
    $configHash = (Get-FileHash -LiteralPath $status.ConfigPath).Hash
    $profileHash = (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash
    $cacheHome = if ($env:COREPACK_HOME) { [IO.Path]::GetFullPath($env:COREPACK_HOME) } else { Join-Path $env:LOCALAPPDATA 'node\corepack' }
    $root = Join-Path $cacheHome 'v1\pnpm\12.7.0'
    $alternate = Join-Path $cacheHome 'v1\pnpm\12.6.0'
    $expected = @{
        'package.json' = '9BDC25A9AECA0318030CC4532572938E0B3A6D9D70A6ED8EC04F4E0F26C0C9D6'
        'pnpm' = 'E2F8D799B286FCEF90D1DE80D9F34A67CCFF5BE64E11D45473765FB1AF96690E'
        'pnpx' = 'E7B6BCAFBA403F260822535BB70113A73CA5937ED12B4D8ED892821820B0A51D'
    }
    foreach ($relative in $expected.Keys) {
        if ((Get-FileHash -LiteralPath (Join-Path $root $relative)).Hash -cne $expected[$relative]) {
            throw "Audited pnpm 12.7.0 identity changed: $relative"
        }
    }
    if ((Get-FileHash -LiteralPath (Join-Path $alternate 'package.json')).Hash -cne '393EAAA5AC525888CFEB3312559BB4AC551167FD0EAB0E27835D78EC1B5E3468') {
        throw 'Audited alternate manifest changed.'
    }

    function Get-NativeIdentity([string]$Path) {
        $item = Get-Item -LiteralPath $Path -Force
        if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Unexpected native file type: $Path" }
        $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($Path))
        try {
            if ($reader.BaseStream.Length -lt 64 -or $reader.ReadUInt16() -ne 0x5A4D) { throw 'Missing MZ header.' }
            $reader.BaseStream.Position = 60
            $offset = $reader.ReadUInt32()
            if ($offset -lt 64 -or ([long]$offset + 26) -gt $reader.BaseStream.Length) { throw 'Invalid PE header offset.' }
            $reader.BaseStream.Position = $offset
            if ($reader.ReadUInt32() -ne 0x00004550) { throw 'Missing PE signature.' }
            $machine = $reader.ReadUInt16()
            $sections = $reader.ReadUInt16()
            $reader.BaseStream.Position = [long]$offset + 24
            $magic = $reader.ReadUInt16()
            $architecture = switch ($machine) {
                0x8664 { 'x64' }
                0xAA64 { 'ARM64' }
                0x014C { 'x86' }
                default { 'Other' }
            }
            [pscustomobject]@{
                Path=$Path; Bytes=$item.Length; SHA256=(Get-FileHash -LiteralPath $Path).Hash
                Machine=('0x{0:X4}' -f $machine); Architecture=$architecture; Sections=$sections
                OptionalHeaderMagic=('0x{0:X4}' -f $magic)
                ProductVersion=$item.VersionInfo.ProductVersion
                FileVersion=$item.VersionInfo.FileVersion
            }
        } finally { $reader.Dispose() }
    }

    $native = foreach ($version in @('12.6.0','12.7.0')) {
        $binary = Join-Path (Join-Path $cacheHome "v1\pnpm\$version") 'pnpm-native.exe'
        [pscustomobject]@{ Version=$version; Identity=(Get-NativeIdentity $binary) }
    }
    $relativeFiles = @('pnpm','pnpx','bin\pnpm.mjs','bin\pnpx.mjs','native-binary.mjs')
    $dispatchers = foreach ($relative in $relativeFiles) {
        $path = Join-Path $root $relative
        $item = Get-Item -LiteralPath $path -Force
        if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.Length -gt 16384) { throw "Unexpected dispatcher layout: $relative" }
        $lines = [IO.File]::ReadAllLines($path)
        $selected = [Collections.Generic.HashSet[int]]::new()
        # Include bounded context around execution/selection boundaries, not unrelated configuration.
        $pattern = '(?i)native|binary|spawn|exec|process\.argv|process\.env|process\.execPath|import|require|node|bun|dlx|corepack|platform|arch|exit'
        for ($i = 0; $i -lt $lines.Length; $i++) {
            if ($lines[$i] -notmatch $pattern) { continue }
            for ($j = [Math]::Max(0,$i-1); $j -le [Math]::Min($lines.Length-1,$i+1); $j++) {
                $null = $selected.Add($j)
            }
        }
        $evidence = foreach ($i in @($selected | Sort-Object | Select-Object -First 180)) {
            $line = $lines[$i]
            if ($line.Length -gt 360) { $line = $line.Substring(0,360) + ' [truncated]' }
            [pscustomobject]@{ Line=($i+1); Text=$line }
        }
        $other = Join-Path $alternate $relative
        $hash = (Get-FileHash -LiteralPath $path).Hash
        [pscustomobject]@{
            RelativePath=$relative; Bytes=$item.Length; SHA256=$hash; LineCount=$lines.Length
            AlternateSHA256=(Get-FileHash -LiteralPath $other).Hash
            Evidence=@($evidence); EvidenceTruncated=($selected.Count -gt 180)
        }
    }
    $core = Join-Path $env:FNM_MULTISHELL_PATH 'node_modules\corepack\dist\lib\corepack.cjs'
    $coreHash = (Get-FileHash -LiteralPath $core).Hash
    if ($coreHash -cne '030F36035DC0423EBC2E0E229BC5B35AD19A581755C87614E8C0B7D9AD6B2DAB') { throw 'Corepack bundle identity changed.' }
    $coreLines = [IO.File]::ReadAllLines($core)
    $coreEvidence = for ($i = 0; $i -lt $coreLines.Length; $i++) {
        if ($coreLines[$i] -notmatch 'function runVersion|runVersion\(|Module\.runMain|process\.execArgv|process\.argv\s*=|binPath|spawnSync\(|child_process.*spawn') { continue }
        $line = $coreLines[$i]
        if ($line.Length -gt 360) { $line = $line.Substring(0,360) + ' [truncated]' }
        [pscustomobject]@{ Line=($i+1); Text=$line }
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
    }
    [pscustomobject]@{
        NativeFiles=@($native); Dispatchers=@($dispatchers)
        CorepackSHA256=$coreHash; CorepackEvidence=@($coreEvidence | Select-Object -First 100)
        NodeOptionsPresent=(Test-Path Env:NODE_OPTIONS); Integrity=$integrity
    } | ConvertTo-Json -Depth 12
    if ($integrity.PSObject.Properties.Value -contains $false) { throw 'Inventory integrity failed.' }
    Write-Host 'PASS: Read-only pnpm dispatcher and PE identity evidence.'
} finally {
    $global:LASTEXITCODE = $oldExit
}
