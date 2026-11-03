<#
.SYNOPSIS
    Reusable Windows peripheral diagnostics and guarded repair functions.
.DESCRIPTION
    Normalizes PnP, CIM, service, and event-log evidence for keyboards, mice,
    HID devices, USB devices, Bluetooth devices, and other local peripherals.
    Repair operations are exact-target, elevation-aware, and protected by
    ShouldProcess so callers can preview every state change.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:SupportedPeripheralClasses = @(
	'AudioEndpoint',
	'Biometric',
	'Bluetooth',
	'Camera',
	'HIDClass',
	'Image',
	'Keyboard',
	'MEDIA',
	'Monitor',
	'Mouse',
	'Ports',
	'Printer',
	'USB',
	'USBDevice',
	'WPD'
)

$script:ProblemCodeDescriptions = @{
	0  = 'The device reports no Configuration Manager problem.'
	1  = 'The device is not configured correctly.'
	10 = 'The device cannot start.'
	14 = 'Windows requires a restart to finish configuring the device.'
	18 = 'The device drivers should be reinstalled.'
	19 = 'Windows cannot start the device because configuration information is incomplete or damaged.'
	22 = 'The device is disabled.'
	24 = 'The device is not present, is not working correctly, or does not have all drivers installed.'
	28 = 'The drivers for the device are not installed.'
	31 = 'Windows cannot load the drivers required for the device.'
	32 = 'A driver or service for the device has been disabled.'
	43 = 'The device reported a problem and Windows stopped it.'
	45 = 'The device is not currently connected.'
	47 = 'The device is prepared for safe removal but has not been removed.'
	48 = 'The device software is blocked from starting.'
	52 = 'Windows cannot verify the digital signature for the device drivers.'
}

function Get-SpsObjectPropertyValue {
	<#
    .SYNOPSIS
        Read an object property without violating strict-mode missing-property rules.
    #>
	[CmdletBinding()]
	param(
		[AllowNull()][object]$InputObject,
		[Parameter(Mandatory)][string]$Name,
		[AllowNull()][object]$DefaultValue = $null
	)

	if ($null -eq $InputObject) {
		return $DefaultValue
	}

	$property = $InputObject.PSObject.Properties[$Name]
	if ($null -eq $property -or $null -eq $property.Value) {
		return $DefaultValue
	}

	return $property.Value
}

function Get-SpsMapValue {
	<#
    .SYNOPSIS
        Read a case-insensitive device-property map with a fallback value.
    #>
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)][hashtable]$Map,
		[Parameter(Mandatory)][string]$Key,
		[AllowNull()][object]$DefaultValue = $null
	)

	if ($Map.ContainsKey($Key) -and $null -ne $Map[$Key]) {
		return $Map[$Key]
	}

	return $DefaultValue
}

function Get-SpsPeripheralSupportedClass {
	<#
    .SYNOPSIS
        Return the PnP classes supported by the peripheral toolkit.
    .OUTPUTS
        System.String.
    #>
	[CmdletBinding()]
	param()

	return @($script:SupportedPeripheralClasses)
}

function Get-SpsPeripheralProblemDescription {
	<#
    .SYNOPSIS
        Translate a Configuration Manager problem code into operator guidance.
    .PARAMETER ProblemCode
        Numeric Win32_PnPEntity ConfigManagerErrorCode value.
    #>
	[CmdletBinding()]
	param([Parameter(Mandatory)][int]$ProblemCode)

	if ($script:ProblemCodeDescriptions.ContainsKey($ProblemCode)) {
		return [string]$script:ProblemCodeDescriptions[$ProblemCode]
	}

	return "Windows reported Configuration Manager problem code $ProblemCode."
}

function Get-SpsPeripheralRecommendation {
	<#
    .SYNOPSIS
        Build a bounded recommendation for one normalized peripheral record.
    #>
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)][string]$Health,
		[Parameter(Mandatory)][int]$ProblemCode,
		[Parameter(Mandatory)][string]$Class,
		[Parameter(Mandatory)][string]$InstanceId
	)

	$escapedInstanceId = $InstanceId.Replace("'", "''")
	$previewReset = "sps repair-peripheral-device -Action ResetDevice -InstanceId '$escapedInstanceId' -WhatIf"
	$previewEnable = "sps repair-peripheral-device -Action EnableDevice -InstanceId '$escapedInstanceId' -WhatIf"

	switch ($ProblemCode) {
		22 { return "The device is disabled. Preview a targeted enable with: $previewEnable" }
		28 { return 'Install or reinstall the hardware vendor driver, then run a hardware rescan.' }
		18 { return 'Reinstall the vendor driver and restart Windows if setup requests it.' }
		14 { return 'Restart Windows to finish device configuration.' }
		43 { return "Disconnect/reconnect the peripheral, try another port or cable, update its vendor driver, then preview a targeted reset with: $previewReset" }
		10 { return "Update or reinstall the vendor driver, then preview a targeted reset with: $previewReset" }
		24 { return 'Reconnect the peripheral and run a hardware rescan. Inspect the port, cable, receiver, and power source.' }
		45 { return 'Reconnect the peripheral and run a hardware rescan if Windows does not rediscover it.' }
		48 { return 'Install a current trusted vendor driver that is compatible with this Windows release.' }
		52 { return 'Install a correctly signed driver from Windows Update or the hardware vendor.' }
	}

	if ($Health -eq 'Error') {
		return "Review recent driver events and preview an exact-target reset with: $previewReset"
	}
	if ($Health -eq 'Disconnected') {
		return 'Reconnect the peripheral or run a hardware rescan. A disconnected historical device may require no action.'
	}
	if ($Health -eq 'Warning') {
		return 'Review the device status, driver metadata, and recent peripheral events before attempting repair.'
	}
	if ($Class -in @('Keyboard', 'Mouse')) {
		return 'No repair is indicated. Keep another input method available before attempting any future reset.'
	}

	return 'No repair is indicated by the current PnP state.'
}

function Get-SpsPeripheralPropertyMap {
	<#
    .SYNOPSIS
		Collect selected PnP properties for one or more devices in a single query.
    #>
	[CmdletBinding()]
	param([Parameter(Mandatory)][string[]]$InstanceId)

	$propertyMaps = @{}
	foreach ($deviceInstanceId in $InstanceId) {
		$propertyMaps[$deviceInstanceId] = @{}
	}
	if (-not (Get-Command -Name Get-PnpDeviceProperty -ErrorAction SilentlyContinue)) {
		return ,$propertyMaps
	}

	$keyNames = @(
		'DEVPKEY_Device_DriverDate',
		'DEVPKEY_Device_DriverProvider',
		'DEVPKEY_Device_DriverVersion',
		'DEVPKEY_Device_Manufacturer',
		'DEVPKEY_Device_Service'
	)

	try {
		$properties = @(Get-PnpDeviceProperty -InstanceId $InstanceId -KeyName $keyNames -ErrorAction Stop)
		foreach ($property in $properties) {
			$deviceInstanceId = [string](Get-SpsObjectPropertyValue -InputObject $property -Name 'InstanceId' -DefaultValue '')
			$keyName = [string](Get-SpsObjectPropertyValue -InputObject $property -Name 'KeyName' -DefaultValue '')
			if (-not [string]::IsNullOrWhiteSpace($deviceInstanceId) -and -not [string]::IsNullOrWhiteSpace($keyName)) {
				if (-not $propertyMaps.ContainsKey($deviceInstanceId)) {
					$propertyMaps[$deviceInstanceId] = @{}
				}
				$propertyMaps[$deviceInstanceId][$keyName] = Get-SpsObjectPropertyValue -InputObject $property -Name 'Data'
			}
		}
	}
	catch {
		Write-Verbose "PnP property lookup failed for one or more selected devices: $($_.Exception.Message)"
	}

	return ,$propertyMaps
}

function ConvertTo-SpsPeripheralRecord {
	<#
    .SYNOPSIS
        Normalize PnP, CIM, and driver-property evidence into one device record.
    #>
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)][object]$Device,
		[AllowNull()][object]$CimEntity,
		[hashtable]$PropertyMap = @{}
	)

	$instanceId = [string](Get-SpsObjectPropertyValue -InputObject $Device -Name 'InstanceId' -DefaultValue '')
	$class = [string](Get-SpsObjectPropertyValue -InputObject $Device -Name 'Class' -DefaultValue '')
	$friendlyName = [string](Get-SpsObjectPropertyValue -InputObject $Device -Name 'FriendlyName' -DefaultValue $instanceId)
	$status = [string](Get-SpsObjectPropertyValue -InputObject $Device -Name 'Status' -DefaultValue 'Unknown')
	$problemCodeValue = Get-SpsObjectPropertyValue -InputObject $CimEntity -Name 'ConfigManagerErrorCode' -DefaultValue 0
	$problemCode = if ($null -eq $problemCodeValue -or [string]::IsNullOrWhiteSpace([string]$problemCodeValue)) { 0 } else { [int]$problemCodeValue }
	$presentValue = Get-SpsObjectPropertyValue -InputObject $CimEntity -Name 'Present'
	$present = if ($null -eq $presentValue) { $status -notin @('Unknown', 'Not Present') } else { [bool]$presentValue }

	$health = if (-not $present -or $problemCode -in @(24, 45, 47)) {
		'Disconnected'
	}
	elseif ($problemCode -eq 22) {
		'Disabled'
	}
	elseif ($problemCode -ne 0 -or $status -in @('Error', 'Degraded')) {
		'Error'
	}
	elseif ($status -eq 'OK') {
		'Healthy'
	}
	else {
		'Warning'
	}

	$manufacturer = [string](Get-SpsMapValue -Map $PropertyMap -Key 'DEVPKEY_Device_Manufacturer' -DefaultValue (Get-SpsObjectPropertyValue -InputObject $CimEntity -Name 'Manufacturer' -DefaultValue ''))
	$service = [string](Get-SpsMapValue -Map $PropertyMap -Key 'DEVPKEY_Device_Service' -DefaultValue (Get-SpsObjectPropertyValue -InputObject $CimEntity -Name 'Service' -DefaultValue ''))
	$driverProvider = [string](Get-SpsMapValue -Map $PropertyMap -Key 'DEVPKEY_Device_DriverProvider' -DefaultValue '')
	$driverVersion = [string](Get-SpsMapValue -Map $PropertyMap -Key 'DEVPKEY_Device_DriverVersion' -DefaultValue '')
	$driverDateValue = Get-SpsMapValue -Map $PropertyMap -Key 'DEVPKEY_Device_DriverDate'
	$driverDate = if ($driverDateValue -is [DateTime] -or $driverDateValue -is [DateTimeOffset]) {
		([DateTimeOffset]$driverDateValue).ToUniversalTime().ToString('o')
	}
	elseif ($null -eq $driverDateValue) {
		''
	}
	else {
		[string]$driverDateValue
	}

	return [pscustomobject]@{
		Class           = $class
		FriendlyName    = $friendlyName
		Status          = $status
		Health          = $health
		Present         = $present
		InstanceId      = $instanceId
		Manufacturer    = $manufacturer
		Service         = $service
		ProblemCode     = $problemCode
		Problem         = Get-SpsPeripheralProblemDescription -ProblemCode $problemCode
		DriverProvider  = $driverProvider
		DriverVersion   = $driverVersion
		DriverDate      = $driverDate
		IsCriticalInput = $class -in @('Keyboard', 'Mouse')
		Recommendation  = Get-SpsPeripheralRecommendation -Health $health -ProblemCode $problemCode -Class $class -InstanceId $instanceId
	}
}

function Get-SpsPeripheralDevice {
	<#
    .SYNOPSIS
        Collect normalized peripheral device records from PnP and CIM inventory.
    .PARAMETER Class
        Supported PnP classes to include.
    .PARAMETER Name
        Wildcard friendly-name filter.
    .PARAMETER InstanceId
        Optional exact PnP instance IDs. Exact selections override class discovery.
    .PARAMETER IncludeDisconnected
        Include historical and currently disconnected device entries.
    .PARAMETER IncludeDeviceProperties
        Query driver provider, version, date, manufacturer, and service properties.
    #>
	[CmdletBinding()]
	param(
		[string[]]$Class = @('Keyboard', 'Mouse', 'HIDClass', 'Bluetooth', 'USB', 'USBDevice', 'AudioEndpoint', 'Camera', 'Image', 'MEDIA', 'Monitor', 'Ports', 'Printer', 'Biometric', 'WPD'),
		[string]$Name = '*',
		[string[]]$InstanceId,
		[switch]$IncludeDisconnected,
		[bool]$IncludeDeviceProperties = $true
	)

	if (-not (Get-Command -Name Get-PnpDevice -ErrorAction SilentlyContinue)) {
		throw "Required PnpDevice command 'Get-PnpDevice' is unavailable. Run this tool on Windows with the PnpDevice module installed."
	}

	# Normalize comma-delimited native -File arguments as well as true arrays
	# so direct PowerShell and SPS invocation expose the same class contract.
	$normalizedClasses = @($Class | ForEach-Object { @([string]$_ -split ',') } | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique)
	$unsupportedClasses = @($normalizedClasses | Where-Object { $_ -notin $script:SupportedPeripheralClasses })
	if ($unsupportedClasses.Count -gt 0) {
		throw "Unsupported peripheral class selection: $($unsupportedClasses -join ', '). Supported classes: $($script:SupportedPeripheralClasses -join ', ')."
	}

	$requestedIds = @($InstanceId | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
	$pnpDevices = if ($requestedIds.Count -gt 0) {
		foreach ($requestedId in $requestedIds) {
			$device = Get-PnpDevice -InstanceId $requestedId -ErrorAction Stop
			if ($null -eq $device) {
				throw "PnP device '$requestedId' was not found."
			}
			if ([string]$device.Class -notin $script:SupportedPeripheralClasses) {
				throw "PnP device '$requestedId' belongs to unsupported class '$([string]$device.Class)'."
			}
			$device
		}
	}
	else {
		foreach ($className in $normalizedClasses) {
			$queryParameters = @{ Class = $className; ErrorAction = 'Stop' }
			if (-not $IncludeDisconnected) {
				$queryParameters.PresentOnly = $true
			}
			try {
				Get-PnpDevice @queryParameters
			}
			catch {
				Write-Verbose "PnP class '$className' returned no inventory: $($_.Exception.Message)"
			}
		}
	}

	$pnpDevices = @($pnpDevices | Where-Object {
		$friendlyName = [string](Get-SpsObjectPropertyValue -InputObject $_ -Name 'FriendlyName' -DefaultValue '')
		$friendlyName -like $Name
	} | Sort-Object InstanceId -Unique)

	$cimByInstanceId = @{}
	if (Get-Command -Name Get-CimInstance -ErrorAction SilentlyContinue) {
		try {
			foreach ($entity in @(Get-CimInstance -ClassName Win32_PnPEntity -ErrorAction Stop)) {
				$deviceId = [string](Get-SpsObjectPropertyValue -InputObject $entity -Name 'DeviceID' -DefaultValue '')
				if (-not [string]::IsNullOrWhiteSpace($deviceId)) {
					$cimByInstanceId[$deviceId] = $entity
				}
			}
		}
		catch {
			Write-Verbose "CIM peripheral correlation was unavailable: $($_.Exception.Message)"
		}
	}

	$propertyMaps = if ($IncludeDeviceProperties -and $pnpDevices.Count -gt 0) {
		Get-SpsPeripheralPropertyMap -InstanceId @($pnpDevices | ForEach-Object { [string]$_.InstanceId })
	}
	else {
		@{}
	}

	$records = foreach ($device in $pnpDevices) {
		$deviceInstanceId = [string](Get-SpsObjectPropertyValue -InputObject $device -Name 'InstanceId' -DefaultValue '')
		$propertyMap = if ($propertyMaps.ContainsKey($deviceInstanceId)) { $propertyMaps[$deviceInstanceId] } else { @{} }
		ConvertTo-SpsPeripheralRecord -Device $device -CimEntity $cimByInstanceId[$deviceInstanceId] -PropertyMap $propertyMap
	}

	return @($records | Sort-Object Class, FriendlyName, InstanceId)
}

function ConvertTo-SpsPeripheralEventRecord {
	<#
    .SYNOPSIS
        Normalize a Windows event that can explain peripheral interruption.
    #>
	[CmdletBinding()]
	param([Parameter(Mandatory)][object]$PeripheralEvent)

	$eventId = [int](Get-SpsObjectPropertyValue -InputObject $PeripheralEvent -Name 'Id' -DefaultValue 0)
	$providerName = [string](Get-SpsObjectPropertyValue -InputObject $PeripheralEvent -Name 'ProviderName' -DefaultValue '')
	$level = [string](Get-SpsObjectPropertyValue -InputObject $PeripheralEvent -Name 'LevelDisplayName' -DefaultValue 'Information')
	$rawMessage = [string](Get-SpsObjectPropertyValue -InputObject $PeripheralEvent -Name 'Message' -DefaultValue '')
	$message = ($rawMessage -replace '\s+', ' ').Trim()
	if ($message.Length -gt 2000) {
		$message = $message.Substring(0, 2000)
	}

	$driverMatch = [regex]::Match($message, '(?i)user-mode driver\s+(?<driver>[^\s,;]+)')
	$deviceMatch = [regex]::Match($message, '(?i)^The device\s+(?<device>.+?)\s+\(location')
	$driver = if ($driverMatch.Success) { $driverMatch.Groups['driver'].Value } else { '' }
	$deviceName = if ($deviceMatch.Success) { $deviceMatch.Groups['device'].Value } else { '' }

	$severity = if ($eventId -in @(10116, 10120, 10121) -or $level -eq 'Critical') {
		'Critical'
	}
	elseif ($level -eq 'Error') {
		'Error'
	}
	elseif ($eventId -in @(196, 219, 225) -or $level -eq 'Warning') {
		'Warning'
	}
	else {
		'Information'
	}

	$recommendation = switch ($eventId) {
		10121 {
			if ($driver -ieq 'AppleUsbFilter.dll') {
				'Update or repair Apple Mobile Device Support or Apple Devices. Temporarily disconnect the iPhone to confirm whether shared driver-host crashes stop.'
			}
			else {
				'Update or reinstall the named vendor driver. Disconnect the affected peripheral temporarily to confirm whether driver-host crashes stop.'
			}
		}
		10120 { 'Inspect adjacent DriverFrameworks events to identify the crashing vendor driver before resetting unrelated peripherals.' }
		10116 { 'Update the affected device driver, inspect its cable or port, and use an exact-target device reset only after previewing it.' }
		196 { 'Inspect the named USB device, cable, hub, and power behavior. Update its vendor driver before changing global USB power policy.' }
		219 { 'Identify the driver named in the event and install a current compatible version from Windows Update or the vendor.' }
		225 { 'Close the process holding the device before disconnecting or resetting it.' }
		18 {
			if ($providerName -eq 'BTHUSB') {
				'Informational for runtime use: this concerns Bluetooth link-key storage for pre-boot or BIOS input support.'
			}
			else {
				'Review the event context and reinstall the affected driver if the condition repeats.'
			}
		}
		default { 'Correlate the timestamp with device disconnects, driver updates, sleep/resume, and USB or Bluetooth reconnects.' }
	}

	$timeCreated = Get-SpsObjectPropertyValue -InputObject $PeripheralEvent -Name 'TimeCreated'
	$timestamp = if ($timeCreated -is [DateTime] -or $timeCreated -is [DateTimeOffset]) {
		([DateTimeOffset]$timeCreated).ToUniversalTime().ToString('o')
	}
	else {
		[string]$timeCreated
	}

	return [pscustomobject]@{
		Timestamp      = $timestamp
		Provider       = $providerName
		EventId        = $eventId
		Level          = $level
		Severity       = $severity
		DeviceName     = $deviceName
		Driver         = $driver
		Message        = $message
		Recommendation = $recommendation
	}
}

function Get-SpsPeripheralEvent {
	<#
    .SYNOPSIS
        Collect recent System events associated with PnP, HID, USB, and Bluetooth failures.
    .PARAMETER Since
        Earliest event timestamp to inspect.
    .PARAMETER MaxEvents
        Maximum number of normalized relevant events to return.
    #>
	[CmdletBinding()]
	param(
		[DateTimeOffset]$Since = [DateTimeOffset]::Now.AddHours(-72),
		[ValidateRange(1, 1000)]
		[int]$MaxEvents = 200
	)

	if (-not (Get-Command -Name Get-WinEvent -ErrorAction SilentlyContinue)) {
		Write-Verbose 'Get-WinEvent is unavailable; recent peripheral events will be omitted.'
		return @()
	}

	$sourceLimit = [Math]::Min($MaxEvents * 10, 5000)
	try {
		$events = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; StartTime = $Since.LocalDateTime } -MaxEvents $sourceLimit -ErrorAction Stop)
	}
	catch {
		Write-Verbose "System event collection was unavailable: $($_.Exception.Message)"
		return @()
	}

	$relevantIds = @(18, 196, 219, 225, 411, 420, 430, 10110, 10111, 10116, 10120, 10121, 20001, 20003)
	$relevantEvents = @($events | Where-Object {
		$provider = [string](Get-SpsObjectPropertyValue -InputObject $_ -Name 'ProviderName' -DefaultValue '')
		$eventId = [int](Get-SpsObjectPropertyValue -InputObject $_ -Name 'Id' -DefaultValue 0)
		$provider -match '(?i)Kernel-PnP|UserPnp|DriverFrameworks-UserMode|USB-USBHUB3|BTHUSB|Bluetooth|HID' -and $eventId -in $relevantIds
	} | Select-Object -First $MaxEvents)

	return @($relevantEvents | ForEach-Object { ConvertTo-SpsPeripheralEventRecord -PeripheralEvent $_ })
}

function Get-SpsPeripheralService {
	<#
    .SYNOPSIS
        Collect state for core Windows services involved in peripheral discovery and HID support.
    #>
	[CmdletBinding()]
	param()

	$serviceNames = @('PlugPlay', 'DeviceAssociationService', 'hidserv', 'bthserv')
	$records = foreach ($serviceName in $serviceNames) {
		try {
			$service = Get-Service -Name $serviceName -ErrorAction Stop
			$status = [string](Get-SpsObjectPropertyValue -InputObject $service -Name 'Status' -DefaultValue 'Unknown')
			$startType = [string](Get-SpsObjectPropertyValue -InputObject $service -Name 'StartType' -DefaultValue 'Unknown')
			$health = if ($startType -eq 'Disabled' -or ($serviceName -eq 'PlugPlay' -and $status -ne 'Running')) { 'Warning' } else { 'Healthy' }
			[pscustomobject]@{
				Name           = $serviceName
				DisplayName    = [string](Get-SpsObjectPropertyValue -InputObject $service -Name 'DisplayName' -DefaultValue $serviceName)
				Status         = $status
				StartType      = $startType
				Health         = $health
				Recommendation = if ($health -eq 'Warning') { 'Restore the service to its Windows or organization-managed default before retrying peripheral discovery.' } else { 'No service change is indicated.' }
			}
		}
		catch {
			[pscustomobject]@{
				Name           = $serviceName
				DisplayName    = $serviceName
				Status         = 'Unavailable'
				StartType      = 'Unknown'
				Health         = 'Information'
				Recommendation = 'The service is not installed on this Windows edition or could not be queried.'
			}
		}
	}

	return @($records)
}

function Get-SpsPeripheralDiagnosticReport {
	<#
    .SYNOPSIS
        Build a versioned report from normalized peripheral evidence.
    #>
	[CmdletBinding()]
	param(
		[object[]]$Device = @(),
		[object[]]$EventRecord = @(),
		[object[]]$Service = @()
	)

	$devices = @($Device)
	$events = @($EventRecord)
	$services = @($Service)
	$findings = [System.Collections.Generic.List[object]]::new()

	foreach ($deviceRecord in $devices) {
		$health = [string](Get-SpsObjectPropertyValue -InputObject $deviceRecord -Name 'Health' -DefaultValue 'Warning')
		if ($health -ne 'Healthy') {
			$severity = if ($health -eq 'Error') { 'Critical' } elseif ($health -in @('Disabled', 'Warning')) { 'Warning' } else { 'Information' }
			$findings.Add([pscustomobject]@{
				Severity       = $severity
				Source         = 'Device'
				Subject        = [string](Get-SpsObjectPropertyValue -InputObject $deviceRecord -Name 'FriendlyName' -DefaultValue '')
				Details        = [string](Get-SpsObjectPropertyValue -InputObject $deviceRecord -Name 'Problem' -DefaultValue '')
				Recommendation = [string](Get-SpsObjectPropertyValue -InputObject $deviceRecord -Name 'Recommendation' -DefaultValue '')
				Timestamp      = ''
			})
		}
	}

	foreach ($peripheralEventRecord in $events | Where-Object Severity -In @('Critical', 'Error', 'Warning')) {
		$subject = [string](Get-SpsObjectPropertyValue -InputObject $peripheralEventRecord -Name 'DeviceName' -DefaultValue '')
		if ([string]::IsNullOrWhiteSpace($subject)) {
			$subject = "Event $([int](Get-SpsObjectPropertyValue -InputObject $peripheralEventRecord -Name 'EventId' -DefaultValue 0))"
		}
		$findings.Add([pscustomobject]@{
			Severity       = [string]$peripheralEventRecord.Severity
			Source         = 'EventLog'
			Subject        = $subject
			Details        = [string]$peripheralEventRecord.Message
			Recommendation = [string]$peripheralEventRecord.Recommendation
			Timestamp      = [string]$peripheralEventRecord.Timestamp
		})
	}

	foreach ($serviceRecord in $services | Where-Object Health -EQ 'Warning') {
		$findings.Add([pscustomobject]@{
			Severity       = 'Warning'
			Source         = 'Service'
			Subject        = [string]$serviceRecord.DisplayName
			Details        = "Status=$([string]$serviceRecord.Status); StartType=$([string]$serviceRecord.StartType)"
			Recommendation = [string]$serviceRecord.Recommendation
			Timestamp      = ''
		})
	}

	$severityRank = @{ Critical = 0; Error = 1; Warning = 2; Information = 3 }
	$sortedFindings = @($findings | Sort-Object @{ Expression = { $severityRank[[string]$_.Severity] } }, @{ Expression = 'Timestamp'; Descending = $true })

	return [pscustomobject]@{
		SchemaVersion = '1.0'
		Tool          = 'get-peripheral-diagnostics'
		GeneratedAt   = [DateTimeOffset]::UtcNow.ToString('o')
		ComputerName  = $env:COMPUTERNAME
		Summary       = [pscustomobject]@{
			Devices             = $devices.Count
			HealthyDevices      = @($devices | Where-Object Health -EQ 'Healthy').Count
			ProblemDevices      = @($devices | Where-Object Health -In @('Error', 'Disabled', 'Warning')).Count
			DisconnectedDevices = @($devices | Where-Object Health -EQ 'Disconnected').Count
			CriticalEvents      = @($events | Where-Object Severity -EQ 'Critical').Count
			WarningEvents       = @($events | Where-Object Severity -In @('Error', 'Warning')).Count
			ServiceWarnings     = @($services | Where-Object Health -EQ 'Warning').Count
			Findings            = $sortedFindings.Count
		}
		Devices       = $devices
		Events        = $events
		Services      = $services
		Findings      = $sortedFindings
	}
}

function Test-SpsPeripheralAdministrator {
	<#
    .SYNOPSIS
        Determine whether the current process has local Administrator rights.
    #>
	[CmdletBinding()]
	param()

	$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
	$principal = [Security.Principal.WindowsPrincipal]::new($identity)
	return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Resolve-SpsPeripheralRepairDevice {
	<#
    .SYNOPSIS
        Resolve and validate one exact peripheral target for a repair operation.
    #>
	[CmdletBinding()]
	param([Parameter(Mandatory)][string]$InstanceId)

	if (-not (Get-Command -Name Get-PnpDevice -ErrorAction SilentlyContinue)) {
		throw "Required PnpDevice command 'Get-PnpDevice' is unavailable."
	}

	$device = Get-PnpDevice -InstanceId $InstanceId -ErrorAction Stop
	if ($null -eq $device) {
		throw "PnP device '$InstanceId' was not found."
	}
	if ([string]$device.InstanceId -ne $InstanceId) {
		throw "PnP lookup did not return the exact requested device '$InstanceId'."
	}
	if ([string]$device.Class -notin $script:SupportedPeripheralClasses) {
		throw "PnP device '$InstanceId' belongs to unsupported class '$([string]$device.Class)'."
	}

	$friendlyName = [string](Get-SpsObjectPropertyValue -InputObject $device -Name 'FriendlyName' -DefaultValue '')
	if ([string]$device.Class -eq 'USB' -and $friendlyName -match '(?i)^(?:USB Composite Device|Generic USB Hub)$|Root Hub|Host Controller') {
		throw "Refusing to reset USB infrastructure device '$friendlyName'. Reset the exact endpoint peripheral instead."
	}

	return $device
}

function Get-SpsHealthyInputPeerCount {
	<#
    .SYNOPSIS
        Count healthy peer devices before resetting a keyboard or mouse.
    #>
	[CmdletBinding()]
	param([Parameter(Mandatory)][object]$Device)

	$class = [string]$Device.Class
	if ($class -notin @('Keyboard', 'Mouse')) {
		return [int]::MaxValue
	}

	$peers = @(Get-PnpDevice -Class $class -PresentOnly -ErrorAction Stop | Where-Object {
		[string]$_.InstanceId -ne [string]$Device.InstanceId -and [string]$_.Status -eq 'OK'
	})
	return $peers.Count
}

function Wait-SpsPeripheralRecovery {
	<#
    .SYNOPSIS
        Poll one device until it reports OK or the recovery timeout expires.
    #>
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)][string]$InstanceId,
		[ValidateRange(0, 120)]
		[int]$TimeoutSeconds
	)

	$deadline = [DateTimeOffset]::UtcNow.AddSeconds($TimeoutSeconds)
	$lastDevice = $null
	do {
		try {
			$lastDevice = Get-PnpDevice -InstanceId $InstanceId -ErrorAction Stop
			if ($null -ne $lastDevice -and [string]$lastDevice.Status -eq 'OK') {
				return $lastDevice
			}
		}
		catch {
			Write-Verbose "Waiting for '$InstanceId' to return: $($_.Exception.Message)"
		}

		if ([DateTimeOffset]::UtcNow -lt $deadline) {
			Start-Sleep -Milliseconds 500
		}
	} while ([DateTimeOffset]::UtcNow -lt $deadline)

	return $lastDevice
}

function Invoke-SpsPeripheralRepair {
	<#
    .SYNOPSIS
        Run one guarded peripheral repair action.
    .DESCRIPTION
        Supports exact-target device reset or enable operations, a Windows PnP
        hardware rescan, and HID service recovery. All actions require elevation
        and honor WhatIf/Confirm. Resetting the final healthy keyboard or mouse is
        refused unless AllowSoleInputDevice is explicitly supplied.
    .PARAMETER Action
        ResetDevice, EnableDevice, RescanDevices, or RestartHidService.
    .PARAMETER InstanceId
        Exact PnP instance ID required for device actions.
    .PARAMETER DelaySeconds
        Delay between disabling and re-enabling a device.
    .PARAMETER RecoveryTimeoutSeconds
        Time to wait for the target to report OK after repair.
    .PARAMETER AllowSoleInputDevice
        Permit reset of the last healthy device in the selected Keyboard or Mouse class.
    #>
	[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
	param(
		[Parameter(Mandatory)]
		[ValidateSet('ResetDevice', 'EnableDevice', 'RescanDevices', 'RestartHidService')]
		[string]$Action,
		[string]$InstanceId,
		[ValidateRange(0, 30)]
		[int]$DelaySeconds = 2,
		[ValidateRange(0, 120)]
		[int]$RecoveryTimeoutSeconds = 15,
		[switch]$AllowSoleInputDevice
	)

	$deviceActions = @('ResetDevice', 'EnableDevice')
	if ($Action -in $deviceActions -and [string]::IsNullOrWhiteSpace($InstanceId)) {
		throw "Action '$Action' requires an exact -InstanceId from get-peripheral-diagnostics."
	}
	if ($Action -notin $deviceActions -and -not [string]::IsNullOrWhiteSpace($InstanceId)) {
		throw "Action '$Action' does not accept -InstanceId."
	}

	$device = if ($Action -in $deviceActions) { Resolve-SpsPeripheralRepairDevice -InstanceId $InstanceId } else { $null }
	if ($Action -eq 'ResetDevice' -and [string]$device.Class -in @('Keyboard', 'Mouse') -and -not $AllowSoleInputDevice) {
		$healthyPeerCount = Get-SpsHealthyInputPeerCount -Device $device
		if ($healthyPeerCount -eq 0) {
			throw "Refusing to reset the last healthy $([string]$device.Class) device. Connect another input device or explicitly use -AllowSoleInputDevice."
		}
	}

	$target = switch ($Action) {
		'ResetDevice' { "$([string]$device.FriendlyName) [$([string]$device.InstanceId)]" }
		'EnableDevice' { "$([string]$device.FriendlyName) [$([string]$device.InstanceId)]" }
		'RescanDevices' { 'Windows Plug and Play device tree' }
		'RestartHidService' { 'Human Interface Device Service (hidserv)' }
	}
	$operation = switch ($Action) {
		'ResetDevice' { 'Disable and re-enable exact peripheral device' }
		'EnableDevice' { 'Enable exact peripheral device' }
		'RescanDevices' { 'Scan for hardware changes' }
		'RestartHidService' { 'Restart or start HID service' }
	}

	$previousStatus = if ($null -ne $device) { [string]$device.Status } else { '' }
	if (-not $PSCmdlet.ShouldProcess($target, $operation)) {
		return [pscustomobject]@{
			Action         = $Action
			Target         = $target
			InstanceId     = if ($null -ne $device) { [string]$device.InstanceId } else { '' }
			PreviousStatus = $previousStatus
			CurrentStatus  = $previousStatus
			Result         = 'Preview'
			Details        = "Would $operation."
		}
	}

	if (-not (Test-SpsPeripheralAdministrator)) {
		throw "Administrator rights are required for '$Action'. Relaunch PowerShell as Administrator or use -WhatIf."
	}

	switch ($Action) {
		'ResetDevice' {
			foreach ($commandName in 'Disable-PnpDevice', 'Enable-PnpDevice') {
				if (-not (Get-Command -Name $commandName -ErrorAction SilentlyContinue)) {
					throw "Required PnpDevice command '$commandName' is unavailable."
				}
			}

			$disabled = $false
			$operationFailure = $null
			$enableFailure = $null
			try {
				Disable-PnpDevice -InstanceId $device.InstanceId -Confirm:$false -ErrorAction Stop
				$disabled = $true
				if ($DelaySeconds -gt 0) {
					Start-Sleep -Seconds $DelaySeconds
				}
			}
			catch {
				$operationFailure = $_
			}
			finally {
				if ($disabled) {
					try {
						Enable-PnpDevice -InstanceId $device.InstanceId -Confirm:$false -ErrorAction Stop
					}
					catch {
						$enableFailure = $_
					}
				}
			}

			if ($null -ne $enableFailure) {
				throw "Device '$target' was disabled but could not be re-enabled: $($enableFailure.Exception.Message)"
			}
			if ($null -ne $operationFailure) {
				throw "Device reset failed for '$target': $($operationFailure.Exception.Message)"
			}

			$current = Wait-SpsPeripheralRecovery -InstanceId $device.InstanceId -TimeoutSeconds $RecoveryTimeoutSeconds
			$currentStatus = if ($null -eq $current) { 'Unavailable' } else { [string]$current.Status }
			return [pscustomobject]@{
				Action         = $Action
				Target         = $target
				InstanceId     = [string]$device.InstanceId
				PreviousStatus = $previousStatus
				CurrentStatus  = $currentStatus
				Result         = if ($currentStatus -eq 'OK') { 'Repaired' } else { 'CompletedWithWarning' }
				Details        = 'The exact device was disabled and re-enabled; the enable attempt was protected by a finally block.'
			}
		}
		'EnableDevice' {
			if (-not (Get-Command -Name Enable-PnpDevice -ErrorAction SilentlyContinue)) {
				throw "Required PnpDevice command 'Enable-PnpDevice' is unavailable."
			}
			Enable-PnpDevice -InstanceId $device.InstanceId -Confirm:$false -ErrorAction Stop
			$current = Wait-SpsPeripheralRecovery -InstanceId $device.InstanceId -TimeoutSeconds $RecoveryTimeoutSeconds
			$currentStatus = if ($null -eq $current) { 'Unavailable' } else { [string]$current.Status }
			return [pscustomobject]@{
				Action         = $Action
				Target         = $target
				InstanceId     = [string]$device.InstanceId
				PreviousStatus = $previousStatus
				CurrentStatus  = $currentStatus
				Result         = if ($currentStatus -eq 'OK') { 'Repaired' } else { 'CompletedWithWarning' }
				Details        = 'Windows was asked to enable the exact peripheral device.'
			}
		}
		'RescanDevices' {
			$pnpUtil = Get-Command -Name pnputil.exe -ErrorAction SilentlyContinue | Select-Object -First 1
			if ($null -eq $pnpUtil) {
				throw 'pnputil.exe is unavailable; Windows hardware rescan cannot run.'
			}
			$scanOutput = @(& $pnpUtil.Source /scan-devices 2>&1)
			if ($LASTEXITCODE -ne 0) {
				throw "pnputil hardware rescan failed with exit code $LASTEXITCODE`: $($scanOutput -join ' ')"
			}
			return [pscustomobject]@{
				Action         = $Action
				Target         = $target
				InstanceId     = ''
				PreviousStatus = ''
				CurrentStatus  = 'ScanCompleted'
				Result         = 'Repaired'
				Details        = ($scanOutput -join ' ').Trim()
			}
		}
		'RestartHidService' {
			$service = Get-Service -Name hidserv -ErrorAction Stop
			if ([string]$service.Status -eq 'Running') {
				Restart-Service -Name hidserv -ErrorAction Stop
			}
			else {
				Start-Service -Name hidserv -ErrorAction Stop
			}
			$currentService = Get-Service -Name hidserv -ErrorAction Stop
			return [pscustomobject]@{
				Action         = $Action
				Target         = $target
				InstanceId     = ''
				PreviousStatus = [string]$service.Status
				CurrentStatus  = [string]$currentService.Status
				Result         = if ([string]$currentService.Status -eq 'Running') { 'Repaired' } else { 'CompletedWithWarning' }
				Details        = 'The HID service was restarted or started without changing Plug and Play service state.'
			}
		}
	}
}

Export-ModuleMember -Function @(
	'ConvertTo-SpsPeripheralEventRecord',
	'ConvertTo-SpsPeripheralRecord',
	'Get-SpsPeripheralDevice',
	'Get-SpsPeripheralEvent',
	'Get-SpsPeripheralProblemDescription',
	'Get-SpsPeripheralService',
	'Get-SpsPeripheralSupportedClass',
	'Invoke-SpsPeripheralRepair',
	'Get-SpsPeripheralDiagnosticReport'
)
