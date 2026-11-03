<#
.SYNOPSIS
    Preview or apply a guarded standard BitLocker management action.
.DESCRIPTION
    Performs a small, allowlisted set of native BitLocker volume actions. Every
    state change requires an elevated session, -Execute, the named confirmation
    token, and PowerShell confirmation. Use -WhatIf first. Recovery passwords
    are never created, displayed, stored, or written to this tool's report.
.PARAMETER Action
    The BitLocker action to perform: EnableTpm, Disable, Suspend, Resume,
    EnableAutoUnlock, DisableAutoUnlock, or RemoveProtector.
.PARAMETER MountPoint
    Local drive mount point to manage, such as C: or D:.
.PARAMETER KeyProtectorId
    Exact existing protector ID required only by RemoveProtector.
.PARAMETER EncryptionMethod
    Encryption method for EnableTpm. Existing encrypted volumes are not
    re-encrypted by this tool.
.PARAMETER UsedSpaceOnly
    Encrypt only used space when EnableTpm is selected.
.PARAMETER SkipHardwareTest
    Skip the BitLocker hardware test when EnableTpm is selected. Use only when
    the machine's TPM and boot configuration have already been verified.
.PARAMETER Execute
    Allow a state-changing action after all other execution guards pass.
.PARAMETER ConfirmationToken
    Required with -Execute. Must equal MANAGE_BITLOCKER.
.PARAMETER OutputJson
    Path for a non-sensitive applied-action result report. Previews do not write
    a report or otherwise change disk state.
.EXAMPLE
    pwsh ./windows/encryption/manage-bitlocker.ps1 -Action Suspend -MountPoint C: -WhatIf
.EXAMPLE
    pwsh ./windows/encryption/manage-bitlocker.ps1 -Action Resume -MountPoint C: -Execute -ConfirmationToken MANAGE_BITLOCKER
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)]
    [ValidateSet('EnableTpm', 'Disable', 'Suspend', 'Resume', 'EnableAutoUnlock', 'DisableAutoUnlock', 'RemoveProtector')]
    [string]$Action,

    [Parameter(Mandatory)]
    [ValidatePattern('^[A-Za-z]:\\?$')]
    [string]$MountPoint,

    [string]$KeyProtectorId = '',

    [ValidateSet('XtsAes128', 'XtsAes256')]
    [string]$EncryptionMethod = 'XtsAes256',

    [switch]$UsedSpaceOnly,
    [switch]$SkipHardwareTest,
    [switch]$Execute,
    [string]$ConfirmationToken = '',
    [string]$OutputJson = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
    throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'manage-bitlocker/bitlocker-management-result.json' }
Initialize-SpsTool -ScriptPath $PSCommandPath

#region Shared helpers

<#!
.SYNOPSIS
    Checks whether the current PowerShell session is elevated.
#>
function Test-IsAdministrator {
	$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
	$principal = [Security.Principal.WindowsPrincipal]::new($identity)
	return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

<#!
.SYNOPSIS
    Returns the unique BitLocker protector types in a safe, non-sensitive summary.
#>
function Get-SafeProtectorTypes {
	param([object[]]$KeyProtector)

	# Protector IDs and recovery passwords are sensitive operational material.
	return @($KeyProtector | ForEach-Object { [string]$_.KeyProtectorType } | Sort-Object -Unique) -join ';'
}

<#!
.SYNOPSIS
    Reads the live BitLocker volume state without being affected by an outer WhatIf.
#>
function Get-ManagedBitLockerVolume {
	param([Parameter(Mandatory)][string]$TargetMountPoint)

	# Get-BitLockerVolume consults $WhatIfPreference internally on some Windows
	# builds. A parent preview must still read the real target without changing it.
	$originalWhatIfPreference = $global:WhatIfPreference
	try {
		$global:WhatIfPreference = $false
		return Get-BitLockerVolume -MountPoint $TargetMountPoint -ErrorAction Stop
	}
	finally {
		$global:WhatIfPreference = $originalWhatIfPreference
	}
}

<#!
.SYNOPSIS
    Counts BitLocker protectors of a specific type.
#>
function Get-ProtectorTypeCount {
	param(
		[Parameter(Mandatory)][object[]]$KeyProtector,
		[Parameter(Mandatory)][string]$ProtectorType
	)

	return @($KeyProtector | Where-Object { [string]$_.KeyProtectorType -eq $ProtectorType }).Count
}

#endregion Shared helpers

#region Validation

# Guard rails keep the tool narrow and safe: only allow a small set of operations,
# require explicit confirmation for any state change, and reject risky combinations.

if ($Action -eq 'RemoveProtector' -and [string]::IsNullOrWhiteSpace($KeyProtectorId)) {
	throw 'RemoveProtector requires an exact -KeyProtectorId. Inspect the volume in Windows BitLocker management first.'
}
if ($Action -ne 'RemoveProtector' -and -not [string]::IsNullOrWhiteSpace($KeyProtectorId)) {
	throw '-KeyProtectorId is only valid with RemoveProtector.'
}
if ($Action -ne 'EnableTpm' -and ($PSBoundParameters.ContainsKey('EncryptionMethod') -or $UsedSpaceOnly -or $SkipHardwareTest)) {
	throw '-EncryptionMethod, -UsedSpaceOnly, and -SkipHardwareTest are only valid with EnableTpm.'
}

foreach ($commandName in 'Get-BitLockerVolume', 'Enable-BitLocker', 'Disable-BitLocker', 'Suspend-BitLocker', 'Resume-BitLocker', 'Enable-BitLockerAutoUnlock', 'Disable-BitLockerAutoUnlock', 'Remove-BitLockerKeyProtector') {
	if (-not (Get-Command -Name $commandName -ErrorAction SilentlyContinue)) {
		throw "Required BitLocker command '$commandName' is unavailable. Run this tool on a supported Windows edition."
	}
}

$normalizedMountPoint = $MountPoint.TrimEnd('\\')
$volume = Get-ManagedBitLockerVolume -TargetMountPoint $normalizedMountPoint

if ($Action -eq 'EnableTpm' -and [string]$volume.VolumeType -ne 'OperatingSystem') {
	throw 'EnableTpm is limited to the operating-system volume. Configure a securely backed-up protector through Windows BitLocker management before enabling a data volume.'
}

if ($Action -eq 'EnableTpm' -and (Get-ProtectorTypeCount -KeyProtector @($volume.KeyProtector) -ProtectorType 'RecoveryPassword') -eq 0) {
	throw 'EnableTpm requires an existing RecoveryPassword protector. Create and securely back up recovery material through Windows BitLocker management before enabling encryption.'
}

if ($Action -in @('EnableAutoUnlock', 'DisableAutoUnlock') -and [string]$volume.VolumeType -eq 'OperatingSystem') {
	throw 'Auto-unlock is for data volumes and cannot be changed on the operating-system volume.'
}

if ($Action -eq 'RemoveProtector') {
	$matchingProtectors = @($volume.KeyProtector | Where-Object { [string]$_.KeyProtectorId -eq $KeyProtectorId })
	if ($matchingProtectors.Count -ne 1) { throw 'The requested KeyProtectorId was not found exactly once on the selected volume.' }
	if (@($volume.KeyProtector).Count -le 1) { throw 'Refusing to remove the only protector on a volume.' }

	if ([string]$matchingProtectors[0].KeyProtectorType -eq 'RecoveryPassword' -and (Get-ProtectorTypeCount -KeyProtector @($volume.KeyProtector) -ProtectorType 'RecoveryPassword') -le 1) {
		throw 'Refusing to remove the only recovery-password protector. Create and securely back up a replacement first.'
	}
}

#endregion Validation

#region Execution planning

$operation = switch ($Action) {
	'EnableTpm' { 'Enable BitLocker with the TPM protector' }
	'Disable' { 'Disable BitLocker and begin decryption' }
	'Suspend' { 'Suspend BitLocker protection until the next restart' }
	'Resume' { 'Resume BitLocker protection' }
	'EnableAutoUnlock' { 'Enable BitLocker auto-unlock' }
	'DisableAutoUnlock' { 'Disable BitLocker auto-unlock' }
	'RemoveProtector' { 'Remove the selected BitLocker protector' }
}

# Guarded Execution
$preview = -not $PSCmdlet.ShouldProcess($normalizedMountPoint, $operation)
if (-not $preview) {
	if (-not $Execute -or $ConfirmationToken -cne 'MANAGE_BITLOCKER') {
		throw 'Execution requires -Execute and -ConfirmationToken MANAGE_BITLOCKER. Use -WhatIf to preview.'
	}
	if (-not (Test-IsAdministrator)) {
		throw 'Administrator rights are required. Relaunch PowerShell as Administrator or use -WhatIf.'
	}

	switch ($Action) {
		'EnableTpm' {
			$enableParameters = @{ MountPoint = $normalizedMountPoint; TpmProtector = $true; EncryptionMethod = $EncryptionMethod; ErrorAction = 'Stop' }
			if ($UsedSpaceOnly) { $enableParameters.UsedSpaceOnly = $true }
			if ($SkipHardwareTest) { $enableParameters.SkipHardwareTest = $true }
			Enable-BitLocker @enableParameters | Out-Null
		}
		'Disable' { Disable-BitLocker -MountPoint $normalizedMountPoint -ErrorAction Stop | Out-Null }
		'Suspend' { Suspend-BitLocker -MountPoint $normalizedMountPoint -RebootCount 1 -ErrorAction Stop | Out-Null }
		'Resume' { Resume-BitLocker -MountPoint $normalizedMountPoint -ErrorAction Stop | Out-Null }
		'EnableAutoUnlock' { Enable-BitLockerAutoUnlock -MountPoint $normalizedMountPoint -ErrorAction Stop | Out-Null }
		'DisableAutoUnlock' { Disable-BitLockerAutoUnlock -MountPoint $normalizedMountPoint -ErrorAction Stop | Out-Null }
		'RemoveProtector' { Remove-BitLockerKeyProtector -MountPoint $normalizedMountPoint -KeyProtectorId $KeyProtectorId -ErrorAction Stop | Out-Null }
	}
}

#endregion Execution planning

# Result Serialization
$postActionVolume = Get-ManagedBitLockerVolume -TargetMountPoint $normalizedMountPoint
$result = [PSCustomObject]@{
    SchemaVersion       = '1.0'
    Tool                = 'manage-bitlocker'
    GeneratedAt         = [DateTime]::UtcNow.ToString('o')
    ComputerName        = $env:COMPUTERNAME
    MountPoint          = $normalizedMountPoint
    Action              = $Action
    Result              = if ($preview) { 'Preview' } else { 'Applied' }
    VolumeStatus        = [string]$postActionVolume.VolumeStatus
    ProtectionStatus    = [string]$postActionVolume.ProtectionStatus
    EncryptionPercent   = [int]$postActionVolume.EncryptionPercentage
    AutoUnlockEnabled   = [string]$postActionVolume.AutoUnlockEnabled
    ProtectorTypes      = Get-SafeProtectorTypes -KeyProtector @($postActionVolume.KeyProtector)
    Verification        = 'Run get-bitlocker-status.ps1 after the operation completes; encryption and decryption can continue in the background.'
}
if (-not $preview) {
    $outputDirectory = Split-Path -Parent $OutputJson
    if ($outputDirectory -and -not (Test-Path -LiteralPath $outputDirectory -PathType Container)) {
        New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
    }
    $result | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $OutputJson -Encoding utf8
}
Write-Host "BitLocker $($result.Result.ToLowerInvariant()): $Action on $normalizedMountPoint.$(if (-not $preview) { " Report: $OutputJson" })" -ForegroundColor $(if ($preview) { 'Yellow' } else { 'Green' })
$result | Select-Object MountPoint, Action, Result, VolumeStatus, ProtectionStatus, EncryptionPercent, AutoUnlockEnabled, ProtectorTypes | Format-List
