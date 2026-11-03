<#
.SYNOPSIS
    Run a non-destructive BitLocker readiness check for a local volume.

.DESCRIPTION
    Queries the BitLocker volume metadata for a given local mount point and
    reports whether the volume is fully encrypted and protection is enabled.
    This script does not enable, suspend, disable, or otherwise alter BitLocker.

.PARAMETER MountPoint
    Local drive mount point to test, such as C: or D:.

.PARAMETER OutputJson
    Path for the readiness report.

.EXAMPLE
    .\test-bitlocker-readiness.ps1 -MountPoint 'C:'
#>
param(
    [ValidatePattern('^[A-Za-z]:\\?$')]
    [string]$MountPoint = 'C:',
    [string]$OutputJson = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# -----------------------------------------------------------------------------
# Shared tool bootstrap
# -----------------------------------------------------------------------------
$toolRuntimePath = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
    throw "Shared tool runtime not found: $toolRuntimePath"
}

. (Resolve-Path -LiteralPath $toolRuntimePath)

if (-not $PSBoundParameters.ContainsKey('OutputJson')) {
    $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'test-bitlocker-readiness/bitlocker-readiness.json'
}

Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputJson)

# -----------------------------------------------------------------------------
# BitLocker readiness query
# -----------------------------------------------------------------------------
$bitLockerCommand = Get-Command -Name Get-BitLockerVolume -ErrorAction SilentlyContinue
$drivePath = "$($MountPoint.TrimEnd(':')):\"
$driveExists = Test-Path -LiteralPath $drivePath -PathType Container
$volume = $null
$queryError = $null

if ($null -eq $bitLockerCommand) {
    $queryError = 'Get-BitLockerVolume is unavailable on this host.'
}
elseif (-not $driveExists) {
    $queryError = "The requested mount point does not exist: $MountPoint"
}
else {
    try {
        $volume = Get-BitLockerVolume -MountPoint $MountPoint -ErrorAction Stop
    }
    catch {
        $queryError = $_.Exception.Message
    }
}

# -----------------------------------------------------------------------------
# Result interpretation
# -----------------------------------------------------------------------------
if ($null -ne $volume) {
    $protectionStatus = [string]$volume.ProtectionStatus
    $volumeStatus = [string]$volume.VolumeStatus
    $encryptionPercent = [int]$volume.EncryptionPercentage
}
else {
    $protectionStatus = $null
    $volumeStatus = $null
    $encryptionPercent = $null
}

$readiness = switch -Regex ($true) {
    ($null -ne $volume -and $volume.ProtectionStatus -eq 'On' -and $volume.VolumeStatus -eq 'FullyEncrypted') {
        'Protected'
    }
    ($null -ne $volume) {
        'NeedsAttention'
    }
    default {
        'CannotAssess'
    }
}

$recommendedAction = switch ($readiness) {
    'Protected' { 'NoActionRequired' }
    'NeedsAttention' { 'ReviewBitLockerSettings' }
    default { 'ResolveCapabilityOrVolumeAccess' }
}

$result = [PSCustomObject]@{
    SchemaVersion      = '1.0'
    Tool               = 'test-bitlocker-readiness'
    GeneratedAt        = [DateTime]::UtcNow.ToString('o')
    ComputerName       = $env:COMPUTERNAME
    MountPoint         = $MountPoint
    BitLockerAvailable = ($null -ne $bitLockerCommand)
    DriveExists        = $driveExists
    Readiness          = $readiness
    ProtectionStatus   = $protectionStatus
    VolumeStatus       = $volumeStatus
    EncryptionPercent  = $encryptionPercent
    RecommendedAction  = $recommendedAction
    QueryError         = $queryError
}

# -----------------------------------------------------------------------------
# Emit report
# -----------------------------------------------------------------------------
$result | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $OutputJson -Encoding utf8

$severity = if ($readiness -eq 'Protected') { 'Green' } else { 'Yellow' }
Write-Host "BitLocker readiness: $($result.Readiness). Report: $OutputJson" -ForegroundColor $severity

$result |
    Select-Object MountPoint, BitLockerAvailable, DriveExists, Readiness, ProtectionStatus, VolumeStatus, EncryptionPercent, RecommendedAction |
    Format-List
