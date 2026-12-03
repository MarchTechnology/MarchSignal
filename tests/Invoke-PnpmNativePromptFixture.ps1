# M4-C3-B: native prompt ground truth, manual observation only; no prompt hook.
[CmdletBinding()]
param(
    [switch]$SkipEmptyControl,
    [ValidateRange(30,600)][int]$InteractiveTimeoutSeconds = 300
)
$ErrorActionPreference = 'Stop'
$oldExit = $global:LASTEXITCODE
$work = $null
try {
    $status = MarchSignal status
    if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or
        [Console]::IsInputRedirected -or [Console]::IsOutputRedirected -or
        $status.Version -ne '1.3.0-rc.3' -or -not $status.NpxLookup.Active -or
        -not $status.NpmProfileCooperative -or (Test-Path Env:NODE_OPTIONS)) {
        throw 'Expected active installed rc.3 in interactive console without NODE_OPTIONS.'
    }
    $registration = $global:MarchSignalNpxRegistration
    $candidate = $global:MarchSignalNpxCandidatePath
    $beforePath = $env:PATH
    $configHash = (Get-FileHash -LiteralPath $status.ConfigPath).Hash
    $profileHash = (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash
    $nodeRoot = $env:FNM_MULTISHELL_PATH
    $nodeExe = Join-Path $nodeRoot 'node.exe'
    if ((Get-Item -LiteralPath $nodeExe).VersionInfo.ProductVersion -ne '24.21.0') { throw 'Unexpected Node identity.' }
    $cacheHome = if ($env:COREPACK_HOME) { [IO.Path]::GetFullPath($env:COREPACK_HOME) } else { Join-Path $env:LOCALAPPDATA 'node\corepack' }
    $source = Join-Path $cacheHome 'v1\pnpm\12.7.0'
    $sourceNative = Join-Path $source 'pnpm-native.exe'
    $nativeHash = '3E1A5BB3ABA371D4C1BB5BB87F8EF1BD8DEA41E0CD39D4BDDF7C3DFBAAE665CE'
    $manifestHash = '9BDC25A9AECA0318030CC4532572938E0B3A6D9D70A6ED8EC04F4E0F26C0C9D6'
    if ((Get-FileHash -LiteralPath $sourceNative).Hash -cne $nativeHash -or
        (Get-FileHash -LiteralPath (Join-Path $source 'package.json')).Hash -cne $manifestHash) {
        throw 'Audited pnpm identity changed.'
    }
    if (@(Get-ChildItem -LiteralPath $source -Force -Recurse -Attributes ReparsePoint).Count) {
        throw 'Unexpected link in cached package.'
    }
    $work = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-pnpm-prompt-' + [guid]::NewGuid().ToString('N'))
    $null = [IO.Directory]::CreateDirectory($work)
    $runtime = Join-Path $work 'runtime'
    Copy-Item -LiteralPath $source -Destination $runtime -Recurse
    $native = Join-Path $runtime 'pnpm-native.exe'
    if ((Get-FileHash -LiteralPath $native).Hash -cne $nativeHash) { throw 'Private executable mismatch.' }
    $homeDir = Join-Path $work 'home'
    $appData = Join-Path $homeDir 'AppData\Roaming'
    $localData = Join-Path $homeDir 'AppData\Local'
    $tempDir = Join-Path $work 'tmp'
    foreach ($dir in @($homeDir,$appData,$localData,$tempDir)) { $null = [IO.Directory]::CreateDirectory($dir) }
    $marker = Join-Path $work 'unexpected-build.txt'
    $depName = 'marchsignal-local-build-probe'
    $userConfig = Join-Path $work 'empty.npmrc'
    [IO.File]::WriteAllText($userConfig,'')

    function Invoke-FixtureNative {
        param([string]$Directory,[string[]]$Arguments,[switch]$Interactive,[int]$TimeoutMs=60000)
        $psi = [Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = $native
        $psi.WorkingDirectory = $Directory
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = -not $Interactive
        $psi.RedirectStandardError = -not $Interactive
        $psi.RedirectStandardInput = -not $Interactive
        foreach ($arg in $Arguments) { $psi.ArgumentList.Add($arg) }
        # Child-only allowlist; no inherited CI, auth, or user package-manager configuration.
        $psi.Environment.Clear()
        foreach ($key in @('SystemRoot','WINDIR','SystemDrive','ComSpec','PATHEXT','OS','PROCESSOR_ARCHITECTURE','NUMBER_OF_PROCESSORS')) {
            $value = [Environment]::GetEnvironmentVariable($key,'Process')
            if ($value) { $psi.Environment[$key] = $value }
        }
        $psi.Environment['PATH'] = "$nodeRoot;$env:SystemRoot\System32;$env:SystemRoot"
        $psi.Environment['HOME'] = $homeDir
        $psi.Environment['USERPROFILE'] = $homeDir
        $psi.Environment['APPDATA'] = $appData
        $psi.Environment['LOCALAPPDATA'] = $localData
        $psi.Environment['TEMP'] = $tempDir
        $psi.Environment['TMP'] = $tempDir
        $psi.Environment['PNPM_HOME'] = Join-Path $work 'pnpm-home'
        $psi.Environment['XDG_CONFIG_HOME'] = Join-Path $work 'xdg-config'
        $psi.Environment['XDG_DATA_HOME'] = Join-Path $work 'xdg-data'
        $psi.Environment['XDG_CACHE_HOME'] = Join-Path $work 'xdg-cache'
        $psi.Environment['XDG_STATE_HOME'] = Join-Path $work 'xdg-state'
        $psi.Environment['pnpm_config_state_dir'] = Join-Path $work 'state'
        $psi.Environment['COREPACK_HOME'] = Join-Path $work 'corepack'
        $psi.Environment['COREPACK_ENABLE_NETWORK'] = '0'
        $psi.Environment['npm_config_userconfig'] = $userConfig
        $psi.Environment['npm_config_globalconfig'] = $userConfig
        $psi.Environment['npm_config_offline'] = 'true'
        $psi.Environment['npm_config_registry'] = 'http://127.0.0.1:9/'
        $psi.Environment['MARCHSIGNAL_LOCAL_BUILD_MARKER'] = $marker
        $p = [Diagnostics.Process]::new()
        $p.StartInfo = $psi
        $started = $false
        $timedOut = $false
        $timer = [Diagnostics.Stopwatch]::StartNew()
        try {
            $started = $p.Start()
            if (-not $started) { throw 'Fixture process failed to start.' }
            if (-not $Interactive) {
                $p.StandardInput.Close()
                $outTask = $p.StandardOutput.ReadToEndAsync()
                $errTask = $p.StandardError.ReadToEndAsync()
            }
            if (-not $p.WaitForExit($TimeoutMs)) {
                $p.Kill($true)
                $p.WaitForExit()
                $timedOut = $true
                if (-not $Interactive) { throw 'Noninteractive fixture command timed out.' }
            }
            $stdout = if (-not $Interactive) { $outTask.GetAwaiter().GetResult().Trim() } else { $null }
            $stderr = if (-not $Interactive) { $errTask.GetAwaiter().GetResult().Trim() } else { $null }
            [pscustomobject]@{ Arguments=$Arguments; ExitCode=$p.ExitCode; Stdout=$stdout; Stderr=$stderr; Interactive=[bool]$Interactive; TimedOut=$timedOut; ElapsedMs=$timer.ElapsedMilliseconds }
        } finally {
            if ($started -and -not $p.HasExited) {
                $p.Kill($true)
                $p.WaitForExit()
            }
            $p.Dispose()
        }
    }

    # Synthetic tarball: only possible lifecycle side effect is a private marker.
    $tarRoot = Join-Path $work 'tar-source'
    $dep = Join-Path $tarRoot 'package'
    $null = [IO.Directory]::CreateDirectory($dep)
    $depManifest = @{ name=$depName;version='1.0.0';scripts=@{postinstall='node build.cjs'} }
    [IO.File]::WriteAllText((Join-Path $dep 'package.json'),($depManifest | ConvertTo-Json -Compress))
    [IO.File]::WriteAllText((Join-Path $dep 'build.cjs'),
        "require('node:fs').writeFileSync(process.env.MARCHSIGNAL_LOCAL_BUILD_MARKER, 'unexpected build');")
    $tarPath = Join-Path $work 'fixture.tar'
    $archive = Join-Path $work 'fixture.tgz'
    [System.Formats.Tar.TarFile]::CreateFromDirectory($tarRoot,$tarPath,$false)
    $inputStream = [IO.File]::OpenRead($tarPath)
    try {
        $outputStream = [IO.File]::Create($archive)
        try {
            $gzip = [IO.Compression.GZipStream]::new($outputStream,[IO.Compression.CompressionLevel]::Optimal,$true)
            try { $inputStream.CopyTo($gzip) } finally { $gzip.Dispose() }
        } finally { $outputStream.Dispose() }
    } finally { $inputStream.Dispose() }

    $empty = Join-Path $work 'empty'
    $pending = Join-Path $work 'pending'
    foreach ($dir in @($empty,$pending)) {
        $null = [IO.Directory]::CreateDirectory($dir)
        $meta = @{ name='marchsignal-prompt-fixture';version='1.0.0';private=$true;packageManager='pnpm@12.7.0' }
        if ($dir -eq $pending) { $meta['dependencies'] = @{ 'marchsignal-local-build-probe'='file:../fixture.tgz' } }
        [IO.File]::WriteAllText((Join-Path $dir 'package.json'),($meta | ConvertTo-Json -Compress))
        # Empty allowBuilds approves no dependency. All settings are disposable.
        $yaml = @('packages: []','allowBuilds: {}','strictDepBuilds: false','storeDir: ../store','cacheDir: ../cache','verifyStoreIntegrity: true')
        [IO.File]::WriteAllLines((Join-Path $dir 'pnpm-workspace.yaml'),[string[]]$yaml)
    }
    $version = Invoke-FixtureNative -Directory $empty -Arguments @('--version')
    if ($version.ExitCode -ne 0 -or $version.Stdout -cne '12.7.0') { throw 'Private native version mismatch.' }
    $version | ConvertTo-Json
    if ($SkipEmptyControl) {
        Write-Host 'SKIP: B01 previously accepted; retrying pending fixture only.'
    } else {
        Write-Host '=== B01: Empty control setup ==='
        $emptyInstall = Invoke-FixtureNative -Directory $empty -Arguments @('install','--offline','--no-frozen-lockfile')
        $emptyInstall | ConvertTo-Json
        if ($emptyInstall.ExitCode -ne 0) { throw 'Empty fixture install failed.' }
        Write-Host 'B01: approve-builds with no pending package. Do not type anything.'
        $control = Invoke-FixtureNative -Directory $empty -Arguments @('approve-builds') -Interactive -TimeoutMs 15000
        $control | ConvertTo-Json
        if ($control.TimedOut -or $control.ExitCode -ne 0) { throw 'Empty approval control failed.' }
    }

    Write-Host '=== B02: Prepare blocked local build ==='
    $install = Invoke-FixtureNative -Directory $pending -Arguments @('install','--offline','--no-frozen-lockfile')
    $install | ConvertTo-Json
    if ($install.ExitCode -ne 0 -or [IO.File]::Exists($marker)) { throw 'Fixture install failed or unexpected lifecycle execution.' }
    $ignored = Invoke-FixtureNative -Directory $pending -Arguments @('ignored-builds')
    $ignored | ConvertTo-Json
    if ($ignored.ExitCode -ne 0 -or ($ignored.Stdout + $ignored.Stderr) -notmatch [regex]::Escape($depName)) {
        throw 'Synthetic dependency is not proven pending; interactive case not started.'
    }
    Write-Host 'PASS: Blocked local build candidate verified; no lifecycle script ran.'
    Write-Host '=== B03: Native approval prompt (manual ground truth) ==='
    Write-Host 'Do not select any package. If a picker appears, leave all unchecked and press Enter; decline any further confirmation. Never approve.' -ForegroundColor Yellow
    Write-Host "Click the terminal if necessary and press Enter with no selection. Timeout: $InteractiveTimeoutSeconds seconds. No automatic detection."
    Write-Host 'If a further yes/no question appears, explicitly decline it. Do not use Space or approve any package.'
    $interactive = Invoke-FixtureNative -Directory $pending -Arguments @('approve-builds') -Interactive -TimeoutMs ($InteractiveTimeoutSeconds * 1000)
    $interactive | ConvertTo-Json
    if ($interactive.TimedOut) {
        Write-Warning 'Interactive case timed out; child terminated. Continuing post-run audit, not accepting prompt completion.'
    }
    if ([IO.File]::Exists($marker)) { throw 'Unexpected synthetic build script execution.' }
    $policy = Get-Content -LiteralPath (Join-Path $pending 'pnpm-workspace.yaml') -Raw
    $policy | Out-Host
    # Diagnostic check of the generated fixture only, not a general YAML parser.
    if ($policy -match '(?im)^\s*[^#\r\n]*marchsignal-local-build-probe[^:\r\n]*:\s*true\s*(?:#.*)?$') {
        throw 'Unexpected fixture build approval.'
    }
    if ((Get-FileHash -LiteralPath $sourceNative).Hash -cne $nativeHash -or
        (Get-FileHash -LiteralPath (Join-Path $source 'package.json')).Hash -cne $manifestHash) { throw 'Original native runtime changed.' }
    $after = MarchSignal status
    $integrity = [pscustomobject]@{
        HandlerUnchanged=[object]::ReferenceEquals($registration,$global:MarchSignalNpxRegistration)
        CandidateUnchanged=($candidate -ceq $global:MarchSignalNpxCandidatePath -and [IO.File]::Exists($candidate))
        CountersUnchanged=($status.NpxLookup.Redirects -eq $after.NpxLookup.Redirects -and $status.NpxLookup.RuntimeIdentityRejections -eq $after.NpxLookup.RuntimeIdentityRejections -and $status.NpxLookup.ChangedFileRejections -eq $after.NpxLookup.ChangedFileRejections)
        Active=$after.NpxLookup.Active
        PathUnchanged=($beforePath -ceq $env:PATH)
        ConfigUnchanged=($configHash -ceq (Get-FileHash -LiteralPath $status.ConfigPath).Hash)
        ProfileUnchanged=($profileHash -ceq (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash)
        NodeOptionsAbsent=(-not (Test-Path Env:NODE_OPTIONS))
        SyntheticBuildNotExecuted=(-not [IO.File]::Exists($marker))
    }
    $integrity | ConvertTo-Json
    if ($integrity.PSObject.Properties.Value -contains $false) { throw 'Existing runtime integrity failed.' }
    Remove-Item -LiteralPath $work -Recurse -Force
    if (Test-Path -LiteralPath $work) { throw 'Temporary fixture cleanup failed.' }
    $work = $null
    Write-Host 'PASS: Post-run fixture integrity and cleanup.'
    if ($interactive.TimedOut -or $interactive.ExitCode -ne 0) {
        throw 'Interactive completion not accepted; integrity and cleanup were verified separately.'
    }
    Write-Host 'PASS: Native prompt fixture completed and cleaned up. Manual prompt evidence required; automatic detection not tested.'
} finally {
    if ($work -and [IO.Directory]::Exists($work)) { Remove-Item -LiteralPath $work -Recurse -Force }
    $global:LASTEXITCODE = $oldExit
}
