# Lifecycle gate before installing rc.3. No profile, config or vendor writes.
$ErrorActionPreference = 'Stop'
if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or [Console]::IsInputRedirected -or [Console]::IsOutputRedirected) {
    throw 'Run in a fresh interactive Windows pwsh -NoProfile -STA process.'
}
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'NpmLauncher.ps1')
. (Join-Path $root 'NpxRouting.ps1')
. (Join-Path $root 'NpxIntegration.ps1')
if (Get-Command Invoke-MarchSignalNpm -ErrorAction Ignore) { throw 'Adapter must not be loaded for this lifecycle gate.' }
$lookup = $ExecutionContext.SessionState.InvokeCommand
if ($lookup.PreCommandLookupAction -or $lookup.PostCommandLookupAction -or $lookup.CommandNotFoundAction) { throw 'Unexpected existing lookup handler.' }
$original = Get-Command npx -ErrorAction Stop
if ($original.CommandType -ne 'ExternalScript') { throw 'Expected native npx external script.' }
$originalHash = (Get-FileHash -LiteralPath $original.Path).Hash
$originalPath = $env:PATH
$oldExit = $global:LASTEXITCODE
$work = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-npx-lifecycle-'+[guid]::NewGuid().ToString('N'))
$global:MarchSignalConfig = @{Enabled=$true;InteractionEnabled=$true;NpxLookupEnabled=$false}
try {
    Update-MarchSignalNpxHook -CandidateDirectory $work
    if ((Get-MarchSignalNpxHookStatus).Active -or [IO.Directory]::Exists($work)) { throw 'Default disabled gate failed.' }
    $global:MarchSignalConfig.NpxLookupEnabled = $true
    $foreign = [System.EventHandler[System.Management.Automation.CommandLookupEventArgs]]{param($sender,$eventArgs)}
    $lookup.PostCommandLookupAction = $foreign
    Update-MarchSignalNpxHook -CandidateDirectory $work
    if ((Get-MarchSignalNpxHookStatus).Reason -ne 'ForeignLookupHandler' -or
        -not [object]::ReferenceEquals($lookup.PostCommandLookupAction,$foreign) -or [IO.Directory]::Exists($work)) { throw 'Foreign handler not preserved.' }
    $lookup.PostCommandLookupAction = $null
    Update-MarchSignalNpxHook -CandidateDirectory $work
    $status = Get-MarchSignalNpxHookStatus
    if (-not $status.Active) { throw "Opt-in registration declined: $($status.Reason)" }
    $first = $global:MarchSignalNpxCandidatePath
    if (-not [IO.File]::Exists($first)) { throw 'Generated candidate missing.' }
    $native = @(npx.ps1 --version)
    $nativeExit = $LASTEXITCODE
    $actual = @(npx --version)
    $actualExit = $LASTEXITCODE
    if ($nativeExit -ne 0 -or $actualExit -ne 0 -or ($native -join [Environment]::NewLine) -cne ($actual -join [Environment]::NewLine) -or
        (Get-MarchSignalNpxHookStatus).Redirects -ne 1 -or (Get-MarchSignalNpxHookStatus).RuntimeIdentityRejections -ne 0) {
        throw 'Opt-in native fallback differs.'
    }
    if ((Get-Command npx).Path -ine $original.Path) { throw 'Command metadata changed.' }
    Update-MarchSignalNpxHook -CandidateDirectory $work
    $second = $global:MarchSignalNpxCandidatePath
    if (-not (Get-MarchSignalNpxHookStatus).Active -or $first -eq $second -or [IO.File]::Exists($first) -or
        -not [IO.File]::Exists($second) -or @(Get-ChildItem -LiteralPath $work -File).Count -ne 1) { throw 'Reload lifecycle failed.' }
    $global:MarchSignalConfig.InteractionEnabled = $false
    Update-MarchSignalNpxHook -CandidateDirectory $work
    if ((Get-MarchSignalNpxHookStatus).Active -or $lookup.PostCommandLookupAction -or [IO.File]::Exists($second)) { throw 'Interaction disable failed.' }
    $global:MarchSignalConfig.InteractionEnabled = $true
    Update-MarchSignalNpxHook -CandidateDirectory $work
    if (-not (Get-MarchSignalNpxHookStatus).Active) { throw 'Re-enable failed.' }
    $third = $global:MarchSignalNpxCandidatePath
    $lookup.PostCommandLookupAction = $foreign
    $global:MarchSignalConfig.NpxLookupEnabled = $false
    Update-MarchSignalNpxHook -CandidateDirectory $work
    if ((Get-MarchSignalNpxHookStatus).Active -or
        -not [object]::ReferenceEquals($lookup.PostCommandLookupAction,$foreign) -or [IO.File]::Exists($third)) { throw 'Foreign replacement cleanup failed.' }
    $lookup.PostCommandLookupAction = $null
    if ((Get-Command npx).Path -ine $original.Path -or (Get-FileHash -LiteralPath $original.Path).Hash -cne $originalHash -or
        $env:PATH -cne $originalPath -or @(Get-ChildItem -LiteralPath $work -File).Count -ne 0) { throw 'Native restoration failed.' }
    Write-Host 'PASS: Default-off, foreign refusal, opt-in, native fallback and metadata, reload, disable, re-enable, foreign replacement preservation and cleanup.'
} finally {
    Stop-MarchSignalNpxHook
    if ([object]::ReferenceEquals($lookup.PostCommandLookupAction,$foreign)) { $lookup.PostCommandLookupAction = $null }
    if ([IO.Directory]::Exists($work)) { Remove-Item -LiteralPath $work -Recurse -Force }
    $global:LASTEXITCODE = $oldExit
}
