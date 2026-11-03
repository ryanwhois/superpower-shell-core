<#
.SYNOPSIS
    Validate reusable peripheral diagnostics and guarded repair behavior.
.DESCRIPTION
    Exercises pure record/event classification and module-scoped PnP mocks.
    The test verifies WhatIf, exact-target validation, sole-input protection,
    and guaranteed device re-enable behavior without touching real hardware.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$modulePath = Join-Path $repoRoot 'windows/peripherals/SuperpowerShell.Peripherals.psd1'

function Assert-PeripheralTest {
	param(
		[Parameter(Mandatory)][bool]$Condition,
		[Parameter(Mandatory)][string]$Message
	)

	if (-not $Condition) {
		throw $Message
	}
}

try {
	$manifest = Test-ModuleManifest -Path $modulePath
	Assert-PeripheralTest -Condition ($manifest.Version -eq [version]'1.0.0') -Message 'Peripheral module manifest version is incorrect.'
	$module = Import-Module $modulePath -Force -PassThru

	$requiredExports = @(
		'ConvertTo-SpsPeripheralEventRecord',
		'ConvertTo-SpsPeripheralRecord',
		'Get-SpsPeripheralDiagnosticReport',
		'Get-SpsPeripheralDevice',
		'Get-SpsPeripheralEvent',
		'Invoke-SpsPeripheralRepair'
	)
	foreach ($commandName in $requiredExports) {
		Assert-PeripheralTest -Condition ($null -ne (Get-Command -Name $commandName -Module $module.Name -ErrorAction SilentlyContinue)) -Message "Missing exported peripheral command '$commandName'."
	}

	# Device Record Classification
	$errorDevice = [pscustomobject]@{
		Class        = 'Mouse'
		FriendlyName = 'Mock USB Mouse'
		InstanceId   = 'HID\VID_1234&PID_5678\MOUSE'
		Status       = 'Error'
	}
	$errorCim = [pscustomobject]@{
		DeviceID               = $errorDevice.InstanceId
		ConfigManagerErrorCode = 43
		Present                = $true
		Manufacturer           = 'Mock Hardware'
		Service                = 'mouhid'
	}
	$propertyMap = @{
		'DEVPKEY_Device_DriverProvider' = 'Mock Driver Provider'
		'DEVPKEY_Device_DriverVersion'  = '1.2.3.4'
	}
	$errorRecord = ConvertTo-SpsPeripheralRecord -Device $errorDevice -CimEntity $errorCim -PropertyMap $propertyMap
	Assert-PeripheralTest -Condition ($errorRecord.Health -eq 'Error') -Message 'Problem code 43 was not classified as an error.'
	Assert-PeripheralTest -Condition ($errorRecord.Recommendation -match 'repair-peripheral-device.+-WhatIf') -Message 'Error record did not provide a preview-first repair command.'
	Assert-PeripheralTest -Condition ($errorRecord.DriverVersion -eq '1.2.3.4') -Message 'Driver metadata was not preserved.'

	$disconnectedCim = [pscustomobject]@{
		DeviceID               = 'USB\VID_1234&PID_5678\GONE'
		ConfigManagerErrorCode = 45
		Present                = $false
	}
	$disconnectedRecord = ConvertTo-SpsPeripheralRecord `
		-Device ([pscustomobject]@{ Class = 'USBDevice'; FriendlyName = 'Mock Disconnected Device'; InstanceId = $disconnectedCim.DeviceID; Status = 'Unknown' }) `
		-CimEntity $disconnectedCim
	Assert-PeripheralTest -Condition ($disconnectedRecord.Health -eq 'Disconnected') -Message 'Problem code 45 was not classified as disconnected.'

	# Event Classification
	$driverCrash = ConvertTo-SpsPeripheralEventRecord -PeripheralEvent ([pscustomobject]@{
		Id               = 10121
		ProviderName     = 'Microsoft-Windows-DriverFrameworks-UserMode'
		LevelDisplayName = 'Critical'
		TimeCreated      = [DateTime]::UtcNow
		Message          = 'A runtime failure has occurred in user-mode driver AppleUsbFilter.dll and the hosting process has been terminated.'
	})
	Assert-PeripheralTest -Condition ($driverCrash.Severity -eq 'Critical') -Message 'DriverFrameworks crash was not classified as critical.'
	Assert-PeripheralTest -Condition ($driverCrash.Driver -eq 'AppleUsbFilter.dll') -Message 'Crashing driver name was not extracted.'
	Assert-PeripheralTest -Condition ($driverCrash.Recommendation -match 'Apple Mobile Device Support') -Message 'Apple driver crash recommendation is incomplete.'

	$bluetoothInfo = ConvertTo-SpsPeripheralEventRecord -PeripheralEvent ([pscustomobject]@{
		Id               = 18
		ProviderName     = 'BTHUSB'
		LevelDisplayName = 'Information'
		TimeCreated      = [DateTime]::UtcNow
		Message          = 'Windows cannot store Bluetooth authentication codes on the local adapter.'
	})
	Assert-PeripheralTest -Condition ($bluetoothInfo.Severity -eq 'Information') -Message 'BTHUSB event 18 should remain informational.'
	Assert-PeripheralTest -Condition ($bluetoothInfo.Recommendation -match 'pre-boot') -Message 'BTHUSB event 18 guidance should explain its pre-boot scope.'

	$report = Get-SpsPeripheralDiagnosticReport `
		-Device @($errorRecord, $disconnectedRecord) `
		-EventRecord @($driverCrash, $bluetoothInfo) `
		-Service @([pscustomobject]@{ Name = 'PlugPlay'; DisplayName = 'Plug and Play'; Status = 'Stopped'; StartType = 'Automatic'; Health = 'Warning'; Recommendation = 'Restore service.' })
	Assert-PeripheralTest -Condition ($report.Summary.ProblemDevices -eq 1) -Message 'Report problem-device count is incorrect.'
	Assert-PeripheralTest -Condition ($report.Summary.DisconnectedDevices -eq 1) -Message 'Report disconnected-device count is incorrect.'
	Assert-PeripheralTest -Condition ($report.Summary.CriticalEvents -eq 1) -Message 'Report critical-event count is incorrect.'
	Assert-PeripheralTest -Condition ($report.Summary.ServiceWarnings -eq 1) -Message 'Report service-warning count is incorrect.'
	Assert-PeripheralTest -Condition (@($report.Findings | Where-Object Subject -EQ 'Event 10121').Count -eq 1) -Message 'Report event finding lost its normalized event ID.'

	# Guarded Repair Mocks
	$repairEvidence = & $module {
		$script:MockDisableCount = 0
		$script:MockEnableCount = 0
		$script:MockDeviceStatus = 'OK'
		$script:MockHasPeer = $true
		$script:MockTarget = [pscustomobject]@{
			Class        = 'Mouse'
			FriendlyName = 'Mock USB Mouse'
			InstanceId   = 'HID\VID_1234&PID_5678\MOUSE'
			Status       = 'OK'
		}

		function script:Test-SpsPeripheralAdministrator { return $true }
		function script:Get-PnpDevice {
			param(
				[string]$InstanceId,
				[string]$Class,
				[switch]$PresentOnly,
				$ErrorAction
			)

			if (-not [string]::IsNullOrWhiteSpace($InstanceId)) {
				return [pscustomobject]@{
					Class        = $script:MockTarget.Class
					FriendlyName = $script:MockTarget.FriendlyName
					InstanceId   = $script:MockTarget.InstanceId
					Status       = $script:MockDeviceStatus
				}
			}
			if ($Class -eq 'Mouse' -and $script:MockHasPeer) {
				return [pscustomobject]@{ Class = 'Mouse'; FriendlyName = 'Mock Peer Mouse'; InstanceId = 'HID\MOCK\PEER'; Status = 'OK' }
			}
			return @()
		}
		function script:Disable-PnpDevice {
			param([string]$InstanceId, [switch]$Confirm, $ErrorAction)
			$script:MockDisableCount++
			$script:MockDeviceStatus = 'Error'
		}
		function script:Enable-PnpDevice {
			param([string]$InstanceId, [switch]$Confirm, $ErrorAction)
			$script:MockEnableCount++
			$script:MockDeviceStatus = 'OK'
		}

		$preview = Invoke-SpsPeripheralRepair -Action ResetDevice -InstanceId $script:MockTarget.InstanceId -DelaySeconds 0 -RecoveryTimeoutSeconds 0 -WhatIf
		$previewDisableCount = $script:MockDisableCount
		$previewEnableCount = $script:MockEnableCount
		$reset = Invoke-SpsPeripheralRepair -Action ResetDevice -InstanceId $script:MockTarget.InstanceId -DelaySeconds 0 -RecoveryTimeoutSeconds 0 -Confirm:$false

		$script:MockHasPeer = $false
		$soleInputRejected = $false
		try {
			Invoke-SpsPeripheralRepair -Action ResetDevice -InstanceId $script:MockTarget.InstanceId -DelaySeconds 0 -RecoveryTimeoutSeconds 0 -WhatIf | Out-Null
		}
		catch {
			$soleInputRejected = $_.Exception.Message -match 'last healthy Mouse device'
		}

		$script:MockTarget = [pscustomobject]@{ Class = 'System'; FriendlyName = 'Mock System Device'; InstanceId = 'ROOT\SYSTEM\0001'; Status = 'OK' }
		$unsupportedRejected = $false
		try {
			Invoke-SpsPeripheralRepair -Action ResetDevice -InstanceId $script:MockTarget.InstanceId -WhatIf | Out-Null
		}
		catch {
			$unsupportedRejected = $_.Exception.Message -match 'unsupported class'
		}

		[pscustomobject]@{
			PreviewResult       = $preview.Result
			PreviewDisableCount = $previewDisableCount
			PreviewEnableCount  = $previewEnableCount
			ResetResult         = $reset.Result
			DisableCount        = $script:MockDisableCount
			EnableCount         = $script:MockEnableCount
			SoleInputRejected   = $soleInputRejected
			UnsupportedRejected = $unsupportedRejected
		}
	}

	Assert-PeripheralTest -Condition ($repairEvidence.PreviewResult -eq 'Preview') -Message 'WhatIf did not return a preview result.'
	Assert-PeripheralTest -Condition ($repairEvidence.PreviewDisableCount -eq 0 -and $repairEvidence.PreviewEnableCount -eq 0) -Message 'WhatIf invoked a device state change.'
	Assert-PeripheralTest -Condition ($repairEvidence.ResetResult -eq 'Repaired') -Message 'Mock exact-target reset did not report repaired.'
	Assert-PeripheralTest -Condition ($repairEvidence.DisableCount -eq 1 -and $repairEvidence.EnableCount -eq 1) -Message 'Mock reset did not disable and re-enable exactly once.'
	Assert-PeripheralTest -Condition $repairEvidence.SoleInputRejected -Message 'Last healthy pointing-device reset was not rejected.'
	Assert-PeripheralTest -Condition $repairEvidence.UnsupportedRejected -Message 'Unsupported PnP class reset was not rejected.'

	Write-Host 'Peripheral support checks passed.' -ForegroundColor Green
	exit 0
}
catch {
	Write-Host "Peripheral support checks failed: $($_.Exception.Message)" -ForegroundColor Red
	exit 1
}
