<#
.SYNOPSIS
    Run one guarded repair for an exact Windows peripheral or support component.
.DESCRIPTION
    Resets or enables one exact PnP peripheral, scans for hardware changes, or
    restarts the HID service. All actions honor WhatIf/Confirm and require
    elevation only after approval. Device reset always attempts re-enable from a
    finally block. USB hubs/controllers and the last healthy keyboard or mouse
    are protected from accidental reset.
.PARAMETER Action
    ResetDevice, EnableDevice, RescanDevices, or RestartHidService.
.PARAMETER InstanceId
    Exact PnP instance ID required for ResetDevice and EnableDevice.
.PARAMETER DelaySeconds
    Seconds between disabling and re-enabling a device.
.PARAMETER RecoveryTimeoutSeconds
    Seconds to wait for a repaired device to report OK.
.PARAMETER AllowSoleInputDevice
    Explicitly permit reset of the final healthy Keyboard or Mouse class device.
.PARAMETER PassThru
    Return the repair result object.
.PARAMETER WhatIf
    Preview the guarded module repair without changing device or service state.
.PARAMETER Confirm
    Request or suppress the module's high-impact confirmation prompt.
.EXAMPLE
    sps repair-peripheral-device -Action ResetDevice -InstanceId 'HID\VID_1234&PID_5678\1' -WhatIf
.EXAMPLE
    sps repair-peripheral-device -Action RescanDevices -Confirm:$false -PassThru
.EXAMPLE
    pwsh ./windows/peripherals/repair-peripheral-device.ps1 -Action RestartHidService -WhatIf
#>
[CmdletBinding()]
param(
	[Parameter(Mandatory)]
	[ValidateSet('ResetDevice', 'EnableDevice', 'RescanDevices', 'RestartHidService')]
	[string]$Action,
	[string]$InstanceId,
	[ValidateRange(0, 30)]
	[int]$DelaySeconds = 2,
	[ValidateRange(0, 120)]
	[int]$RecoveryTimeoutSeconds = 15,
	[switch]$AllowSoleInputDevice,
	[switch]$PassThru,
	[switch]$WhatIf,
	[switch]$Confirm
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
Initialize-SpsTool -ScriptPath $PSCommandPath

$windowsOutputFormatterPath = Join-Path $PSScriptRoot '..\utils\windows-output.ps1'
if (-not (Test-Path -LiteralPath $windowsOutputFormatterPath -PathType Leaf)) {
	throw "Shared Windows console formatter not found: $windowsOutputFormatterPath"
}
. (Resolve-Path -LiteralPath $windowsOutputFormatterPath)

$modulePath = Join-Path $PSScriptRoot 'SuperpowerShell.Peripherals.psd1'
Assert-SpsPackageFile -Path $modulePath
Assert-SpsPackageFile -Path (Join-Path $PSScriptRoot 'SuperpowerShell.Peripherals.psm1')
Import-Module $modulePath -Force -ErrorAction Stop

[WindowsConsoleFormatter]::WriteBanner(
	'Superpower Shell · Peripheral Repair',
	@(
		"Action: $Action",
		'Every state change supports WhatIf and requires Administrator rights.',
		'Use an exact PnP instance ID for device actions.'
	)
)

# Guarded Repair Dispatch
# Forward preview and confirmation explicitly because the reusable module owns
# ShouldProcess. This avoids nested script/module preference ambiguity.
$repairParameters = @{
	Action                    = $Action
	InstanceId                = $InstanceId
	DelaySeconds              = $DelaySeconds
	RecoveryTimeoutSeconds    = $RecoveryTimeoutSeconds
	AllowSoleInputDevice      = $AllowSoleInputDevice
}
if ($WhatIf) {
	$repairParameters.WhatIf = $true
}
if ($PSBoundParameters.ContainsKey('Confirm')) {
	$repairParameters.Confirm = [bool]$Confirm
}

$result = Invoke-SpsPeripheralRepair @repairParameters

$color = if ($result.Result -eq 'Repaired') { [ConsoleColor]::Green } elseif ($result.Result -eq 'Preview') { [ConsoleColor]::Yellow } else { [ConsoleColor]::DarkYellow }
$statusSuffix = if ([string]::IsNullOrWhiteSpace([string]$result.CurrentStatus)) { '' } else { " ($($result.CurrentStatus))" }
[WindowsConsoleFormatter]::WriteLine("$($result.Action): $($result.Result)$statusSuffix", $color, $false)
[WindowsConsoleFormatter]::WriteLine($result.Details, [ConsoleColor]::Gray, $false)

if ($PassThru) {
	$result
}
