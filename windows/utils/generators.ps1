<#
.SYNOPSIS
    Load GUID and random test-data generators into the current session.
.DESCRIPTION
    Dot-source this library: . ./windows/utils/generators.ps1
    New-SpsGuid generates UUID v3/v4/v5/v7 or formats an existing GUID.
    New-SpsRandomData emits bytes, encoded tokens, strings, numbers, and choices.
    Unseeded generation uses the operating system cryptographic random source.
    Seeded generation is reproducible fixture data, not a source of secrets.
    Requires PowerShell 7+. Loading defines functions without generating data.
.EXAMPLE
    . ./windows/utils/generators.ps1
    New-SpsGuid -Seed 'fixture-42' -Count 3
.EXAMPLE
    New-SpsRandomData -Kind Hex -Length 16 -Seed 'fixture-42'
.LINK
    https://www.rfc-editor.org/rfc/rfc9562.html
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
    throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
Initialize-SpsTool -ScriptPath $PSCommandPath

function New-SpsGeneratorState {
    <#
    .SYNOPSIS
        Internal helper: create an independent byte-stream cursor for one call.
    .DESCRIPTION
        Seeded stream blocks are SHA-256(UTF8(seed) || 0x00 || UInt64BE(counter)),
        starting at zero. This fixed algorithm avoids runtime-specific PRNG changes.
        Seed text is case-sensitive, with no Unicode normalization. Empty is valid.
    .PARAMETER Seed
        Exact UTF-8 seed text; used only when Deterministic is true.
    .PARAMETER Deterministic
        Select the fixture stream instead of the OS cryptographic random source.
    .OUTPUTS
        System.Collections.Hashtable. Mutable state private to the caller.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates only an in-memory stream cursor.')]
    param([AllowEmptyString()][string]$Seed, [bool]$Deterministic)
    return @{
        Deterministic = $Deterministic
        SeedBytes = [Text.Encoding]::UTF8.GetBytes($Seed)
        Counter = [uint64]0
        Buffer = [byte[]]@()
        Offset = 0
    }
}

function Get-SpsGeneratorByteBlock {
    <#
    .SYNOPSIS
        Internal helper: consume bytes without resetting the stream between items.
    .DESCRIPTION
        Returns the array as a single pipeline object, including at length zero.
    .PARAMETER State
        A state object returned by New-SpsGeneratorState.
    .PARAMETER Length
        Number of bytes to consume.
    .OUTPUTS
        System.Byte[]. One array, not individually enumerated bytes.
    #>
    param([hashtable]$State, [ValidateRange(0, 1048576)][int]$Length)
    $bytes = [byte[]]::new($Length)
    if (-not $State.Deterministic) {
        $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
        try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
    }
    else {
        $written = 0
        while ($written -lt $Length) {
            if ($State.Offset -eq $State.Buffer.Length) {
                $counterBytes = [BitConverter]::GetBytes([uint64]$State.Counter)
                if ([BitConverter]::IsLittleEndian) { [Array]::Reverse($counterBytes) }
                $sha = [Security.Cryptography.SHA256]::Create()
                try { $State.Buffer = $sha.ComputeHash([byte[]]($State.SeedBytes + [byte]0 + $counterBytes)) }
                finally { $sha.Dispose() }
                $State.Counter++
                $State.Offset = 0
            }
            $take = [Math]::Min($Length - $written, $State.Buffer.Length - $State.Offset)
            [Array]::Copy($State.Buffer, $State.Offset, $bytes, $written, $take)
            $State.Offset += $take
            $written += $take
        }
    }
    return , $bytes
}

function Get-SpsGeneratorIndex {
    <#
    .SYNOPSIS
        Internal helper: sample an unbiased integer in [0, UpperExclusive).
    .DESCRIPTION
        Rejects the incomplete final bucket of the 32-bit range before modulo.
        This avoids modulo bias for alphabets, input arrays, and integer ranges.
    .PARAMETER State
        The caller's byte-stream state.
    .PARAMETER UpperExclusive
        Positive range width, up to the entire UInt32 range.
    .OUTPUTS
        System.Int64. A uniformly sampled index.
    #>
    param([hashtable]$State, [ValidateRange(1, 4294967296)][long]$UpperExclusive)
    $limit = 4294967296L - (4294967296L % $UpperExclusive)
    do {
        $bytes = Get-SpsGeneratorByteBlock -State $State -Length 4
        # Explicit big-endian decoding keeps seeded results architecture-independent.
        $value = ([long]$bytes[0] * 16777216) + ([long]$bytes[1] * 65536) + ([long]$bytes[2] * 256) + $bytes[3]
    } while ($value -ge $limit)
    return ($value % $UpperExclusive)
}

function New-SpsRandomData {
    <#
    .SYNOPSIS
        Generate random or reproducible data in common native and text formats.
    .DESCRIPTION
        Each call starts a fresh stream. Identical seed and parameters produce the
        same sequence, without changing Get-Random or any global random state.
        Seeded output must not be used for passwords, keys, or authentication.
        Choice samples with replacement; duplicate input values act as weights.
    .PARAMETER Kind
        Bytes, Hex, Base64, Base64Url, String, Integer, Double, Boolean, or Choice.
        Base64Url uses '-' and '_' and omits padding. Hex uses lowercase digits.
    .PARAMETER Length
        Byte length for Bytes/Hex/Base64/Base64Url; character count for String.
        Ignored for numeric, Boolean, and Choice output. Zero is allowed.
    .PARAMETER Count
        Number of output objects. Zero produces no output. Byte arrays and chosen
        collections are emitted intact as one pipeline object per result.
    .PARAMETER Seed
        Optional case-sensitive seed text, including empty text or a numeric string.
        Omit for cryptographic randomness. Supplying '0' is a deterministic seed.
    .PARAMETER Alphabet
        Unique BMP characters for String (default: ASCII letters and digits).
        Duplicate characters and surrogate code units are rejected.
    .PARAMETER Minimum
        Inclusive Int32 lower bound for Integer. Default zero.
    .PARAMETER Maximum
        Exclusive Int64 upper bound for Integer, at most 2147483648. Default 100.
        Double always returns a 53-bit fraction in [0, 1).
    .PARAMETER Values
        Required nonempty array for Choice. Elements may be arbitrary objects.
    .OUTPUTS
        System.Byte[], System.String, System.Int64, System.Double, System.Boolean,
        or the original selected object, depending on Kind.
    .EXAMPLE
        New-SpsRandomData -Kind String -Length 24 -Seed 'demo' -Count 5
    .EXAMPLE
        New-SpsRandomData -Kind Integer -Minimum -10 -Maximum 11 -Seed 42
    .EXAMPLE
        New-SpsRandomData -Kind Choice -Values 'red','green','blue' -Count 10
    .EXAMPLE
        New-SpsRandomData -Kind Base64Url -Length 32
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Emits data without changing external state.')]
    [CmdletBinding()]
    param(
        [ValidateSet('Bytes', 'Hex', 'Base64', 'Base64Url', 'String', 'Integer', 'Double', 'Boolean', 'Choice')]
        [string]$Kind = 'String',
        [ValidateRange(0, 1048576)][int]$Length = 16,
        [ValidateRange(0, 100000)][int]$Count = 1,
        [AllowEmptyString()][string]$Seed,
        [ValidateNotNullOrEmpty()][string]$Alphabet = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789',
        [int]$Minimum = 0,
        [ValidateRange(-2147483647, 2147483648)][long]$Maximum = 100,
        [AllowNull()][AllowEmptyCollection()][object[]]$Values
    )
    if ($Kind -eq 'Integer' -and $Minimum -ge $Maximum) { throw 'Minimum must be less than Maximum.' }
    if ($Kind -eq 'Choice' -and ($null -eq $Values -or $Values.Count -eq 0)) { throw 'Choice requires nonempty Values.' }
    if ($Kind -eq 'String') {
        $seen = [Collections.Generic.HashSet[char]]::new()
        foreach ($character in $Alphabet.ToCharArray()) {
            if ([char]::IsSurrogate($character) -or -not $seen.Add($character)) {
                throw 'Alphabet must contain unique characters and no UTF-16 surrogates.'
            }
        }
    }
    $state = New-SpsGeneratorState -Seed $Seed -Deterministic $PSBoundParameters.ContainsKey('Seed')
    for ($item = 0; $item -lt $Count; $item++) {
        switch ($Kind) {
            { $_ -in 'Bytes', 'Hex', 'Base64', 'Base64Url' } {
                $bytes = Get-SpsGeneratorByteBlock -State $state -Length $Length
                switch ($Kind) {
                    'Bytes' { Write-Output -NoEnumerate -InputObject $bytes }
                    'Hex' { [BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant() }
                    'Base64' { [Convert]::ToBase64String($bytes) }
                    'Base64Url' { [Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_') }
                }
            }
            'String' {
                $text = [Text.StringBuilder]::new($Length)
                for ($position = 0; $position -lt $Length; $position++) {
                    [void]$text.Append($Alphabet[[int](Get-SpsGeneratorIndex -State $state -UpperExclusive $Alphabet.Length)])
                }
                $text.ToString()
            }
            'Integer' { [long]($Minimum + (Get-SpsGeneratorIndex -State $state -UpperExclusive ($Maximum - $Minimum))) }
            'Double' {
                # Two unbiased words provide exactly 53 bits; the divisor excludes 1.
                $high = Get-SpsGeneratorIndex -State $state -UpperExclusive 67108864
                $low = Get-SpsGeneratorIndex -State $state -UpperExclusive 134217728
                ($high * 134217728.0 + $low) / 9007199254740992.0
            }
            'Boolean' { [bool](Get-SpsGeneratorIndex -State $state -UpperExclusive 2) }
            'Choice' { , ($Values[[int](Get-SpsGeneratorIndex -State $state -UpperExclusive $Values.Count)]) }
        }
    }
}

function New-SpsGuid {
    <#
    .SYNOPSIS
        Generate UUID v3/v4/v5/v7 or format an existing GUID.
    .DESCRIPTION
        Implements RFC 9562 network byte order, version and variant bits. V3 uses
        MD5 and v5 uses SHA-1 over namespace bytes followed by UTF-8 name bytes.
        These legacy hashes provide interoperable identifiers, not secure hashes.
        V4 uses random bits. V7 embeds Unix milliseconds and random bits; values
        within a millisecond are not guaranteed to be monotonic. Seeded v4/v7 are
        fixture identifiers and intentionally repeat for the same inputs.
    .PARAMETER Version
        UUID version: 3, 4 (default), 5, or 7.
    .PARAMETER Name
        Exact name for v3/v5. Empty is valid; no case or Unicode normalization.
    .PARAMETER Namespace
        Namespace GUID for v3/v5. Defaults to the standard DNS namespace.
        Use 6ba7b811-9dad-11d1-80b4-00c04fd430c8 for URL names.
    .PARAMETER Seed
        Optional deterministic seed for v4/v7; not accepted for v3/v5.
    .PARAMETER Timestamp
        V7 instant (DateTimeOffset), normally UTC now. An explicit value is
        required with Seed. Supply ISO 8601 text with Z or an explicit offset.
        Must fit the unsigned 48-bit Unix-millisecond field. Used for every item.
    .PARAMETER Count
        Number of GUIDs. V3/v5 repeat because their name and namespace are fixed.
    .PARAMETER Format
        D: hyphenated; N: 32 digits; B: braces; P: parentheses; X: hex structure;
        URN: urn:uuid: prefix. All are lowercase unless Uppercase is supplied.
    .PARAMETER Uppercase
        Uppercase the formatted output (including the URN prefix).
    .PARAMETER InputGuid
        Format this existing GUID instead of generating one; accepts pipeline input.
    .OUTPUTS
        System.String. One formatted GUID per item.
    .EXAMPLE
        New-SpsGuid -Version 5 -Name 'www.example.com'
    .EXAMPLE
        New-SpsGuid -Version 7 -Seed 'demo' -Timestamp '2026-01-01T00:00:00Z'
    .EXAMPLE
        [guid]::Empty | New-SpsGuid -Format B -Uppercase
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Emits data without changing external state.')]
    [CmdletBinding(DefaultParameterSetName = 'Generate')]
    param(
        [Parameter(ParameterSetName = 'Generate')][ValidateSet(3, 4, 5, 7)][int]$Version = 4,
        [Parameter(ParameterSetName = 'Generate')][AllowEmptyString()][string]$Name,
        [Parameter(ParameterSetName = 'Generate')][guid]$Namespace = '6ba7b810-9dad-11d1-80b4-00c04fd430c8',
        [Parameter(ParameterSetName = 'Generate')][AllowEmptyString()][string]$Seed,
        [Parameter(ParameterSetName = 'Generate')][DateTimeOffset]$Timestamp,
        [Parameter(ParameterSetName = 'Generate')][ValidateRange(0, 100000)][int]$Count = 1,
        [ValidateSet('D', 'N', 'B', 'P', 'X', 'URN')][string]$Format = 'D',
        [switch]$Uppercase,
        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'Format')][guid]$InputGuid
    )
    begin {
        if ($PSCmdlet.ParameterSetName -eq 'Generate') {
            $seeded = $PSBoundParameters.ContainsKey('Seed')
            if ($Version -in 3, 5) {
                if (-not $PSBoundParameters.ContainsKey('Name')) { throw 'UUID v3/v5 requires Name.' }
                if ($seeded) { throw 'UUID v3/v5 uses Name and Namespace, not Seed.' }
            }
            elseif ($PSBoundParameters.ContainsKey('Name') -or $PSBoundParameters.ContainsKey('Namespace')) {
                throw 'Name and Namespace are only supported for UUID v3/v5.'
            }
            if ($Version -ne 7 -and $PSBoundParameters.ContainsKey('Timestamp')) { throw 'Timestamp is only supported for UUID v7.' }
            if ($Version -eq 7) {
                if ($seeded -and -not $PSBoundParameters.ContainsKey('Timestamp')) { throw 'Seeded UUID v7 requires an explicit Timestamp.' }
                if (-not $PSBoundParameters.ContainsKey('Timestamp')) { $Timestamp = [DateTimeOffset]::UtcNow }
                $milliseconds = $Timestamp.ToUnixTimeMilliseconds()
                if ($milliseconds -lt 0 -or $milliseconds -gt 281474976710655L) { throw 'Timestamp is outside the UUID v7 range.' }
            }
            $state = New-SpsGeneratorState -Seed $Seed -Deterministic $seeded
        }
    }
    process {
        $iterations = if ($PSCmdlet.ParameterSetName -eq 'Format') { 1 } else { $Count }
        for ($item = 0; $item -lt $iterations; $item++) {
            if ($PSCmdlet.ParameterSetName -eq 'Format') { $guid = $InputGuid }
            else {
                if ($Version -in 3, 5) {
                    # Parse canonical hex, avoiding Guid.ToByteArray's mixed-endian fields.
                    $hex = $Namespace.ToString('N')
                    $namespaceBytes = [byte[]]::new(16)
                    for ($position = 0; $position -lt 16; $position++) {
                        $namespaceBytes[$position] = [Convert]::ToByte($hex.Substring($position * 2, 2), 16)
                    }
                    $hash = if ($Version -eq 3) { [Security.Cryptography.MD5]::Create() } else { [Security.Cryptography.SHA1]::Create() }
                    try { $bytes = [byte[]]($hash.ComputeHash([byte[]]($namespaceBytes + [Text.Encoding]::UTF8.GetBytes($Name)))[0..15]) }
                    finally { $hash.Dispose() }
                }
                else { $bytes = Get-SpsGeneratorByteBlock -State $state -Length 16 }
                if ($Version -eq 7) {
                    # Write the low 48 bits in network order; preserve 74 random bits.
                    for ($position = 0; $position -lt 6; $position++) {
                        $bytes[$position] = [byte](($milliseconds -shr (8 * (5 - $position))) -band 255)
                    }
                }
                $bytes[6] = [byte](($bytes[6] -band 15) -bor ($Version -shl 4))
                $bytes[8] = [byte](($bytes[8] -band 63) -bor 128)
                $guid = [guid]::ParseExact([BitConverter]::ToString($bytes).Replace('-', ''), 'N')
            }
            $result = if ($Format -eq 'URN') { 'urn:uuid:' + $guid.ToString('D') } else { $guid.ToString($Format) }
            if ($Uppercase) { $result.ToUpperInvariant() } else { $result }
        }
    }
}
