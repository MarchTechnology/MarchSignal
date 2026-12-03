$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'NpxInvocationGuard.ps1')
foreach ($case in @(
    @{Statement='npx --offline foo-bar'; Args=@('--offline','foo-bar'); Expected=$true}
    @{Statement="npx --offline 'local file'"; Args=@('--offline','local file'); Expected=$true}
    @{Statement='npx --offline foo-bar'; Args=@('--offline','other'); Expected=$false}
    @{Statement='npx @args'; Args=@('foo'); Expected=$false}
    @{Statement='npx $value'; Args=@('foo'); Expected=$false}
    @{Statement='npx "$(Get-Date)"'; Args=@('foo'); Expected=$false}
    @{Statement='npx foo | Out-String'; Args=@('foo'); Expected=$false}
    @{Statement='npx foo > output.txt'; Args=@('foo'); Expected=$false}
    @{Statement='$result = npx foo'; Args=@('foo'); Expected=$false}
    @{Statement='& npx foo'; Args=@('foo'); Expected=$false}
    @{Statement='npx foo; npx bar'; Args=@('foo'); Expected=$false}
    @{Statement='npx --% foo'; Args=@('foo'); Expected=$false}
    @{Statement="npx ''"; Args=@(''); Expected=$false}
    @{Statement="npx 'a&b'"; Args=@('a&b'); Expected=$false}
    @{Statement='npx 123'; Args=@(123); Expected=$false}
)) {
    $actual = Test-MarchSignalNpxLiteralInvocation -Statement $case.Statement -ArgumentList $case.Args
    if ($actual -ne $case.Expected) { throw "Literal invocation guard contract failed: $($case.Statement)" }
}
if (Test-MarchSignalNpxLiteralInvocation -Statement 'npx foo' -ArgumentList @('foo') -ExpectingInput $true) { throw 'Pipeline input accepted.' }
Write-Host 'PASS: npx literal invocation shape and exact argument guard.'
