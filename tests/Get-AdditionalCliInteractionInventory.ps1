# M4-D1: metadata-only additional CLI inventory. No command execution or connection.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$oldExit = $global:LASTEXITCODE
try {
    $status = MarchSignal status
    if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or
        $status.Version -ne '1.3.0-rc.3' -or -not $status.NpxLookup.Active -or
        -not $status.NpmProfileCooperative -or (Test-Path Env:NODE_OPTIONS)) {
        throw 'Expected active installed rc.3 without NODE_OPTIONS.'
    }
    $registration = $global:MarchSignalNpxRegistration
    $candidate = $global:MarchSignalNpxCandidatePath
    $beforePath = $env:PATH
    $beforeConfig = (Get-FileHash -LiteralPath $status.ConfigPath).Hash
    $beforeProfile = (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash
    $lookup = $ExecutionContext.SessionState.InvokeCommand
    $pre = $lookup.PreCommandLookupAction
    $post = $lookup.PostCommandLookupAction
    $notFound = $lookup.CommandNotFoundAction

    $names = @('ssh','ssh-keygen','ssh-add','scp','sftp','plink','putty',
        'python','python3','py','pip','pip3','uv','git')
    $commands = foreach ($name in $names) {
        $resolved = @(Get-Command -Name $name -All -ErrorAction SilentlyContinue)
        $rank = 0
        $entries = foreach ($cmd in $resolved) {
            $rank++
            $file = $null
            if ($cmd.CommandType -in 'Application','ExternalScript' -and $cmd.Path -and [IO.File]::Exists($cmd.Path)) {
                $item = Get-Item -LiteralPath $cmd.Path -Force
                $isLink = [bool]($item.Attributes -band [IO.FileAttributes]::ReparsePoint)
                $file = [pscustomobject]@{
                    Path=$cmd.Path
                    Bytes=$item.Length
                    ReparsePoint=$isLink
                    SHA256=if (-not $isLink) { (Get-FileHash -LiteralPath $cmd.Path -Algorithm SHA256).Hash } else { $null }
                    ProductName=if (-not $isLink -and $item.Extension -eq '.exe') { $item.VersionInfo.ProductName } else { $null }
                    ProductVersion=if (-not $isLink -and $item.Extension -eq '.exe') { $item.VersionInfo.ProductVersion } else { $null }
                    FileVersion=if (-not $isLink -and $item.Extension -eq '.exe') { $item.VersionInfo.FileVersion } else { $null }
                }
            }
            [pscustomobject]@{
                Rank=$rank; Name=$cmd.Name; CommandType=[string]$cmd.CommandType
                File=$file
            }
        }
        [pscustomobject]@{ Query=$name; Found=($resolved.Count -gt 0); Candidates=@($entries) }
    }
    # Presence only: do not reveal interpreter settings, SSH configuration, keys, hosts or credentials.
    $presence = [ordered]@{}
    foreach ($key in @('VIRTUAL_ENV','CONDA_PREFIX','PYTHONHOME','PYTHONPATH','PYTHONSTARTUP',
        'SSH_ASKPASS','SSH_ASKPASS_REQUIRE','SSH_AUTH_SOCK','DISPLAY','CI','NODE_OPTIONS')) {
        $presence[$key] = Test-Path "Env:$key"
    }
    $after = MarchSignal status
    $integrity = [pscustomobject]@{
        HandlerUnchanged=[object]::ReferenceEquals($registration,$global:MarchSignalNpxRegistration)
        LookupDelegatesUnchanged=([object]::ReferenceEquals($pre,$lookup.PreCommandLookupAction) -and
            [object]::ReferenceEquals($post,$lookup.PostCommandLookupAction) -and
            [object]::ReferenceEquals($notFound,$lookup.CommandNotFoundAction))
        CandidateUnchanged=($candidate -ceq $global:MarchSignalNpxCandidatePath -and [IO.File]::Exists($candidate))
        CountersUnchanged=($status.NpxLookup.Redirects -eq $after.NpxLookup.Redirects -and
            $status.NpxLookup.RuntimeIdentityRejections -eq $after.NpxLookup.RuntimeIdentityRejections -and
            $status.NpxLookup.ChangedFileRejections -eq $after.NpxLookup.ChangedFileRejections)
        Active=$after.NpxLookup.Active
        PathUnchanged=($beforePath -ceq $env:PATH)
        ConfigUnchanged=($beforeConfig -ceq (Get-FileHash -LiteralPath $status.ConfigPath).Hash)
        ProfileUnchanged=($beforeProfile -ceq (Get-FileHash -LiteralPath $PROFILE.CurrentUserCurrentHost).Hash)
        NodeOptionsAbsent=(-not (Test-Path Env:NODE_OPTIONS))
    }
    [pscustomobject]@{
        MarchSignalVersion=$after.Version
        PowerShellVersion=[string]$PSVersionTable.PSVersion
        Host=$Host.Name
        Commands=@($commands)
        EnvironmentPresence=$presence
        Integrity=$integrity
    } | ConvertTo-Json -Depth 10
    if ($integrity.PSObject.Properties.Value -contains $false) { throw 'Existing runtime integrity failed.' }
    Write-Host 'PASS: Read-only additional CLI inventory; no candidate command invoked.'
} finally {
    $global:LASTEXITCODE = $oldExit
}
