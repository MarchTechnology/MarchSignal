# Test-only npx script parity using the fingerprinted upstream shim.
# Temporary copies call a harmless argv fixture, not npm/npx package execution.
# Never change vendor shims, PATH, global functions or profile.
[CmdletBinding()]
param([switch]$LookupRouting)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
if (-not $IsWindows -or $Host.Name -ne 'ConsoleHost' -or $PSNativeCommandArgumentPassing -ne 'Windows') { throw 'Expected Windows ConsoleHost with Windows argument mode.' }
. (Join-Path $PSScriptRoot 'NpxInvocationGuard.ps1')
$command = Get-Command npx -ErrorAction Stop
if ($command.CommandType -ne 'ExternalScript' -or [IO.Path]::GetFileName($command.Source) -ine 'npx.ps1') { throw 'Expected original external npx.ps1.' }
$source = [IO.File]::ReadAllText($command.Source).Replace([string][char]13+[char]10,[string][char]10)
$bytes = [Text.Encoding]::UTF8.GetBytes($source)
$header = [Text.Encoding]::ASCII.GetBytes("blob $($bytes.Length)" + [char]0)
$hash = [Convert]::ToHexString([Security.Cryptography.SHA1]::HashData([byte[]]($header+$bytes))).ToLowerInvariant()
if ($hash -cne '3fe7b5435763a090786df787b29cd21dc1cedc87') { throw 'Unrecognized npx shim.' }
$node = Join-Path (Split-Path -Parent $command.Source) 'node.exe'
if (-not (Test-Path -LiteralPath $node -PathType Leaf) -or (Get-Item -LiteralPath $node).VersionInfo.ProductVersion -ne '24.21.0') { throw 'Expected audited node.exe.' }
if (Test-Path Env:NODE_OPTIONS) { throw 'Existing NODE_OPTIONS; fixture not run.' }
$lookup = $ExecutionContext.SessionState.InvokeCommand
$originalHook = $lookup.PostCommandLookupAction
$originalPath = $env:PATH
if ($LookupRouting -and ($null -ne $originalHook -or $null -ne $lookup.PreCommandLookupAction -or $null -ne $lookup.CommandNotFoundAction)) {
    throw 'Existing command lookup handler; do not replace it.'
}
if ($LookupRouting -and (Get-Command MarchSignal -ErrorAction Ignore)) { throw 'Run LookupRouting in a disposable pwsh -NoProfile process.' }
$work = Join-Path ([IO.Path]::GetTempPath()) ('MarchSignal-npx-parity-' + [guid]::NewGuid().ToString('N'))
$oldExit = $global:LASTEXITCODE
try {
    $bin = Join-Path $work 'node_modules\npm\bin'
    $null = [IO.Directory]::CreateDirectory($bin)
    [IO.File]::WriteAllText((Join-Path $bin 'npm-prefix.js'),'console.log(require("node:path").resolve(__dirname,"../../.."));')
    [IO.File]::WriteAllText((Join-Path $bin 'npx-cli.js'),'console.log(JSON.stringify(process.argv.slice(2))); process.exitCode=7;')
    # Change only the executable path for both copies: use the actual Node
    # binary, but substitute harmless prefix/CLI fixtures in the temporary root.
    $anchor = '$NODE_EXE="$PSScriptRoot/node.exe"'
    if ($source.IndexOf($anchor,[StringComparison]::Ordinal) -lt 0 -or
        $source.IndexOf($anchor,[StringComparison]::Ordinal) -ne $source.LastIndexOf($anchor,[StringComparison]::Ordinal)) { throw 'Node anchor mismatch.' }
    $baseline = $source.Replace($anchor,('$NODE_EXE=' + "'" + $node.Replace("'","''") + "'"))
    $boundary = 'if ($MyInvocation.ExpectingInput) { # takes pipeline input'
    if (-not $baseline.Contains($boundary)) { throw 'Native boundary missing.' }
    # The test-only branch simulates adapter dispatch at the original native
    # boundary with exactly the same executable and selected CLI.
    $insert = @'
if (Test-MarchSignalNpxLiteralInvocation -Statement $MyInvocation.Statement -ArgumentList @($args) -ExpectingInput $MyInvocation.ExpectingInput) {
    Write-Host 'MARCHSIGNAL_NPX_LITERAL_ROUTE'
    & $NODE_EXE $NPX_CLI_JS @args
    exit $LASTEXITCODE
}

'@
    $candidate = $baseline.Replace($boundary,$insert+$boundary)
    $basePath = Join-Path $work $(if ($LookupRouting) { 'npx.ps1' } else { 'baseline.ps1' })
    $candidatePath = Join-Path $work 'candidate.ps1'
    [IO.File]::WriteAllText($basePath,$baseline)
    [IO.File]::WriteAllText($candidatePath,$candidate)
    foreach ($path in @($basePath,$candidatePath)) {
        $tokens = $null
        $parseErrors = $null
        $null = [Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$parseErrors)
        if ($parseErrors.Count) { throw 'Temporary shim syntax error.' }
    }
    if ($LookupRouting) {
        # Candidate CommandInfo is resolved before installing the hook. No
        # recursive lookup, command execution or file generation in the handler.
        $state = @{
            Original = $basePath
            Candidate = (Get-Command -Name $candidatePath -CommandType ExternalScript -ErrorAction Stop)
            Redirects = 0
        }
        $handlerBody = {
            param($sender,$eventArgs)
            if ($eventArgs.CommandName -ieq 'npx' -and
                $eventArgs.Command -is [System.Management.Automation.ExternalScriptInfo] -and
                $eventArgs.Command.Path -ieq $state.Original) {
                $eventArgs.Command = $state.Candidate
                $state.Redirects++
            }
        }.GetNewClosure()
        $handler = [System.EventHandler[System.Management.Automation.CommandLookupEventArgs]]$handlerBody
        $env:PATH = $work + [IO.Path]::PathSeparator + $originalPath
        $resolved = Get-Command npx -ErrorAction Stop
        if ($resolved.CommandType -ne 'ExternalScript' -or $resolved.Path -ine $basePath) { throw 'Synthetic first PATH root was not selected.' }
        $otherRoot = Join-Path $work 'other-root'
        $otherBin = Join-Path $otherRoot 'node_modules\npm\bin'
        $null = [IO.Directory]::CreateDirectory($otherBin)
        Copy-Item -LiteralPath (Join-Path $bin 'npm-prefix.js') -Destination $otherBin
        Copy-Item -LiteralPath (Join-Path $bin 'npx-cli.js') -Destination $otherBin
        $otherPath = Join-Path $otherRoot 'npx.ps1'
        [IO.File]::WriteAllText($otherPath,$baseline)
    }
    # Alias confined to an invoked child scope in the original test mode. Actual statement is identical
    # for both variants; capture only synthetic argv and the route marker.
    function Invoke-Fixture([string]$Path,[string]$Case) {
        & {
            if ($LookupRouting) {
                if ($Path -ceq $candidatePath) { $lookup.PostCommandLookupAction = $handler }
                else { $lookup.PostCommandLookupAction = $null }
            } else {
                Set-Alias -Name npx -Value $Path -Scope Local
            }
            $global:LASTEXITCODE = -9999
            $output = @(& {
                switch ($Case) {
                    'Bare' { npx --offline foo-bar }
                    'Quoted' { npx --offline 'local file' }
                    'Dynamic' { $value='dynamic file'; npx --offline $value }
                    'FixtureFlags' { npx '--offline' '--package=C:\Probe directory\fixture.tgz' '--call=node child-check.cjs' }
                }
            } 6>&1)
            $code = $global:LASTEXITCODE
            $lines = @($output | ForEach-Object { $_.ToString() })
            $route = @($lines | Where-Object { $_ -ceq 'MARCHSIGNAL_NPX_LITERAL_ROUTE' }).Count
            $payload = @($lines | Where-Object { $_ -cne 'MARCHSIGNAL_NPX_LITERAL_ROUTE' })
            [pscustomobject]@{ExitCode=$code;RouteCount=$route;Output=($payload -join [Environment]::NewLine)}
        }
    }
    foreach ($case in @('Bare','Quoted','Dynamic','FixtureFlags')) {
        $reference = Invoke-Fixture -Path $basePath -Case $case
        $actual = Invoke-Fixture -Path $candidatePath -Case $case
        $expectedRoute = if ($case -eq 'Dynamic') { 0 } else { 1 }
        $expectedArgs = switch ($case) {
            'Bare' { @('--offline','foo-bar') }
            'Quoted' { @('--offline','local file') }
            'Dynamic' { @('--offline','dynamic file') }
            'FixtureFlags' { @('--offline','--package=C:\Probe directory\fixture.tgz','--call=node child-check.cjs') }
        }
        $decoded = @(ConvertFrom-Json -InputObject $reference.Output)
        $pass = $reference.ExitCode -eq 7 -and $actual.ExitCode -eq 7 -and $reference.RouteCount -eq 0 -and
            $actual.RouteCount -eq $expectedRoute -and $reference.Output -ceq $actual.Output -and
            ($decoded -join [char]0) -ceq ($expectedArgs -join [char]0)
        [pscustomobject]@{Case=$case;ExpectedCandidateRoute=$expectedRoute;ActualCandidateRoute=$actual.RouteCount;ArgvParity=($reference.Output -ceq $actual.Output);NativeExitCode=$actual.ExitCode;Pass=[bool]$pass} | ConvertTo-Json -Compress | Write-Host
        if (-not $pass) { throw "npx shim parity failed: $case" }
    }
    if ($LookupRouting) {
        # Prove command lookup follows the new PATH instead of a stale
        # persistent alias to the previously selected Node installation.
        $lookup.PostCommandLookupAction = $null
        $reference = Invoke-Fixture -Path $basePath -Case Bare
        $beforeSwitch = $state.Redirects
        $env:PATH = $otherRoot + [IO.Path]::PathSeparator + $originalPath
        $resolved = Get-Command npx -ErrorAction Stop
        if ($resolved.CommandType -ne 'ExternalScript' -or $resolved.Path -ine $otherPath) { throw 'Synthetic alternate PATH root was not selected.' }
        $actual = Invoke-Fixture -Path $candidatePath -Case Bare
        if ($actual.RouteCount -ne 0 -or $actual.ExitCode -ne 7 -or $actual.Output -cne $reference.Output -or $state.Redirects -ne $beforeSwitch) {
            throw 'Alternate PATH root was incorrectly redirected.'
        }
        Write-Host 'PASS: Alternate PATH root uses original resolved shim; no stale redirection.'
        $env:PATH = $work + [IO.Path]::PathSeparator + $originalPath
        $actual = Invoke-Fixture -Path $candidatePath -Case Bare
        if ($actual.RouteCount -ne 1 -or $actual.ExitCode -ne 7 -or $actual.Output -cne $reference.Output) { throw 'Returning to known PATH root did not redirect.' }
        Write-Host 'PASS: Returning to known PATH root redirects at command lookup.'
        # An explicit filename must bypass the handler, and a user function
        # with higher resolution precedence must not be replaced.
        $beforeExplicit = $state.Redirects
        $explicit = @(npx.ps1 --offline foo-bar)
        if ($LASTEXITCODE -ne 7 -or ($explicit -join [Environment]::NewLine) -cne $reference.Output -or $state.Redirects -ne $beforeExplicit) { throw 'Explicit npx.ps1 bypass failed.' }
        $userResult = & {
            function local:npx { 'user-function'; $global:LASTEXITCODE=9 }
            npx --offline foo-bar
        }
        if ($userResult -cne 'user-function' -or $LASTEXITCODE -ne 9 -or $state.Redirects -ne $beforeExplicit) { throw 'User function precedence changed.' }
        Write-Host 'PASS: Explicit npx.ps1 bypass and user function precedence preserved.'
        $lookup.PostCommandLookupAction = $originalHook
        $env:PATH = $originalPath
    }
    if ((Get-Command npx -ErrorAction Stop).Source -cne $command.Source) { throw 'Original npx resolution changed.' }
    if ($LookupRouting) {
        if ($null -ne $lookup.PostCommandLookupAction -or $env:PATH -cne $originalPath) { throw 'Lookup or PATH restoration failed.' }
        Write-Host 'PASS: Scoped lookup routing and PATH restored; original npx resolution preserved.'
    }
    Write-Host 'PASS: npx literal native argv parity, dynamic fallback and exit preservation (temporary shim fixtures).'
} finally {
    if ($LookupRouting) {
        $lookup.PostCommandLookupAction = $originalHook
        $env:PATH = $originalPath
    }
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
    $global:LASTEXITCODE = $oldExit
}
