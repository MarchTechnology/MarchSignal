# Session-lifetime opt-in npx integration. No profile, PATH, alias or vendor edits.
function global:Get-MarchSignalNpxHookStatus {
    $registration = $global:MarchSignalNpxRegistration
    $owned = $null -ne $registration -and [object]::ReferenceEquals(
        $registration.Lookup.PostCommandLookupAction,$registration.Handler)
    [pscustomobject]@{
        Active = [bool]$owned
        Reason = if ($owned) {'Registered'} elseif ($null -ne $registration) {'OwnershipLost'} elseif ($global:MarchSignalNpxHookReason) {$global:MarchSignalNpxHookReason} else {'NotInitialized'}
        Redirects = if ($owned) {$registration.State.Redirects} else {0}
        RuntimeIdentityRejections = if ($owned) {$registration.State.RejectedRuntimeIdentity} else {0}
        ChangedFileRejections = if ($owned) {$registration.State.RejectedChangedFiles} else {0}
    }
}

function global:Stop-MarchSignalNpxHook {
    $registration = $global:MarchSignalNpxRegistration
    if ($null -ne $registration) {
        $null = Stop-MarchSignalNpxLookupCandidate -Registration $registration
        $global:MarchSignalNpxRegistration = $null
    }
    # Only delete the unique file created by this session; no recursive deletion.
    $path = $global:MarchSignalNpxCandidatePath
    if ($path) {
        try { [IO.File]::Delete($path); $global:MarchSignalNpxCandidatePath = $null }
        catch { Write-Verbose 'MarchSignal npx candidate cleanup deferred.' }
    }
    $global:MarchSignalNpxHookReason = 'Disabled'
}

function global:Clear-MarchSignalStaleNpxCandidates {
    param([string]$Directory)
    foreach ($path in [IO.Directory]::EnumerateFiles($Directory,'npx-*.ps1')) {
        $name = [IO.Path]::GetFileName($path)
        if ($name -cnotmatch '^npx-([0-9]+)-([0-9]+)-[0-9a-f]{32}\.ps1$') { continue }
        $ownerId = 0
        $ownerTicks = 0L
        if (-not [int]::TryParse($Matches[1],[ref]$ownerId) -or
            -not [long]::TryParse($Matches[2],[ref]$ownerTicks)) { continue }
        $stale = $false
        $owner = $null
        try {
            $owner = [Diagnostics.Process]::GetProcessById($ownerId)
            $stale = $owner.StartTime.ToUniversalTime().Ticks -ne $ownerTicks
        } catch [ArgumentException] { $stale = $true }
        catch { continue }
        finally { if ($null -ne $owner) { $owner.Dispose() } }
        if ($stale) { try { [IO.File]::Delete($path) } catch {} }
    }
}

function global:Update-MarchSignalNpxHook {
    param([string]$CandidateDirectory = (Join-Path $env:LOCALAPPDATA 'MarchSignal\npx-candidates'))
    $oldExit = $global:LASTEXITCODE
    try {
        Stop-MarchSignalNpxHook
        if (-not $global:MarchSignalConfig.Enabled -or -not $global:MarchSignalConfig.InteractionEnabled -or
            -not $global:MarchSignalConfig.NpxLookupEnabled) { return }
        if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or
            [Console]::IsInputRedirected -or [Console]::IsOutputRedirected) {
            $global:MarchSignalNpxHookReason = 'UnsupportedHost'
            return
        }
        $lookup = $ExecutionContext.SessionState.InvokeCommand
        if ($null -ne $lookup.PreCommandLookupAction -or $null -ne $lookup.PostCommandLookupAction -or
            $null -ne $lookup.CommandNotFoundAction) {
            $global:MarchSignalNpxHookReason = 'ForeignLookupHandler'
            return
        }
        $original = Get-Command npx -ErrorAction Stop
        if ($original.CommandType -ne 'ExternalScript' -or [IO.Path]::GetFileName($original.Path) -ine 'npx.ps1') {
            $global:MarchSignalNpxHookReason = 'UnsupportedCommand'
            return
        }
        # Only the audited FNM multishell path is eligible in this candidate.
        $root = [IO.Path]::GetDirectoryName($original.Path)
        if ([string]::IsNullOrWhiteSpace($env:FNM_MULTISHELL_PATH) -or
            $root -ine [IO.Path]::GetFullPath($env:FNM_MULTISHELL_PATH)) {
            $global:MarchSignalNpxHookReason = 'UnsupportedRoot'
            return
        }
        $meta = Get-Content -LiteralPath (Join-Path $root 'node_modules\npm\package.json') -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($meta.name -ne 'npm' -or $meta.version -ne '11.19.0') {
            $global:MarchSignalNpxHookReason = 'UnsupportedNpm'
            return
        }
        $directory = [IO.Directory]::CreateDirectory($CandidateDirectory)
        if ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Candidate directory is a reparse point.' }
        Clear-MarchSignalStaleNpxCandidates -Directory $directory.FullName
        $process = [Diagnostics.Process]::GetCurrentProcess()
        try { $ticks = $process.StartTime.ToUniversalTime().Ticks } finally { $process.Dispose() }
        $path = Join-Path $directory.FullName ('npx-{0}-{1}-{2}.ps1' -f $PID,$ticks,[guid]::NewGuid().ToString('N'))
        $global:MarchSignalNpxCandidatePath = $path
        New-MarchSignalNpxRuntimeCandidate -ShimPath $original.Path -Destination $path
        $candidate = Get-Command -Name $path -CommandType ExternalScript -ErrorAction Stop
        $global:MarchSignalNpxRegistration = Start-MarchSignalNpxLookupCandidate -Original $original -Candidate $candidate -RequireRuntimeIdentity
        $global:MarchSignalNpxHookReason = 'Registered'
    } catch {
        Stop-MarchSignalNpxHook
        $global:MarchSignalNpxHookReason = 'RegistrationDeclined'
        Write-Verbose "MarchSignal npx registration declined: $($_.Exception.Message)"
    } finally { $global:LASTEXITCODE = $oldExit }
}
