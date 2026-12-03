# Disposable Windows no-profile diagnostic. No installed runtime or vendor writes.
[CmdletBinding()]
param([string]$ExpectedVersion='24.21.0',[string]$AlternateVersion='24.20.0')
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$false
if (-not $IsWindows -or (Get-Command Invoke-MarchSignalNpm -ErrorAction Ignore)) { throw 'Run in a disposable Windows no-profile process.' }
. (Join-Path $PSScriptRoot 'NpxLookupCandidate.ps1')
. (Join-Path $PSScriptRoot 'NpxInvocationGuard.ps1')
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'NpmLauncher.ps1')
. (Join-Path $PSScriptRoot 'NpxRuntimeCandidate.ps1')
$lookup=$ExecutionContext.SessionState.InvokeCommand
if ($lookup.PreCommandLookupAction -or $lookup.PostCommandLookupAction -or $lookup.CommandNotFoundAction) { throw 'Unexpected lookup handlers.' }
$fnm=(Get-Command fnm.exe -CommandType Application -ErrorAction Stop).Path
$parentRoot=$env:FNM_MULTISHELL_PATH
if ([string]::IsNullOrWhiteSpace($parentRoot)) { throw 'Expected inherited FNM multishell.' }
$parentRoot=[IO.Path]::GetFullPath($parentRoot)
$parentNode=Join-Path $parentRoot 'node.exe'
$parentVersion=(& $parentNode --version)
if ($LASTEXITCODE -ne 0 -or $parentVersion -cne "v$ExpectedVersion") { throw 'Unexpected inherited Node version.' }
$parentHash=(Get-FileHash -LiteralPath (Join-Path $parentRoot 'npx.ps1') -Algorithm SHA256).Hash
$work=Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-npx-preflight-'+[guid]::NewGuid().ToString('N'))
$oldPath=$env:PATH
$registration=$null
function Select-TestNode([string]$Version) {
    if ([string]::IsNullOrWhiteSpace($env:FNM_MULTISHELL_PATH) -or
        [IO.Path]::GetFullPath($env:FNM_MULTISHELL_PATH) -ine $childRoot -or
        $childRoot -ieq $parentRoot) { throw 'FNM child isolation lost before switch.' }
    & $fnm use $Version | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "FNM use failed: $Version" }
    $actual=(& (Join-Path $env:FNM_MULTISHELL_PATH 'node.exe') --version)
    if ($LASTEXITCODE -ne 0 -or $actual -cne "v$Version") { throw "Unexpected Node: $actual" }
    $command=Get-Command npx -ErrorAction Stop
    if ($command.CommandType -ne 'ExternalScript' -or $command.Path -ine (Join-Path $env:FNM_MULTISHELL_PATH 'npx.ps1')) { throw 'Isolated npx not selected.' }
    if ((& $parentNode --version) -cne $parentVersion -or
        (Get-FileHash -LiteralPath (Join-Path $parentRoot 'npx.ps1') -Algorithm SHA256).Hash -cne $parentHash) { throw 'Parent FNM root changed.' }
    $command
}
function Get-VersionSample([string]$Stage,[string]$Expected) {
    $selected=Get-Command npx -ErrorAction Stop
    $native=@(& $selected.Path --version)
    $nativeExit=$LASTEXITCODE
    $before=$registration.State.Redirects
    $rejectedBefore=$registration.State.RejectedRuntimeIdentity
    $actual=@(npx --version)
    $actualExit=$LASTEXITCODE
    [pscustomobject]@{
        Stage=$Stage;Node=(& (Join-Path $env:FNM_MULTISHELL_PATH 'node.exe') --version)
        ExpectedNode="v$Expected";ShimPath=$selected.Path
        ShimHash=(Get-FileHash -LiteralPath $selected.Path -Algorithm SHA256).Hash
        NativeOutput=$native;ActualOutput=$actual;NativeExit=$nativeExit;ActualExit=$actualExit
        Redirects=($registration.State.Redirects-$before)
        RuntimeIdentityRejections=($registration.State.RejectedRuntimeIdentity-$rejectedBefore)
        SameOutput=($nativeExit -eq $actualExit -and ($native -join [Environment]::NewLine) -ceq ($actual -join [Environment]::NewLine))
    }
}
function Get-FallbackSample([string]$Stage) {
    $flag='--version'
    $dynamic=@(npx $flag);$dynamicExit=$LASTEXITCODE
    $pipeline=@('fixture' | npx --version);$pipelineExit=$LASTEXITCODE
    $output=Join-Path $work "$Stage.txt"
    npx --version > $output
    $redirectExit=$LASTEXITCODE
    [pscustomobject]@{
        Stage=$Stage; Dynamic=$dynamic; DynamicExit=$dynamicExit
        Pipeline=$pipeline;PipelineExit=$pipelineExit
        Redirect=@(Get-Content -LiteralPath $output);RedirectExit=$redirectExit
    }
}
try {
    $null=[IO.Directory]::CreateDirectory($work)
    # Remove inherited multishell PATH entry before asking fnm to allocate a new one.
    $env:PATH=($oldPath.Split([IO.Path]::PathSeparator) | Where-Object {
        $_.TrimEnd('\') -ine $parentRoot.TrimEnd('\')
    }) -join [IO.Path]::PathSeparator
    # PowerShell 7.5+ can bind $null to an empty string in the .NET setter.
    # fnm's clap option requires absence, not an empty environment value.
    Remove-Item -LiteralPath Env:FNM_MULTISHELL_PATH -ErrorAction Stop
    if (Test-Path -LiteralPath Env:FNM_MULTISHELL_PATH) {
        throw 'Inherited FNM multishell variable was not removed.'
    }
    Write-Host 'PASS: Inherited FNM multishell variable removed in child process.'
    $setup=@(& $fnm env --shell powershell)
    if ($LASTEXITCODE -ne 0 -or -not $setup.Count) { throw 'FNM env failed.' }
    # fnm's own local PowerShell initialization output, not downloaded code.
    Invoke-Expression ($setup -join [Environment]::NewLine)
    if ([string]::IsNullOrWhiteSpace($env:FNM_MULTISHELL_PATH)) { throw 'FNM did not allocate a multishell.' }
    $childRoot=[IO.Path]::GetFullPath($env:FNM_MULTISHELL_PATH)
    if ($childRoot -ieq $parentRoot -or
        [IO.Path]::GetDirectoryName($childRoot) -ine [IO.Path]::GetDirectoryName($parentRoot)) { throw 'FNM isolation check failed before switching.' }
    Write-Host "PASS: Separate FNM multishell: $childRoot"
    $original=Select-TestNode $ExpectedVersion
    $candidatePath=Join-Path $work 'npx-candidate.ps1'
    New-MarchSignalNpxRuntimeCandidate -ShimPath $original.Path -Destination $candidatePath
    $candidate=Get-Command -Name $candidatePath -CommandType ExternalScript -ErrorAction Stop
    $baseline=Get-FallbackSample Baseline
    $registration=Start-MarchSignalNpxLookupCandidate -Original $original -Candidate $candidate -RequireRuntimeIdentity
    $start=Get-VersionSample Supported $ExpectedVersion
    $active=Get-FallbackSample Active
    $null=Select-TestNode $AlternateVersion
    $alternate=Get-VersionSample Alternate $AlternateVersion
    $null=Select-TestNode $ExpectedVersion
    $returned=Get-VersionSample Returned $ExpectedVersion
    $removed=Stop-MarchSignalNpxLookupCandidate -Registration $registration
    $restored=Get-FallbackSample Restored
    $parity=$true
    foreach($key in 'Dynamic','DynamicExit','Pipeline','PipelineExit','Redirect','RedirectExit') {
        if ((ConvertTo-Json -InputObject $baseline.$key -Compress) -cne (ConvertTo-Json -InputObject $active.$key -Compress) -or
            (ConvertTo-Json -InputObject $baseline.$key -Compress) -cne (ConvertTo-Json -InputObject $restored.$key -Compress)) {$parity=$false}
    }
    [pscustomobject]@{
        ParentRoot=$parentRoot;ChildRoot=$childRoot;Isolated=($parentRoot -ine $childRoot)
        Baseline=$baseline;Active=$active;Restored=$restored;FallbackParity=$parity
        Supported=$start;Alternate=$alternate;Returned=$returned
        AlternateBypass=($alternate.Redirects -eq 0)
        HandlerRemoved=$removed;PostLookupActive=($null -ne $lookup.PostCommandLookupAction)
        ParentUnchanged=((& $parentNode --version) -ceq $parentVersion -and
            (Get-FileHash -LiteralPath (Join-Path $parentRoot 'npx.ps1') -Algorithm SHA256).Hash -ceq $parentHash)
    } | ConvertTo-Json -Depth 8
    # Alternate bypass is now a required gate, even when native output matches.
    if (-not $parity -or -not $start.SameOutput -or -not $alternate.SameOutput -or -not $returned.SameOutput -or
        $start.Redirects -ne 1 -or $alternate.Redirects -ne 0 -or $returned.Redirects -ne 1 -or
        $start.RuntimeIdentityRejections -ne 0 -or $alternate.RuntimeIdentityRejections -ne 1 -or
        $returned.RuntimeIdentityRejections -ne 0 -or -not $removed -or $null -ne $lookup.PostCommandLookupAction) {
        throw 'Fallback or runtime identity routing contract differs.'
    }
} finally {
    if ($null -ne $registration) {$null=Stop-MarchSignalNpxLookupCandidate -Registration $registration}
    $env:PATH=$oldPath
    if ([IO.Directory]::Exists($work)) {Remove-Item -LiteralPath $work -Recurse -Force}
    # Leave the fnm-managed multishell to fnm; do not delete a junction recursively.
}
