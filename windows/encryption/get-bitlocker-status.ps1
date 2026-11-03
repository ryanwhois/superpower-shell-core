<#
.SYNOPSIS
    Reports whether local volumes are BitLocker-capable and whether protection is enabled.

.DESCRIPTION
    Queries the Windows BitLocker provider without changing encryption state,
    recovery keys, or protectors. The script writes a compact CSV and a detailed
    JSON snapshot that can be used as a baseline before a supported BitLocker UI
    change is made.

.PARAMETER MountPoint
    One or more volume mount points to inspect. If omitted, all volumes returned
    by Get-BitLockerVolume are evaluated.

.PARAMETER OutputJson
    Optional destination for the detailed JSON report.

.PARAMETER OutputCsv
    Optional destination for the CSV summary report.

.EXAMPLE
    .\get-bitlocker-status.ps1 -MountPoint 'C:'

.EXAMPLE
    .\get-bitlocker-status.ps1 -MountPoint 'C:','D:' -OutputJson '.\bitlocker.json' -OutputCsv '.\bitlocker.csv'
#>
param(
	[string[]]$MountPoint = @(),
	[string]$OutputJson = $null,
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Shared runtime setup.
$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)

if (-not $PSBoundParameters.ContainsKey('OutputJson')) {
	$OutputJson = Resolve-SpsToolOutputPath -RelativePath 'get-bitlocker-status/bitlocker-status.json'
}
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) {
	$OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'get-bitlocker-status/bitlocker-status.csv'
}

Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputJson, $OutputCsv)

function Get-ProtectorTypes {
	param(
		[AllowNull()]
		[object[]]$KeyProtector
	)

	# Recovery passwords and protector IDs are intentionally excluded from the
	# report so the output does not persist sensitive BitLocker material.
	$types = @($KeyProtector | ForEach-Object {
			if ($null -ne $_ -and $null -ne $_.KeyProtectorType) {
				[string]$_.KeyProtectorType
			}
		} | Sort-Object -Unique)

	return ($types -join ';')
}

function ConvertTo-BitLockerRecord {
	param(
		[Parameter(Mandatory)]
		[object]$Volume
	)

	$encryptionPercent = 0
	if ($null -ne $Volume.EncryptionPercentage -and $Volume.EncryptionPercentage -is [int] -or $Volume.EncryptionPercentage -is [long] -or $Volume.EncryptionPercentage -is [double] -or $Volume.EncryptionPercentage -is [decimal]) {
		$encryptionPercent = [int]$Volume.EncryptionPercentage
	}

	return [PSCustomObject]@{
		MountPoint        = (@($Volume.MountPoint) -join ';')
		VolumeType        = [string]$Volume.VolumeType
		VolumeStatus      = [string]$Volume.VolumeStatus
		ProtectionStatus  = [string]$Volume.ProtectionStatus
		LockStatus        = [string]$Volume.LockStatus
		EncryptionPercent = $encryptionPercent
		EncryptionMethod  = [string]$Volume.EncryptionMethod
		AutoUnlockEnabled = [string]$Volume.AutoUnlockEnabled
		ProtectorTypes    = Get-ProtectorTypes -KeyProtector @($Volume.KeyProtector)
	}
}

# Capability detection: the script only reads encrypted volume metadata and does
# not perform configuration actions.
$bitLockerCommand = Get-Command -Name Get-BitLockerVolume -ErrorAction SilentlyContinue
$records = @()
$queryError = $null

if ($null -ne $bitLockerCommand) {
    try {
        $volumes = if ($MountPoint.Count -gt 0) {
            foreach ($targetMountPoint in $MountPoint) {
                Get-BitLockerVolume -MountPoint $targetMountPoint -ErrorAction Stop
            }
        }
        else {
            Get-BitLockerVolume -ErrorAction Stop
        }

        $records = @($volumes | ForEach-Object {
                ConvertTo-BitLockerRecord -Volume $_
            })
    }
    catch {
        # Even on Home editions or constrained sessions, a failed query is still
        # useful as a diagnostic artifact when a user is establishing a baseline.
        $queryError = $_.Exception.Message
    }
}
else {
    $queryError = 'Get-BitLockerVolume is unavailable. Install a supported Windows edition or run the command on a BitLocker-capable host.'
}

$result = [PSCustomObject]@{
    SchemaVersion      = '1.0'
    Tool               = 'get-bitlocker-status'
    GeneratedAt        = [DateTime]::UtcNow.ToString('o')
    ComputerName       = $env:COMPUTERNAME
    BitLockerAvailable = ($null -ne $bitLockerCommand)
    QuerySucceeded     = [string]::IsNullOrWhiteSpace($queryError)
    QueryError         = $queryError
    Volumes            = @($records)
}

$result | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $OutputJson -Encoding utf8
@($records) | Export-Csv -LiteralPath $OutputCsv -NoTypeInformation

if ($result.QuerySucceeded) {
    Write-Host "BitLocker status exported to $OutputJson and $OutputCsv" -ForegroundColor Green
    $records | Format-Table -AutoSize MountPoint, VolumeType, VolumeStatus, ProtectionStatus, LockStatus, EncryptionPercent, EncryptionMethod, ProtectorTypes
}
else {
    Write-Warning "BitLocker status could not be queried: $queryError"
}
