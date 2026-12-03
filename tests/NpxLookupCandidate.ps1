# Test-only session routing. No alias, profile, PATH, vendor or installed edits.
# Prepare one candidate outside the lookup callback. Unknown roots bypass.
function Start-MarchSignalNpxLookupCandidate {
    param(
        [Parameter(Mandatory)][System.Management.Automation.ExternalScriptInfo]$Original,
        [Parameter(Mandatory)][System.Management.Automation.ExternalScriptInfo]$Candidate,
        [switch]$RequireRuntimeIdentity
    )
    $lookup = $ExecutionContext.SessionState.InvokeCommand
    if ($null -ne $lookup.PreCommandLookupAction -or $null -ne $lookup.PostCommandLookupAction -or
        $null -ne $lookup.CommandNotFoundAction) { throw 'Existing lookup handler; no registration performed.' }
    if ([IO.Path]::GetFileName($Original.Path) -ine 'npx.ps1' -or $Original.Path -ieq $Candidate.Path) {
        throw 'Invalid lookup candidate paths.'
    }
    # The same FNM multishell path and shim bytes can refer to another Node.
    # Snapshot small runtime files plus the resolved root and executable metadata.
    # No external process, PowerShell command lookup or large executable hash in callback.
    $runtime = $null
    if ($RequireRuntimeIdentity) {
        $root = [IO.Path]::GetDirectoryName($Original.Path)
        $target = [IO.DirectoryInfo]::new($root).ResolveLinkTarget($true)
        $node = [IO.FileInfo]::new([IO.Path]::Combine($root,'node.exe'))
        if (-not $node.Exists) { throw 'Node executable missing.' }
        $version = [Diagnostics.FileVersionInfo]::GetVersionInfo($node.FullName).ProductVersion
        if ($version -ne '24.21.0') { throw 'Unsupported Node version for runtime identity registration.' }
        $files = @{}
        foreach ($relative in @('node_modules\npm\bin\npm-prefix.js','node_modules\npm\bin\npx-cli.js','node_modules\npm\package.json')) {
            $path = [IO.Path]::Combine($root,$relative)
            $files[$path] = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($path)))
        }
        $runtime = @{
            Root = $root
            Target = if ($null -eq $target) { $root } else { $target.FullName }
            NodePath = $node.FullName
            NodeVersion = $version
            NodeLength = $node.Length
            NodeWriteUtc = $node.LastWriteTimeUtc.Ticks
            Files = $files
        }
    }
    $state = @{
        OriginalPath = $Original.Path
        Candidate = $Candidate
        OriginalHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($Original.Path)))
        CandidateHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($Candidate.Path)))
        Runtime = $runtime
        RejectedRuntimeIdentity = 0
        Redirects = 0
        RejectedChangedFiles = 0
    }
    $body = {
        param($sender,$eventArgs)
        if ($eventArgs.CommandName -ine 'npx' -or
            $eventArgs.Command -isnot [System.Management.Automation.ExternalScriptInfo] -or
            $eventArgs.Command.Path -ine $state.OriginalPath) { return }
        try {
            # Recheck bytes only for the exact matched npx path. Do not call
            # PowerShell commands, resolve another command, or execute a script
            # from the discovery callback. A missing/changed file bypasses.
            $originalNow = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($state.OriginalPath)))
            $candidateNow = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($state.Candidate.Path)))
            if ($originalNow -cne $state.OriginalHash -or $candidateNow -cne $state.CandidateHash) {
                $state.RejectedChangedFiles++
                return
            }
            if ($null -ne $state.Runtime) {
                try {
                    $identity = $state.Runtime
                    $target = [IO.DirectoryInfo]::new($identity.Root).ResolveLinkTarget($true)
                    $targetPath = if ($null -eq $target) { $identity.Root } else { $target.FullName }
                    $node = [IO.FileInfo]::new($identity.NodePath)
                    if ($targetPath -ine $identity.Target -or -not $node.Exists -or
                        $node.Length -ne $identity.NodeLength -or $node.LastWriteTimeUtc.Ticks -ne $identity.NodeWriteUtc -or
                        [Diagnostics.FileVersionInfo]::GetVersionInfo($identity.NodePath).ProductVersion -cne $identity.NodeVersion) {
                        $state.RejectedRuntimeIdentity++
                        return
                    }
                    foreach ($entry in $identity.Files.GetEnumerator()) {
                        $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($entry.Key)))
                        if ($hash -cne $entry.Value) {
                            $state.RejectedRuntimeIdentity++
                            return
                        }
                    }
                } catch {
                    $state.RejectedRuntimeIdentity++
                    return
                }
            }
            $eventArgs.Command = $state.Candidate
            $state.Redirects++
        } catch { $state.RejectedChangedFiles++ }
    }.GetNewClosure()
    $handler = [System.EventHandler[System.Management.Automation.CommandLookupEventArgs]]$body
    $lookup.PostCommandLookupAction = $handler
    [pscustomobject]@{Lookup=$lookup;Handler=$handler;State=$state}
}
function Stop-MarchSignalNpxLookupCandidate {
    param([Parameter(Mandatory)]$Registration)
    # Never remove a handler installed by someone else after our registration.
    if ([object]::ReferenceEquals($Registration.Lookup.PostCommandLookupAction,$Registration.Handler)) {
        $Registration.Lookup.PostCommandLookupAction = $null
        return $true
    }
    return $false
}
