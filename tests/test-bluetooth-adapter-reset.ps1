<#
.SYNOPSIS
    Validate safe Bluetooth adapter reset behavior.
.DESCRIPTION
    Uses mocked PnP commands to confirm physical-adapter discovery, WhatIf
    behavior, result output, and protection against changing non-Bluetooth PnP
    devices. No hardware state is changed by this test.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$resetScript = Join-Path $repoRoot 'windows/bluetooth/reset-bluetooth-adapter.ps1'
$script:disableCalls = 0
$script:enableCalls = 0

function global:Get-PnpDevice {
	param(
		[string]$Class,
		[string]$InstanceId,
		[Parameter(ValueFromRemainingArguments)][object[]]$RemainingArguments
	)

	$devices = @(
		[PSCustomObject]@{ Class = 'Bluetooth'; FriendlyName = 'Mock Bluetooth Adapter'; InstanceId = 'USB\VID_1234&PID_5678\ADAPTER'; Status = 'OK' },
		[PSCustomObject]@{ Class = 'Bluetooth'; FriendlyName = 'Mock Paired Headset'; InstanceId = 'BTHENUM\DEV_001122334455'; Status = 'OK' },
		[PSCustomObject]@{ Class = 'Net'; FriendlyName = 'Mock Ethernet Adapter'; InstanceId = 'PCI\VEN_1234&DEV_5678'; Status = 'OK' }
	)

	if ($InstanceId) {
		return $devices | Where-Object InstanceId -EQ $InstanceId
	}

	return $devices | Where-Object Class -EQ $Class
}

function global:Get-CimInstance {
	param(
		[string]$ClassName,
		[string]$Filter,
		[Parameter(ValueFromRemainingArguments)][object[]]$RemainingArguments
	)

	return [PSCustomObject]@{ DeviceID = 'USB\VID_1234&PID_5678\ADAPTER'; Service = 'BTHUSB' }
}

function global:Disable-PnpDevice {
	param(
		[string]$InstanceId,
		[switch]$Confirm,
		[Parameter(ValueFromRemainingArguments)][object[]]$RemainingArguments
	)
	$script:disableCalls++
}

function global:Enable-PnpDevice {
	param(
		[string]$InstanceId,
		[switch]$Confirm,
		[Parameter(ValueFromRemainingArguments)][object[]]$RemainingArguments
	)
	$script:enableCalls++
}

$preview = @(. $resetScript -Name '*Mock*' -WhatIf -PassThru)
if ($preview.Count -ne 1) {
	throw "Expected one physical adapter preview; received $($preview.Count)."
}
if ($preview[0].InstanceId -ne 'USB\VID_1234&PID_5678\ADAPTER' -or $preview[0].Result -ne 'Preview') {
	throw 'The reset preview did not select and describe the expected physical adapter.'
}
if ($script:disableCalls -ne 0 -or $script:enableCalls -ne 0) {
	throw 'WhatIf invoked a PnP state-changing command.'
}

$nonBluetoothRejected = $false
try {
	. $resetScript -InstanceId 'PCI\VEN_1234&DEV_5678' -WhatIf -ErrorAction Stop | Out-Null
}
catch {
	$nonBluetoothRejected = $_.Exception.Message -match 'not in the Bluetooth class'
}
if (-not $nonBluetoothRejected) {
	throw 'An explicitly selected non-Bluetooth PnP device was not rejected.'
}

Write-Host 'Bluetooth adapter reset checks passed.' -ForegroundColor Green
