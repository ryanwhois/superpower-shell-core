<#
.SYNOPSIS
    Verify UUID standards vectors, seeded streams, formats, and input boundaries.
.DESCRIPTION
    Pure local tests; no credentials, network, or host configuration changes.
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'GUID and random data generators'
. (Join-Path $PSScriptRoot '../windows/utils/generators.ps1')

function Assert-GeneratorError {
    param([scriptblock]$Action, [string]$Message)
    $threw = $false
    try { & $Action | Out-Null } catch { $threw = $true }
    Assert-SpsTest -Condition $threw -Message $Message
}

# Published RFC 9562 Appendix A vectors catch namespace byte-order errors.
Assert-SpsEqual -Actual (New-SpsGuid -Version 3 -Name 'www.example.com') -Expected '5df41881-3aed-3515-88a7-2f4a814cf09e' -Message 'UUID v3 RFC vector'
Assert-SpsEqual -Actual (New-SpsGuid -Version 5 -Name 'www.example.com') -Expected '2ed6657d-e927-568b-95e1-2665a8aea6a2' -Message 'UUID v5 RFC vector'
$first = @(New-SpsGuid -Seed 'fixture' -Count 10)
Assert-SpsEqual -Actual ($first -join ',') -Expected ((New-SpsGuid -Seed 'fixture' -Count 10) -join ',') -Message 'Seeded GUID sequence repeats'
Assert-SpsEqual -Actual @($first | Select-Object -Unique).Count -Expected 10 -Message 'Sequence advances within a call'
foreach ($version in 4, 7) {
    $arguments = @{ Version = $version; Count = 8 }
    if ($version -eq 7) { $arguments.Timestamp = '2026-01-01T00:00:00Z' }
    foreach ($value in (New-SpsGuid @arguments)) {
        Assert-SpsTest -Condition ($value -match "^[0-9a-f]{8}-[0-9a-f]{4}-$version[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$") -Message "UUID v$version version and variant bits"
    }
}
$v7 = New-SpsGuid -Version 7 -Seed 0 -Timestamp '1970-01-01T00:00:01Z'
Assert-SpsTest -Condition ($v7.StartsWith('00000000-03e8-7')) -Message 'V7 encodes Unix milliseconds in network order'
Assert-SpsEqual -Actual $v7 -Expected (New-SpsGuid -Version 7 -Seed 0 -Timestamp '1970-01-01T01:00:01+01:00') -Message 'Equivalent timestamp offsets produce identical UUIDs'
foreach ($format in 'D', 'N', 'B', 'P', 'X') {
    $formatted = New-SpsGuid -InputGuid $first[0] -Format $format
    Assert-SpsEqual -Actual ([guid]::ParseExact($formatted, $format)).ToString() -Expected $first[0] -Message "GUID $format round trip"
}
Assert-SpsEqual -Actual (New-SpsGuid -InputGuid $first[0] -Format URN -Uppercase) -Expected ('urn:uuid:' + $first[0]).ToUpperInvariant() -Message 'Uppercase URN formatting'
Assert-SpsEqual -Actual @($first | New-SpsGuid -Format N).Count -Expected 10 -Message 'Existing GUID pipeline input'

foreach ($kind in 'Hex', 'Base64', 'Base64Url', 'String', 'Integer', 'Double', 'Boolean', 'Choice') {
    $arguments = @{ Kind = $kind; Seed = ''; Count = 12 }
    if ($kind -eq 'Choice') { $arguments.Values = @('alpha', 'beta', 'gamma') }
    $left = @(New-SpsRandomData @arguments)
    Assert-SpsEqual -Actual $left.Count -Expected 12 -Message "$kind preserves Count"
    Assert-SpsEqual -Actual ($left -join '|') -Expected ((New-SpsRandomData @arguments) -join '|') -Message "$kind empty seed is deterministic"
}
$hex = New-SpsRandomData -Kind Hex -Length 65 -Seed 'fixture'
Assert-SpsEqual -Actual (New-SpsRandomData -Kind Hex -Length 32 -Seed 'fixture') -Expected '4440342d6d17b32495aa930c9b15d0fb200806279836565471c2254ce1cf1e7a' -Message 'Stable seed vector independently calculated with Node SHA-256'
Assert-SpsTest -Condition ($hex -ne (New-SpsRandomData -Kind Hex -Length 65 -Seed 'Fixture')) -Message 'Seed text is case-sensitive'
Assert-SpsEqual -Actual ((New-SpsGuid -Seed 'fixture' -Count 3) -join ',') -Expected ($first[0..2] -join ',') -Message 'Increasing Count preserves the sequence prefix'
# Force rejection of UInt32.MaxValue for width three, then accept value two.
$rejectionState = @{ Deterministic = $true; Buffer = [byte[]]@(255, 255, 255, 255, 0, 0, 0, 2); Offset = 0 }
Assert-SpsEqual -Actual (Get-SpsGeneratorIndex -State $rejectionState -UpperExclusive 3) -Expected 2 -Message 'Rejection sampling discards an incomplete bucket'
Assert-SpsEqual -Actual $rejectionState.Offset -Expected 8 -Message 'Rejection consumes a second sample'
$bytes = New-SpsRandomData -Kind Bytes -Length 65 -Seed 'fixture'
Assert-SpsTest -Condition ($bytes -is [byte[]] -and $bytes.Length -eq 65) -Message 'Raw bytes remain one typed array across hash block boundaries'
Assert-SpsEqual -Actual ([BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()) -Expected $hex -Message 'Hex and raw bytes encode the same stream'
Assert-SpsEqual -Actual (New-SpsRandomData -Kind Base64 -Length 65 -Seed 'fixture') -Expected ([Convert]::ToBase64String($bytes)) -Message 'Base64 round trip'
Assert-SpsTest -Condition ((New-SpsRandomData -Kind Base64Url -Length 65) -cmatch '^[A-Za-z0-9_-]{87}$') -Message 'Base64Url alphabet, length and no padding'
Assert-SpsEqual -Actual @(New-SpsRandomData -Count 0).Count -Expected 0 -Message 'Zero Count emits nothing'
Assert-SpsEqual -Actual @(New-SpsGuid -Count 0).Count -Expected 0 -Message 'Zero GUID Count emits nothing'
Assert-SpsEqual -Actual @(New-SpsRandomData -Kind Bytes -Length 0).Count -Expected 1 -Message 'Zero-length bytes emit one empty array'
Assert-SpsEqual -Actual (New-SpsRandomData -Length 0) -Expected '' -Message 'Zero-length string'
Assert-SpsEqual -Actual (New-SpsRandomData -Alphabet 'z' -Length 12) -Expected 'zzzzzzzzzzzz' -Message 'Single-character alphabet'
foreach ($value in (New-SpsRandomData -Kind Integer -Minimum -2147483648 -Maximum 2147483648 -Seed 0 -Count 100)) {
    Assert-SpsTest -Condition ($value -is [long] -and $value -ge -2147483648 -and $value -lt 2147483648) -Message 'Full Int32 range without overflow'
}
Assert-SpsEqual -Actual (New-SpsRandomData -Kind Integer -Minimum -1 -Maximum 0) -Expected -1 -Message 'Unit integer range'
foreach ($value in (New-SpsRandomData -Kind Double -Seed 0 -Count 20)) {
    Assert-SpsTest -Condition ($value -is [double] -and $value -ge 0 -and $value -lt 1) -Message 'Double is in [0,1)'
}
$choice = [pscustomobject]@{ Key = 'original' }
Assert-SpsTest -Condition ([object]::ReferenceEquals($choice, (New-SpsRandomData -Kind Choice -Values @($choice)))) -Message 'Choice preserves original object identity'
$nestedChoices = [object[]]::new(1)
$nestedChoices[0] = @(1, 2, 3)
$chosenArrays = @(New-SpsRandomData -Kind Choice -Values $nestedChoices -Count 2)
Assert-SpsEqual -Actual $chosenArrays.Count -Expected 2 -Message 'Chosen collections are not flattened'
Assert-SpsEqual -Actual $chosenArrays[0].Count -Expected 3 -Message 'Chosen collection retains its members'
Assert-SpsEqual -Actual @(New-SpsRandomData -Kind Choice -Values @($null) -Count 2).Count -Expected 2 -Message 'Null choice elements retain their output positions'
Assert-GeneratorError { New-SpsGuid -Version 5 } 'Name is required for name-based UUIDs'
Assert-GeneratorError { New-SpsGuid -Version 5 -Name x -Seed 0 } 'Name-based UUIDs reject Seed'
Assert-GeneratorError { New-SpsGuid -Name x } 'Random UUIDs reject Name'
Assert-GeneratorError { New-SpsGuid -Version 7 -Seed 0 } 'Seeded V7 requires timestamp'
Assert-GeneratorError { New-SpsGuid -Version 7 -Timestamp '1969-01-01Z' } 'V7 rejects pre-epoch dates'
Assert-GeneratorError { New-SpsRandomData -Kind Integer -Minimum 10 -Maximum 10 } 'Reject empty integer range'
Assert-GeneratorError { New-SpsRandomData -Kind Choice -Values @() } 'Reject empty choice array'
Assert-GeneratorError { New-SpsRandomData -Alphabet 'aba' } 'Reject repeated alphabet characters'
Assert-GeneratorError { New-SpsRandomData -Length -1 } 'Reject negative lengths'
if (-not (Complete-SpsTestSuite)) { exit 1 }
exit 0
