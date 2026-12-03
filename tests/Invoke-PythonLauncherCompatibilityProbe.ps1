# M4-D2-D1: compare fixed direct vs runpy bootstrap scripts under ordinary site startup.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$oldExit = $global:LASTEXITCODE
$work = $null
try {
    $status = MarchSignal status
    if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or
        $status.Version -ne '1.3.0-rc.3' -or -not $status.NpxLookup.Active -or
        -not $status.NpmProfileCooperative -or (Test-Path Env:NODE_OPTIONS) -or
        $global:MarchSignalScopedMonitorActive) {
        throw 'Expected active rc.3 with no scoped interaction.'
    }
    $registration = $global:MarchSignalNpxRegistration
    $candidate = $global:MarchSignalNpxCandidatePath
    $beforePath = $env:PATH
    $configHash = (Get-FileHash -LiteralPath $status.ConfigPath).Hash
    $profileHash = (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash
    $runtimes = @(
        @{ Name='PlatformIO'; Path=(Join-Path $HOME '.platformio\penv\Scripts\python.exe'); Version='3.12.7'; Hash='137C474A645A9471AB3A369084E7CD573CD8B7FF8F81CB85363FFFDF5904106C' },
        @{ Name='CPython312'; Path=(Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312\python.exe'); Version='3.12.7'; Hash='CA60CF785B2314A6D6599ECED15BDF094E6DB171BEC996B97A70B995942C3C37' },
        @{ Name='CPython314'; Path=(Join-Path $env:LOCALAPPDATA 'Programs\Python\Python314\python.exe'); Version='3.14.0'; Hash='467014615A5255ACA450AE88100DD2CAF887DA87657F00E3C2171EC44A685AEC' }
    )
    $resolved = Get-Command python -ErrorAction Stop
    if ($resolved.CommandType -ne 'Application' -or $resolved.Path -ine $runtimes[0].Path) { throw 'Primary Python changed.' }
    foreach ($runtime in $runtimes) {
        $item = Get-Item -LiteralPath $runtime.Path -Force
        if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            $item.VersionInfo.ProductVersion -ne $runtime.Version -or
            (Get-FileHash -LiteralPath $runtime.Path).Hash -cne $runtime.Hash) {
            throw "Audited executable identity changed: $($runtime.Name)"
        }
    }
    $environmentNames = @('PYTHONPATH','PYTHONHOME','PYTHONSTARTUP','PYTHONSAFEPATH','PYTHONNOUSERSITE','PYTHONUTF8','PYTHONIOENCODING','VIRTUAL_ENV','CONDA_PREFIX')
    $envBefore = @{}
    foreach ($name in $environmentNames) {
        $envBefore[$name] = [Environment]::GetEnvironmentVariable($name,'Process')
    }
    $work = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal launcher ' + [guid]::NewGuid().ToString('N'))
    $null = [IO.Directory]::CreateDirectory($work)
    $scripts = Join-Path $work 'fixture scripts'
    $cwd = Join-Path $work 'working directory'
    $null = [IO.Directory]::CreateDirectory($scripts)
    $null = [IO.Directory]::CreateDirectory($cwd)
    foreach ($name in @('PythonLauncherPayload.py','PythonLauncherBootstrap.py')) {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $scripts
    }
    $payload = Join-Path $scripts 'PythonLauncherPayload.py'
    $bootstrap = Join-Path $scripts 'PythonLauncherBootstrap.py'
    [string[]]$syntheticArgs = @('', 'two words', 'literal"quote', 'tail slash\', 'space and slash\', '--flag', ('unicode-' + [char]0x03A9))
    function Invoke-LauncherFixture {
        param([string]$Exe,[string]$Script,[string]$Case)
        $psi = [Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = $Exe
        $psi.WorkingDirectory = $cwd
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        # -B only: retain ordinary site/venv startup; no global env changes.
        foreach ($arg in @('-B',$Script,$Case) + $syntheticArgs) { $psi.ArgumentList.Add($arg) }
        $p = [Diagnostics.Process]::new()
        $p.StartInfo = $psi
        $started = $false
        try {
            $started = $p.Start()
            if (-not $started) { throw 'Fixture process did not start.' }
            $stdoutTask = $p.StandardOutput.ReadToEndAsync()
            $stderrTask = $p.StandardError.ReadToEndAsync()
            if ($Case -eq 'Input') { $p.StandardInput.WriteLine('marchsignal-test') }
            $p.StandardInput.Close()
            if (-not $p.WaitForExit(30000)) { throw 'Fixture process timed out.' }
            if (-not $stdoutTask.Wait(5000) -or -not $stderrTask.Wait(5000)) { throw 'Fixture output drain timed out.' }
            $stdout = $stdoutTask.GetAwaiter().GetResult()
            $stderr = $stderrTask.GetAwaiter().GetResult()
            $data = ConvertFrom-Json -InputObject $stdout -AsHashtable -Depth 12
            [pscustomobject]@{ ExitCode=$p.ExitCode; Stderr=$stderr; Data=$data }
        } finally {
            try {
                if ($started -and -not $p.HasExited) { $p.Kill($true); $p.WaitForExit() }
            } finally { $p.Dispose() }
        }
    }
    $rows = [Collections.Generic.List[object]]::new()
    foreach ($runtime in $runtimes) {
        foreach ($case in @('Control','Input','Eof','Exit7')) {
            $direct = Invoke-LauncherFixture -Exe $runtime.Path -Script $payload -Case $case
            $wrapped = Invoke-LauncherFixture -Exe $runtime.Path -Script $bootstrap -Case $case
            $d = $direct.Data.Contract
            $w = $wrapped.Data.Contract
            $expectedExit = if ($case -eq 'Exit7') { 7 } else { 0 }
            $expectedError = if ($case -eq 'Exit7') { 'synthetic stderr' } else { '' }
            $expectedOutcome = switch ($case) { Input {'MATCH'} Eof {'EOFError'} default {'NO_INPUT'} }
            [string[]]$expectedArgv = @($payload,$case) + $syntheticArgs
            $argsMatch = $d.Argv.Count -eq $expectedArgv.Count
            if ($argsMatch) {
                for ($i=0; $i -lt $expectedArgv.Count; $i++) {
                    if ($d.Argv[$i] -cne $expectedArgv[$i]) { $argsMatch = $false; break }
                }
            }
            $contractMatch = (($d | ConvertTo-Json -Depth 12 -Compress) -ceq ($w | ConvertTo-Json -Depth 12 -Compress))
            $pass = ($argsMatch -and $contractMatch -and $d.Case -ceq $case -and
                $d.Version -ceq $runtime.Version -and $d.Outcome -ceq $expectedOutcome -and
                $d.Cwd -ieq $cwd -and $d.Name -ceq '__main__' -and $d.File -ieq $payload -and
                $d.SiteLoaded -and -not $d.Flags.Isolated -and -not $d.Flags.NoSite -and $d.Flags.NoBytecode -and
                $d.TTY.Count -eq 3 -and -not ($d.TTY -contains $true) -and
                $direct.ExitCode -eq $expectedExit -and $wrapped.ExitCode -eq $expectedExit -and
                $direct.Stderr.TrimEnd() -ceq $expectedError -and $wrapped.Stderr -ceq $direct.Stderr)
            $row = [pscustomobject]@{
                Runtime=$runtime.Name; Case=$case; ArgsMatch=$argsMatch; ContractMatch=$contractMatch
                DirectExit=$direct.ExitCode; BootstrapExit=$wrapped.ExitCode; StderrMatch=($direct.Stderr -ceq $wrapped.Stderr)
                Direct=$direct.Data; Bootstrap=$wrapped.Data
                ExecutionMetadataMatch=(($direct.Data.ExecutionMetadata | ConvertTo-Json -Compress) -ceq ($wrapped.Data.ExecutionMetadata | ConvertTo-Json -Compress))
                Pass=$pass
            }
            $rows.Add($row)
            $row | ConvertTo-Json -Depth 12
        }
    }
    Remove-Item -LiteralPath $work -Recurse -Force
    $removed = -not (Test-Path -LiteralPath $work)
    if ($removed) { $work = $null }
    $after = MarchSignal status
    $envUnchanged = $true
    foreach ($name in $environmentNames) {
        if ($envBefore[$name] -cne [Environment]::GetEnvironmentVariable($name,'Process')) { $envUnchanged=$false }
    }
    $integrity = [pscustomobject]@{
        HandlerUnchanged=[object]::ReferenceEquals($registration,$global:MarchSignalNpxRegistration)
        CandidateUnchanged=($candidate -ceq $global:MarchSignalNpxCandidatePath -and [IO.File]::Exists($candidate))
        CountersUnchanged=($status.NpxLookup.Redirects -eq $after.NpxLookup.Redirects -and $status.NpxLookup.RuntimeIdentityRejections -eq $after.NpxLookup.RuntimeIdentityRejections -and $status.NpxLookup.ChangedFileRejections -eq $after.NpxLookup.ChangedFileRejections)
        Active=$after.NpxLookup.Active
        PathUnchanged=($beforePath -ceq $env:PATH)
        ConfigUnchanged=($configHash -ceq (Get-FileHash -LiteralPath $status.ConfigPath).Hash)
        ProfileUnchanged=($profileHash -ceq (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash)
        NodeOptionsAbsent=(-not (Test-Path Env:NODE_OPTIONS))
        PythonResolutionUnchanged=((Get-Command python -ErrorAction Stop).Path -ceq $resolved.Path)
        ExecutableHashesUnchanged=(@($runtimes | Where-Object { (Get-FileHash -LiteralPath $_.Path).Hash -cne $_.Hash }).Count -eq 0)
        PythonEnvironmentUnchanged=$envUnchanged
        TemporaryDirectoryRemoved=$removed
    }
    $remaining = @(Get-Runspace | Where-Object { $_.Name -like 'MarchSignal.ReadHost.*' -or $_.Name -like 'MarchSignal.Npm.*' -or $_.Name -like 'MarchSignal.PythonTest.*' }).Count
    $passed = @($rows.ToArray() | Where-Object Pass).Count
    $metadataDifferences = @($rows.ToArray() | Where-Object { -not $_.ExecutionMetadataMatch }).Count
    [pscustomobject]@{
        Pairs=$rows.Count; PassedPairs=$passed; NativeInvocations=($rows.Count*2)
        ExecutionMetadataDifferences=$metadataDifferences; Integrity=$integrity; RemainingMonitorRunspaces=$remaining
    } | ConvertTo-Json -Depth 5
    if ($rows.Count -ne 12 -or $passed -ne 12 -or $integrity.PSObject.Properties.Value -contains $false -or $remaining -ne 0) {
        throw 'Fixed launcher contract not accepted.'
    }
    Write-Host 'PASS: Fixed-script launcher contract; metadata differences are not transparent compatibility.'
} finally {
    if ($work -and [IO.Directory]::Exists($work)) { Remove-Item -LiteralPath $work -Recurse -Force }
    $global:LASTEXITCODE = $oldExit
}
