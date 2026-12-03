# M4-C3-A: actual fixed --version dispatch in a private copy of the cached package.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$oldExit = $global:LASTEXITCODE
$work = $null
try {
    $status = MarchSignal status
    if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or
        $status.Version -ne '1.3.0-rc.3' -or -not $status.NpxLookup.Active -or
        -not $status.NpmProfileCooperative -or (Test-Path Env:NODE_OPTIONS)) {
        throw 'Expected active installed rc.3 with no NODE_OPTIONS.'
    }
    $registration = $global:MarchSignalNpxRegistration
    $candidate = $global:MarchSignalNpxCandidatePath
    $beforePath = $env:PATH
    $configHash = (Get-FileHash -LiteralPath $status.ConfigPath).Hash
    $profileHash = (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash
    $nodeExe = Join-Path $env:FNM_MULTISHELL_PATH 'node.exe'
    if ((Get-Item -LiteralPath $nodeExe).VersionInfo.ProductVersion -ne '24.21.0') {
        throw 'Expected audited Node 24.21.0.'
    }
    $core = Join-Path $env:FNM_MULTISHELL_PATH 'node_modules\corepack\dist'
    $entry = Join-Path $core 'pnpm.js'
    $observer = Join-Path $PSScriptRoot 'PnpmVersionSpawnObserver.cjs'
    $cacheHome = if ($env:COREPACK_HOME) { [IO.Path]::GetFullPath($env:COREPACK_HOME) } else { Join-Path $env:LOCALAPPDATA 'node\corepack' }
    $sourceHashes = @{}
    function Assert-FileHash([string]$File, [string]$Expected) {
        $actual = (Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash
        if ($actual -cne $Expected) { throw "Fingerprint mismatch: $File" }
        $sourceHashes[$File] = $actual
    }
    Assert-FileHash $entry 'AB0E1CA4F3F3059571B8FC7A7EFFFE010B719644268EB3B3C6A2A36649B2FA9E'
    Assert-FileHash (Join-Path $core 'lib\corepack.cjs') '030F36035DC0423EBC2E0E229BC5B35AD19A581755C87614E8C0B7D9AD6B2DAB'

    function Invoke-PrivateVersion {
        param([string]$Executable,[string[]]$Arguments,[string]$Directory,
            [string]$Cache,[string]$Target,[string]$Trace)
        $psi = [Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = $Executable
        $psi.WorkingDirectory = $Directory
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        foreach ($arg in $Arguments) { $psi.ArgumentList.Add($arg) }
        foreach ($key in @($psi.Environment.Keys)) {
            if ($key -match '^(COREPACK_|MARCHSIGNAL_PNPM_TEST_|NODE_OPTIONS$|NODE_PATH$)') {
                $null = $psi.Environment.Remove($key)
            }
        }
        $psi.Environment['COREPACK_HOME'] = $Cache
        $psi.Environment['COREPACK_ENABLE_NETWORK'] = '0'
        $psi.Environment['COREPACK_DEFAULT_TO_LATEST'] = '0'
        $psi.Environment['COREPACK_ENABLE_AUTO_PIN'] = '0'
        $psi.Environment['COREPACK_ENV_FILE'] = '0'
        $psi.Environment['npm_config_offline'] = 'true'
        $psi.Environment['PNPM_HOME'] = Join-Path $Directory 'pnpm-home'
        $psi.Environment['npm_config_userconfig'] = Join-Path $Directory 'empty.npmrc'
        $psi.Environment['npm_config_globalconfig'] = Join-Path $Directory 'empty-global.npmrc'
        if ($Trace) {
            $psi.Environment['MARCHSIGNAL_PNPM_TEST_TARGET'] = $Target
            $psi.Environment['MARCHSIGNAL_PNPM_TEST_TRACE'] = $Trace
        }
        $process = [Diagnostics.Process]::new()
        $process.StartInfo = $psi
        try {
            if (-not $process.Start()) { throw 'Private process failed to start.' }
            $stdout = $process.StandardOutput.ReadToEndAsync()
            $stderr = $process.StandardError.ReadToEndAsync()
            if (-not $process.WaitForExit(30000)) {
                $process.Kill($true)
                $process.WaitForExit()
                throw 'Private version probe timed out.'
            }
            $outText = $stdout.GetAwaiter().GetResult().Trim()
            $errText = $stderr.GetAwaiter().GetResult().Trim()
            [pscustomobject]@{ ExitCode=$process.ExitCode; Stdout=$outText; Stderr=$errText }
        } finally { $process.Dispose() }
    }

    $work = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-pnpm-version-' + [guid]::NewGuid().ToString('N'))
    $null = [IO.Directory]::CreateDirectory($work)
    $cache = Join-Path $work 'cache'
    $pnpmCache = Join-Path $cache 'v1\pnpm'
    $null = [IO.Directory]::CreateDirectory($pnpmCache)
    $results = @()
    foreach ($version in @('12.6.0','12.7.0')) {
        $source = Join-Path $cacheHome "v1\pnpm\$version"
        $nativeHash = if ($version -eq '12.7.0') {
            '3E1A5BB3ABA371D4C1BB5BB87F8EF1BD8DEA41E0CD39D4BDDF7C3DFBAAE665CE'
        } else {
            '1A0115E6304227918F20E50516C1479D2C5588676C87FC42C5F6D25DB14D3EC1'
        }
        $manifestHash = if ($version -eq '12.7.0') {
            '9BDC25A9AECA0318030CC4532572938E0B3A6D9D70A6ED8EC04F4E0F26C0C9D6'
        } else {
            '393EAAA5AC525888CFEB3312559BB4AC551167FD0EAB0E27835D78EC1B5E3468'
        }
        $cacheMarkerHash = if ($version -eq '12.7.0') {
            '4214C689DD1A15E3BE54B863B6ED08776C72A3A1F91C174484E756A709CEC43A'
        } else {
            '42FDBE623F4F03F18EBDF89197438959D631EF7AE722679C786D6D75A9C92E7A'
        }
        Assert-FileHash (Join-Path $source '.corepack') $cacheMarkerHash
        Assert-FileHash (Join-Path $source 'package.json') $manifestHash
        Assert-FileHash (Join-Path $source 'pnpm-native.exe') $nativeHash
        Assert-FileHash (Join-Path $source 'bin\pnpm.mjs') 'B6E13402C88A275F5B1EC4FB420DF8763179BBE9F2B87A10911BE44A3622D68D'
        Assert-FileHash (Join-Path $source 'native-binary.mjs') '27C6039EF59196AD19CCA8915C391B0EC34DF2F9A91519717F87C28984787565'
        # Copy the package layout, never mutate the real cache. Refuse links in the fixture source.
        $links = @(Get-ChildItem -LiteralPath $source -Force -Recurse -Attributes ReparsePoint)
        if ($links.Count) { throw 'Unexpected reparse point in cached package.' }
        Copy-Item -LiteralPath $source -Destination $pnpmCache -Recurse
        $copy = Join-Path $pnpmCache $version
        foreach ($file in @($sourceHashes.Keys | Where-Object { $_.StartsWith($source + '\',[StringComparison]::OrdinalIgnoreCase) })) {
            $relative = [IO.Path]::GetRelativePath($source,$file)
            if ((Get-FileHash -LiteralPath (Join-Path $copy $relative)).Hash -cne $sourceHashes[$file]) {
                throw "Copied fixture fingerprint mismatch: $relative"
            }
        }
        $native = Join-Path $copy 'pnpm-native.exe'
        $project = Join-Path $work "project-$version"
        $null = [IO.Directory]::CreateDirectory($project)
        [IO.File]::WriteAllText((Join-Path $project 'package.json'),
            (@{name='marchsignal-version-fixture';private=$true;packageManager="pnpm@$version"} | ConvertTo-Json -Compress))
        $trace = Join-Path $work "trace-$version.jsonl"
        $direct = Invoke-PrivateVersion -Executable $native -Arguments @('--version') -Directory $project -Cache $cache
        $baseline = Invoke-PrivateVersion -Executable $nodeExe -Arguments @($entry,'--version') -Directory $project -Cache $cache
        $observed = Invoke-PrivateVersion -Executable $nodeExe -Arguments @('--require',$observer,$entry,'--version') -Directory $project -Cache $cache -Target $native -Trace $trace
        $events = if ([IO.File]::Exists($trace)) {
            @(Get-Content -LiteralPath $trace | ForEach-Object { ConvertFrom-Json -InputObject $_ })
        } else { @() }
        $eventNames = @($events | ForEach-Object { $_.event })
        $pass = $direct.ExitCode -eq 0 -and $baseline.ExitCode -eq 0 -and $observed.ExitCode -eq 0 -and
            $direct.Stdout -ceq $version -and $baseline.Stdout -ceq $direct.Stdout -and $observed.Stdout -ceq $baseline.Stdout -and
            $observed.Stderr -ceq $baseline.Stderr -and
            ($eventNames -join ',') -ceq 'READY,SPAWN_BEGIN,SPAWN_END' -and
            $events[1].targetMatched -eq $true -and $events[1].versionOnly -eq $true -and
            $events[1].inheritedStdio -eq $true -and $events[2].status -eq 0 -and
            $null -eq $events[2].signal -and $events[2].hasError -eq $false
        $result = [pscustomobject]@{ Version=$version; Direct=$direct; CorepackBaseline=$baseline; CorepackObserved=$observed; Events=@($events); Pass=$pass }
        $result | ConvertTo-Json -Depth 8
        if (-not $pass) { throw "Native dispatch contract failed: $version" }
        $results += $result
    }
    foreach ($file in $sourceHashes.Keys) {
        if ((Get-FileHash -LiteralPath $file).Hash -cne $sourceHashes[$file]) { throw "Original runtime changed: $file" }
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
        NodeOptionsAbsent=(-not (Test-Path Env:NODE_OPTIONS))
        ProbeVariablesAbsent=(@(Get-ChildItem Env: | Where-Object Name -Match '^MARCHSIGNAL_PNPM_TEST_').Count -eq 0)
    }
    $integrity | ConvertTo-Json
    if ($integrity.PSObject.Properties.Value -contains $false) { throw 'Existing runtime integrity failed.' }
    if ($results.Count -ne 2) { throw 'Missing version cases.' }
    Remove-Item -LiteralPath $work -Recurse -Force
    $work = $null
    Write-Host 'PASS: Two isolated pnpm native version dispatch contracts; no prompt detection claimed.'
} finally {
    if ($work -and [IO.Directory]::Exists($work)) { Remove-Item -LiteralPath $work -Recurse -Force }
    $global:LASTEXITCODE = $oldExit
}
