<#
.SYNOPSIS
    Determine whether folders reside on BitLocker-protected volumes.

.DESCRIPTION
    BitLocker encrypts volumes rather than individual folders. This read-only
    diagnostic resolves each folder to its containing volume and reports the
    volume's BitLocker protection state. It never attempts per-folder encryption.

.PARAMETER FolderPath
    One or more existing folders to evaluate. The current working directory is
    used when this parameter is omitted.

.PARAMETER OutputJson
    Path for the detailed JSON report.

.PARAMETER OutputCsv
    Path for the tabular folder report.

.EXAMPLE
    .\test-bitlocker-folder-status.ps1 -FolderPath 'C:\Users\Public', 'D:\Backups'
#>
param(
	[string[]]$FolderPath = @((Get-Location).Path),
	[string]$OutputJson = $null,
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Shared SPS runtime and output helpers.
$toolRuntimePath = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)

if (-not $PSBoundParameters.ContainsKey('OutputJson')) {
	$OutputJson = Resolve-SpsToolOutputPath -RelativePath 'test-bitlocker-folder-status/bitlocker-folder-status.json'
}
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) {
	$OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'test-bitlocker-folder-status/bitlocker-folder-status.csv'
}

Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputJson, $OutputCsv)

function Get-FolderBitLockerRecord {
	<#
    .SYNOPSIS
        Resolves a folder to its containing volume and reports the volume's BitLocker status.

    .DESCRIPTION
        This helper evaluates a single folder and returns a structured record that
        identifies the folder, its volume root, and the relevant BitLocker state.
        It deliberately avoids changing encryption settings.

    .PARAMETER Path
        The folder to evaluate.

    .PARAMETER BitLockerAvailable
        Indicates whether the host exposes Get-BitLockerVolume.
    #>
	param(
		[Parameter(Mandatory)][string]$Path,
		[bool]$BitLockerAvailable
	)

	$item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
	if (-not $item.PSIsContainer) {
		throw "FolderPath is not a directory: $Path"
	}

	$resolvedPath = $item.FullName
	$volumeRoot = [System.IO.Path]::GetPathRoot($resolvedPath)
	$protectionStatus = 'NotEvaluated'
	$volumeStatus = 'NotEvaluated'
	$encryptionPercent = $null
	$assessment = 'Unknown'
	$detail = $null

	if ([string]::IsNullOrWhiteSpace($volumeRoot) -or $volumeRoot.StartsWith('\\')) {
		# UNC paths are remote shares. Their encryption state is controlled by the server,
		# not by this local host's BitLocker configuration.
		$assessment = 'RemoteOrUnknownVolume'
		$detail = 'The folder is on a network or unresolved path, not a local BitLocker volume.'
	}
	elseif (-not $BitLockerAvailable) {
		$assessment = 'BitLockerUnavailable'
		$detail = 'Get-BitLockerVolume is unavailable on this host.'
	}
	else {
		try {
			$volume = Get-BitLockerVolume -MountPoint $volumeRoot -ErrorAction Stop
			$protectionStatus = [string]$volume.ProtectionStatus
			$volumeStatus = [string]$volume.VolumeStatus
			$encryptionPercent = if ($null -ne $volume.EncryptionPercentage) {
				[int]$volume.EncryptionPercentage
			}
			else {
				$null
			}

			if ($volume.ProtectionStatus -eq 'On' -and $volume.VolumeStatus -eq 'FullyEncrypted') {
				$assessment = 'ProtectedByBitLocker'
			}
			else {
				$assessment = 'NotFullyProtectedByBitLocker'
			}
		}
		catch {
			$assessment = 'VolumeQueryFailed'
			$detail = $_.Exception.Message
		}
	}

	return [PSCustomObject]@{
		FolderPath        = $resolvedPath
		VolumeRoot        = $volumeRoot
		ProtectionStatus  = $protectionStatus
		VolumeStatus      = $volumeStatus
		EncryptionPercent = $encryptionPercent
		Assessment        = $assessment
		Detail            = $detail
	}
}

# Evaluate each requested folder and capture a portable record for every result.
$bitLockerAvailable = $null -ne (Get-Command -Name Get-BitLockerVolume -ErrorAction SilentlyContinue)
$records = foreach ($path in $FolderPath) {
	try {
		Get-FolderBitLockerRecord -Path $path -BitLockerAvailable $bitLockerAvailable
	}
	catch {
		[PSCustomObject]@{
			FolderPath        = $path
			VolumeRoot        = $null
			ProtectionStatus  = 'NotEvaluated'
			VolumeStatus      = 'NotEvaluated'
			EncryptionPercent = $null
			Assessment        = 'FolderUnavailable'
			Detail            = $_.Exception.Message
		}
	}
}

$result = [PSCustomObject]@{
	SchemaVersion      = '1.0'
	Tool               = 'test-bitlocker-folder-status'
	GeneratedAt        = [DateTime]::UtcNow.ToString('o')
	ComputerName       = $env:COMPUTERNAME
	BitLockerAvailable = $bitLockerAvailable
	Folders            = @($records)
}

$result | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $OutputJson -Encoding utf8
@($records) | Export-Csv -LiteralPath $OutputCsv -NoTypeInformation

Write-Host "BitLocker folder status exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$records | Format-Table -AutoSize FolderPath, VolumeRoot, ProtectionStatus, VolumeStatus, EncryptionPercent, Assessment
