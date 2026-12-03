# Test-only session routing. No alias, profile, PATH, vendor or installed edits.
# Prepare one candidate outside the lookup callback. Unknown roots bypass.
function Start-MarchSignalNpxLookupCandidate {
    param(
        [Parameter(Mandatory)][System.Management.Automation.ExternalScriptInfo]$Original,
        [Parameter(Mandatory)][System.Management.Automation.ExternalScriptInfo]$Candidate
    )
    $lookup = $ExecutionContext.SessionState.InvokeCommand
    if ($null -ne $lookup.PreCommandLookupAction -or $null -ne $lookup.PostCommandLookupAction -or
        $null -ne $lookup.CommandNotFoundAction) { throw 'Existing lookup handler; no registration performed.' }
    if ([IO.Path]::GetFileName($Original.Path) -ine 'npx.ps1' -or $Original.Path -ieq $Candidate.Path) {
        throw 'Invalid lookup candidate paths.'
    }
    $state = @{
        OriginalPath = $Original.Path
        Candidate = $Candidate
        OriginalHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($Original.Path)))
        CandidateHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($Candidate.Path)))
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
