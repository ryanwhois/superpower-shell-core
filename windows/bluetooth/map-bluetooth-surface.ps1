<#
.SYNOPSIS
    Map the local Windows Bluetooth device surface.
.DESCRIPTION
    Builds a read-only Bluetooth inventory from Windows PnP and CIM data. The
    report maps adapters, radios, protocol services, enumerated classic devices,
    BLE devices, parent-child relationships, driver metadata, selected device
    properties, and posture findings into graph-friendly nodes and edges.
.PARAMETER OutputJson
    Path to export the full graph-oriented JSON report.
.PARAMETER OutputCsv
    Path to export a flattened node inventory CSV.
.PARAMETER IncludeAllStatuses
    Include Bluetooth devices with non-OK PnP status. By default only OK devices
    are included, matching the quick triage view.
.PARAMETER IncludeDeviceProperties
    Include selected PnP device properties for each node. This is more verbose
    but useful for driver and parent/child correlation.
.PARAMETER PassThru
    Return the full report object to the pipeline after writing artifacts.
.EXAMPLE
    pwsh ./windows/bluetooth/map-bluetooth-surface.ps1
.EXAMPLE
    pwsh ./windows/bluetooth/map-bluetooth-surface.ps1 -IncludeAllStatuses -IncludeDeviceProperties -OutputJson bluetooth.json
#>
[CmdletBinding()]
param(
	[string]$OutputJson = $null,
	[string]$OutputCsv = $null,
	[switch]$IncludeAllStatuses,
	[switch]$IncludeDeviceProperties,
	[switch]$PassThru
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'map-bluetooth-surface/windows-bluetooth-surface.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'map-bluetooth-surface/windows-bluetooth-surface.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

# Set strict error handling and load the shared Windows output formatter
# for consistent console output and progress reporting across tools.



# Load the shared Windows formatter so headers, key/value rows, and progress
# reporting stay consistent with the rest of the Windows tooling.
$windowsOutputFormatterPath = Join-Path $PSScriptRoot '..\utils\windows-output.ps1'
if (-not (Test-Path $windowsOutputFormatterPath)) {
	throw "Shared Windows console formatter not found: $windowsOutputFormatterPath"
}

. (Resolve-Path $windowsOutputFormatterPath)

[WindowsConsoleFormatter]::WriteBanner(
	'Superpower Shell · Windows Bluetooth Surface Map',
	@('Read-only Bluetooth inventory from Windows PnP and CIM data.', 'Outputs are written as JSON and CSV artifacts.')
)

<#
.SYNOPSIS
    Get the current UTC timestamp in ISO 8601 format.
.DESCRIPTION
    Returns the current UTC time formatted as an ISO 8601 string (yyyy-MM-ddTHH:mm:ssZ).
.OUTPUTS
    System.String
#>
function Get-UtcStamp {
	return [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
}

<#
.SYNOPSIS
    Convert an object to a safe string representation.
.DESCRIPTION
    Converts an object to a string, handling null values and arrays. Null values return
    null, arrays are joined with semicolons and spaces, and other objects are converted
    to strings.
.PARAMETER Value
    The value to convert. Can be null, an array, or any object.
.OUTPUTS
    System.String or $null
#>
function ConvertTo-SafeString {
	param([AllowNull()] [object]$Value)

	# If the value is null, return null to preserve the distinction between null and empty string.
	if ($null -eq $Value) {
		return $null
	}

	# If the value is an array, filter out nulls and join non-null elements with '; ' for readability.
	if ($Value -is [array]) {
		return (($Value | Where-Object { $null -ne $_ }) -join '; ')
	}

	return [string]$Value
}

<#
.SYNOPSIS
    Convert a Bluetooth device instance ID to a graph-friendly node ID.
.DESCRIPTION
    Generates a deterministic graph node ID by computing the SHA256 hash of the
    instance ID and formatting it with the node kind.
.PARAMETER Kind
    The type of Bluetooth node (adapter, radio, device, service, or component).
.PARAMETER InstanceId
    The Windows PnP instance ID of the device.
.OUTPUTS
    System.String in format 'windows.bluetooth.{Kind}.{hash}'
#>
function ConvertTo-SpsNodeId {
	param(
		[Parameter(Mandatory)] [string]$Kind,
		[Parameter(Mandatory)] [string]$InstanceId
	)

	# Compute a SHA256 hash of the instance ID to create a consistent, anonymized node ID.
	$bytes = [System.Text.Encoding]::UTF8.GetBytes($InstanceId.ToUpperInvariant())
	$hashBytes = [System.Security.Cryptography.SHA256]::HashData($bytes)
	$hash = [System.BitConverter]::ToString($hashBytes).Replace('-', '').Substring(0, 16).ToLowerInvariant()

	return "windows.bluetooth.$Kind.$hash"
}

<#
.SYNOPSIS
    Index PnP properties for the requested Bluetooth devices.
.DESCRIPTION
    Retrieves selected device properties in batches and groups rows by instance ID.
    Optionally includes all properties if VerboseProperties is specified.
.PARAMETER InstanceId
    The Windows PnP instance ID of the device.
.PARAMETER VerboseProperties
    Include all available PnP properties instead of just selected keys.
.OUTPUTS
    Hashtable keyed by Windows device instance ID.
#>
function Get-DevicePropertyMap {
	param(
		[AllowEmptyCollection()] [string[]]$InstanceId,
		[switch]$VerboseProperties
	)

	# These are the property keys that matter for Bluetooth correlation, driver
	# triage, and parent/child reconstruction.
	$propertyKeys = @(
		'DEVPKEY_Device_Parent',
		'DEVPKEY_Device_Children',
		'DEVPKEY_Device_BusReportedDeviceDesc',
		'DEVPKEY_Device_Manufacturer',
		'DEVPKEY_Device_Model',
		'DEVPKEY_Device_Service',
		'DEVPKEY_Device_Driver',
		'DEVPKEY_Device_DriverVersion',
		'DEVPKEY_Device_DriverDate',
		'DEVPKEY_Device_ProblemCode',
		'DEVPKEY_Device_ProblemStatus',
		'DEVPKEY_Device_LocationInfo',
		'DEVPKEY_Device_Address',
		'DEVPKEY_Device_RemovalPolicy'
	)

	$byDevice = @{}
	if (!$InstanceId.Count -or !(Get-Command Get-PnpDeviceProperty -ErrorAction SilentlyContinue)) { return $byDevice }
	$query = @{ ErrorAction = 'SilentlyContinue' }
	if (!$VerboseProperties) { $query.KeyName = $propertyKeys }
	for ($start = 0; $start -lt $InstanceId.Count; $start += 16) {
		$last = [Math]::Min($start + 15, $InstanceId.Count - 1)
		if ($InstanceId.Count -gt 1) {
			Write-Host "Reading Bluetooth properties for devices $($start + 1)–$($last + 1) of $($InstanceId.Count)…"
		}
		$rows = Get-PnpDeviceProperty -InstanceId $InstanceId[$start..$last] @query |
			Where-Object { $null -ne $_.PSObject.Properties['Data'] -and $null -ne $_.Data }
		foreach ($device in ($rows | Group-Object InstanceId)) {
			$properties = [ordered]@{}
			foreach ($property in $device.Group) {
				if ($property.KeyName -in $propertyKeys) {
					$properties[$property.KeyName.Substring('DEVPKEY_Device_'.Length)] = ConvertTo-SafeString $property.Data
				}
			}
			if ($VerboseProperties) {
				$properties['All'] = @($device.Group | Sort-Object KeyName | ForEach-Object {
					[PSCustomObject]@{ KeyName = $_.KeyName; Type = $_.Type; Data = ConvertTo-SafeString $_.Data }
				})
			}
			$byDevice[$device.Name] = [PSCustomObject]$properties
		}
	}
	# Some PnP providers omit individual devices from a multi-ID response.
	# Retry those IDs individually and make any remaining gap visible.
	$missing = @($InstanceId | Where-Object { !$byDevice.ContainsKey($_) })
	if ($missing.Count -and $InstanceId.Count -gt 1) { Write-Host "Retrying $($missing.Count) devices omitted by the provider…" }
	foreach ($id in $missing) {
		if ($InstanceId.Count -gt 1) {
			$single = Get-DevicePropertyMap -InstanceId @($id) -VerboseProperties:$VerboseProperties
			if ($single.ContainsKey($id)) { $byDevice[$id] = $single[$id] }
		}
		else { Write-Warning 'PnP returned no readable properties for this device.' }
	}
	return $byDevice
}

<#
.SYNOPSIS
    Determine the Bluetooth node kind from device properties.
.DESCRIPTION
    Classifies a Bluetooth device as adapter, radio, device, service, or component
    based on instance ID, friendly name, and CIM service information.
.PARAMETER Device
    The PnP device object.
.PARAMETER CimEntity
    The Win32_PnPEntity CIM object for the device, or null if unavailable.
.OUTPUTS
    System.String ('adapter', 'radio', 'device', 'service', or 'component')
#>
function Get-BluetoothNodeKind {
	param(
		[Parameter(Mandatory)] [object]$Device,
		[AllowNull()] [object]$CimEntity
	)

	$instanceId = [string]$Device.InstanceId
	$name = [string]$Device.FriendlyName
	if ([string]::IsNullOrWhiteSpace($name)) {
		$name = [string]$Device.Name
	}

	$service = $null
	if ($null -ne $CimEntity) {
		$service = [string]$CimEntity.Service
	}

	if ($instanceId -match '^(USB|PCI)\\' -and ($name -match 'adapter|radio|wireless|bluetooth' -or $service -match '^BTH')) {
		return 'adapter'
	}

	if ($instanceId -match '^BTH\\MS_BTH' -or $name -match 'radio|enumerator') {
		return 'radio'
	}

	if ($instanceId -match '^BTHENUM\\' -or $instanceId -match '^BTHLEDEVICE\\') {
		return 'device'
	}

	if ($name -match 'RFCOMM|Protocol|Service|Enumerator|LE Generic Attribute') {
		return 'service'
	}

	return 'component'
}

<#
.SYNOPSIS
    Determine the Bluetooth transport mechanism from the instance ID.
.DESCRIPTION
    Classifies the physical transport (USB, PCI, ACPI, BluetoothLE, BluetoothClassic,
    BluetoothBus, or Unknown) based on the PnP instance ID.
.PARAMETER InstanceId
    The Windows PnP instance ID of the device.
.OUTPUTS
    System.String ('USB', 'PCI', 'ACPI', 'BluetoothLE', 'BluetoothClassic', 'BluetoothBus', or 'Unknown')
#>
function Get-BluetoothTransport {
	param([Parameter(Mandatory)] [string]$InstanceId)

	switch -Regex ($InstanceId) {
		'^USB\\' { return 'USB' }
		'^PCI\\' { return 'PCI' }
		'^ACPI\\' { return 'ACPI' }
		'^BTHLEDEVICE\\' { return 'BluetoothLE' }
		'^BTHENUM\\' { return 'BluetoothClassic' }
		'^BTH\\' { return 'BluetoothBus' }
		default { return 'Unknown' }
	}
}

<#
.SYNOPSIS
    Extract a potential Bluetooth address from the instance ID.
.DESCRIPTION
    Attempts to extract a 48-bit Bluetooth address (in colon-separated format)
    from the instance ID by matching hexadecimal patterns.
.PARAMETER InstanceId
    The Windows PnP instance ID of the device.
.OUTPUTS
    System.String in colon-separated MAC address format, or $null if no address is found
#>
function Get-BluetoothAddressCandidate {
	param([Parameter(Mandatory)] [string]$InstanceId)

	$regexMatches = [regex]::Matches($InstanceId, '([0-9A-Fa-f]{12})')
	if ($regexMatches.Count -eq 0) {
		return $null
	}

	$raw = $regexMatches[$regexMatches.Count - 1].Groups[1].Value.ToUpperInvariant()
	return (($raw -split '(.{2})' | Where-Object { $_ }) -join ':')
}

<#
.SYNOPSIS
    Build a map of Bluetooth drivers from Win32_PnPSignedDriver.
.DESCRIPTION
    Queries WMI for signed drivers in the Bluetooth class and returns a hashtable
    keyed by device ID for quick lookup.
.OUTPUTS
    System.Collections.Hashtable with device IDs as keys and Win32_PnPSignedDriver objects as values
#>
function Get-BluetoothDriverMap {
	$driverMap = @{}

	try {
		Get-CimInstance -ClassName Win32_PnPSignedDriver -Filter "DeviceClass = 'Bluetooth'" -OperationTimeoutSec 20 -ErrorAction Stop |
			ForEach-Object {
				if (-not [string]::IsNullOrWhiteSpace($_.DeviceID)) {
					$driverMap[$_.DeviceID.ToUpperInvariant()] = $_
				}
			}
	}
	catch {
		Write-Warning "Unable to query Win32_PnPSignedDriver: $($_.Exception.Message)"
	}

	return $driverMap
}

<#
.SYNOPSIS
    Build a map of Bluetooth CIM entities from Win32_PnPEntity.
.DESCRIPTION
    Queries WMI for PnP entities in the Bluetooth class and returns a hashtable
    keyed by device ID for quick lookup.
.OUTPUTS
    System.Collections.Hashtable with device IDs as keys and Win32_PnPEntity objects as values
#>
function Get-BluetoothCimEntityMap {
	$entityMap = @{}

	try {
		Get-CimInstance -ClassName Win32_PnPEntity -Filter "PNPClass = 'Bluetooth'" -OperationTimeoutSec 20 -ErrorAction Stop |
			ForEach-Object {
				if (-not [string]::IsNullOrWhiteSpace($_.DeviceID)) {
					$entityMap[$_.DeviceID.ToUpperInvariant()] = $_
				}
			}
	}
	catch {
		Write-Warning "Unable to query Win32_PnPEntity: $($_.Exception.Message)"
	}

	return $entityMap
}

<#
.SYNOPSIS
    Create a Bluetooth posture finding object.
.DESCRIPTION
    Constructs a structured finding record for issues or observations related
    to the Bluetooth surface.
.PARAMETER Severity
    The severity level (INFO, WARNING, or ERROR).
.PARAMETER Category
    The finding category (Bluetooth, Driver, Correlation, etc.).
.PARAMETER Name
    The display name or title of the finding.
.PARAMETER Details
    A detailed description of the finding.
.PARAMETER Recommendation
    Recommended remediation or investigation steps.
.PARAMETER Source
    The source tool or data source that generated the finding.
.OUTPUTS
    System.Management.Automation.PSCustomObject
#>
function New-BluetoothFinding {
	param(
		[Parameter(Mandatory)] [string]$Severity,
		[Parameter(Mandatory)] [string]$Category,
		[Parameter(Mandatory)] [string]$Name,
		[Parameter(Mandatory)] [string]$Details,
		[Parameter(Mandatory)] [string]$Recommendation,
		[Parameter(Mandatory)] [string]$Source
	)

	return [PSCustomObject]@{
		Severity       = $Severity
		Category       = $Category
		Name           = $Name
		Details        = $Details
		Recommendation = $Recommendation
		Source         = $Source
	}
}

<#
.SYNOPSIS
    Build a complete graph-oriented Bluetooth surface map.
.DESCRIPTION
    Aggregates Bluetooth adapter, radio, device, and service nodes from PnP and CIM
    data. Constructs edges for parent-child relationships and generates findings
    for posture analysis.
.PARAMETER IncludeAllStatuses
    Include devices with non-OK PnP status.
.PARAMETER IncludeDeviceProperties
    Include detailed PnP device properties for each node.
.OUTPUTS
    System.Management.Automation.PSCustomObject with Metadata, Summary, Nodes, Edges, and Findings
#>
function Get-BluetoothSurfaceMap {
	[CmdletBinding()]
	param(
		[switch]$IncludeAllStatuses,
		[switch]$IncludeDeviceProperties
	)

	# Ensure the OS is Windows and the Get-PnpDevice cmdlet is available.
	if (-not $IsWindows) {
		throw 'Bluetooth surface mapping currently requires PowerShell 7+ on Windows.'
	}
	elseif (-not (Get-Command -Name Get-PnpDevice -ErrorAction SilentlyContinue)) {
		throw 'The Get-PnpDevice cmdlet is unavailable. Ensure the PnpDevice module is available.'
	}

	# Log operating parameters and environment context.
	$generatedAt = Get-UtcStamp
	$computerName = if ($env:COMPUTERNAME) { $env:COMPUTERNAME } else { [System.Environment]::MachineName }
	Write-Host "Reading Bluetooth device metadata…"
	$entityMap = Get-BluetoothCimEntityMap
	Write-Host "Reading Bluetooth drivers…"
	$driverMap = Get-BluetoothDriverMap

	# Collect Bluetooth PnP devices, optionally filtering by status.
	Write-Host "Enumerating Bluetooth devices…"
	$pnpDevices = @(Get-PnpDevice -Class Bluetooth -ErrorAction Stop)
	if (-not $IncludeAllStatuses) {
		$pnpDevices = @($pnpDevices | Where-Object { $_.Status -eq 'OK' })
		Write-Verbose ('Filtered to {0} OK-status Bluetooth devices.' -f $pnpDevices.Count)
	}

	$nodes = @()
	$edges = @()
	$findings = @()
	$instanceToNodeId = @{}
	$parentReferences = @{}
	$sortedPnpDevices = @($pnpDevices | Sort-Object InstanceId)
	$totalDevices = $sortedPnpDevices.Count
	$currentDevice = 0
	$deviceIds = @($sortedPnpDevices | ForEach-Object { $_.InstanceId })
	$propertyMap = Get-DevicePropertyMap -InstanceId $deviceIds -VerboseProperties:$IncludeDeviceProperties

	try {
		foreach ($device in $sortedPnpDevices) {
			$currentDevice++
			# Surface progress so long-running scans show useful activity instead of a
			# silent pause while the loop resolves CIM, driver, and PnP properties.
			if ($totalDevices -gt 0) {
				$percentComplete = [math]::Min(100, [int][math]::Round(($currentDevice / $totalDevices) * 100))
				[WindowsConsoleFormatter]::WriteProgress(
					'Building Bluetooth surface map',
					"Processed $currentDevice of $totalDevices devices",
					$percentComplete,
					1
				)
			}

			$instanceId = [string]$device.InstanceId
			$lookupId = $instanceId.ToUpperInvariant()
			$cimEntity = $entityMap[$lookupId]
			$driver = $driverMap[$lookupId]
			$kind = Get-BluetoothNodeKind -Device $device -CimEntity $cimEntity
			$nodeId = ConvertTo-SpsNodeId -Kind $kind -InstanceId $instanceId
			$instanceToNodeId[$lookupId] = $nodeId

			$properties = if ($propertyMap.ContainsKey($instanceId)) { $propertyMap[$instanceId] } else { [PSCustomObject]@{} }
			if ($null -ne $properties.PSObject.Properties['Parent'] -and -not [string]::IsNullOrWhiteSpace($properties.Parent)) {
				$parentReferences[$lookupId] = [string]$properties.Parent
			}

			$node = [PSCustomObject]@{
				Id                 = $nodeId
				Kind               = $kind
				Name               = if ($device.FriendlyName) { $device.FriendlyName } else { $device.Name }
				Status             = $device.Status
				Class              = $device.Class
				InstanceId         = $instanceId
				Transport          = Get-BluetoothTransport -InstanceId $instanceId
				AddressCandidate   = Get-BluetoothAddressCandidate -InstanceId $instanceId
				Manufacturer       = if ($cimEntity) { $cimEntity.Manufacturer } else { $null }
				Service            = if ($cimEntity) { $cimEntity.Service } else { $null }
				ConfigManagerError = if ($cimEntity) { $cimEntity.ConfigManagerErrorCode } else { $null }
				Present            = if ($cimEntity) { $cimEntity.Present } else { $null }
				DriverProvider     = if ($driver) { $driver.DriverProviderName } else { $null }
				DriverVersion      = if ($driver) { $driver.DriverVersion } else { $null }
				DriverDate         = if ($driver) { $driver.DriverDate } else { $null }
				InfName            = if ($driver) { $driver.InfName } else { $null }
				Properties         = $properties
			}

			$nodes += $node

			if ($node.Status -ne 'OK') {
				$findings += New-BluetoothFinding -Severity 'WARNING' -Category 'Bluetooth' -Name $node.Name -Details "PnP status is $($node.Status)." -Recommendation 'Review Device Manager, driver health, and recent pairing or driver changes.' -Source 'Get-PnpDevice'
			}

			if ($null -ne $node.ConfigManagerError -and $node.ConfigManagerError -ne 0) {
				$findings += New-BluetoothFinding -Severity 'WARNING' -Category 'Bluetooth' -Name $node.Name -Details "ConfigManagerErrorCode=$($node.ConfigManagerError)." -Recommendation 'Investigate the PnP configuration error code for this Bluetooth node.' -Source 'Win32_PnPEntity'
			}

			if ($kind -eq 'adapter' -and [string]::IsNullOrWhiteSpace($node.DriverVersion)) {
				$findings += New-BluetoothFinding -Severity 'INFO' -Category 'Driver' -Name $node.Name -Details 'No signed driver metadata was correlated for this adapter.' -Recommendation 'Confirm adapter driver inventory through OEM tooling if this host requires strict hardware baselines.' -Source 'Win32_PnPSignedDriver'
			}
		}

		foreach ($entry in $parentReferences.GetEnumerator()) {
			$childLookup = $entry.Key
			$parentLookup = ([string]$entry.Value).ToUpperInvariant()
			if ($instanceToNodeId.ContainsKey($childLookup) -and $instanceToNodeId.ContainsKey($parentLookup)) {
				$edges += [PSCustomObject]@{
					SourceId     = $instanceToNodeId[$parentLookup]
					TargetId     = $instanceToNodeId[$childLookup]
					Relationship = 'PnpParent'
					Source       = 'DEVPKEY_Device_Parent'
				}
			}
		}
	}
	finally {
		[WindowsConsoleFormatter]::CompleteProgress(1)
	}

	$adapterNodes = @($nodes | Where-Object { $_.Kind -eq 'adapter' })
	$radioNodes = @($nodes | Where-Object { $_.Kind -eq 'radio' })
	$deviceNodes = @($nodes | Where-Object { $_.Kind -eq 'device' })
	$serviceNodes = @($nodes | Where-Object { $_.Kind -eq 'service' })

	if ($adapterNodes.Count -eq 0) {
		$findings += New-BluetoothFinding -Severity 'INFO' -Category 'Bluetooth' -Name 'Adapter inventory' -Details 'No Bluetooth adapter nodes were found in the filtered PnP inventory.' -Recommendation 'Use -IncludeAllStatuses if disabled or problem devices should be included.' -Source 'Get-PnpDevice'
	}

	$duplicateAddresses = @(
		$nodes |
			Where-Object { -not [string]::IsNullOrWhiteSpace($_.AddressCandidate) } |
			Group-Object AddressCandidate |
			Where-Object { $_.Count -gt 1 }
	)
	foreach ($group in $duplicateAddresses) {
		$findings += New-BluetoothFinding -Severity 'INFO' -Category 'Correlation' -Name $group.Name -Details "Address candidate appears on $($group.Count) nodes." -Recommendation 'This can be normal for service fan-out; review if unexpected duplicate device identities appear.' -Source 'InstanceId parsing'
	}

	return [PSCustomObject]@{
		Metadata = [PSCustomObject]@{
			Tool                 = 'map-bluetooth-surface'
			Vendor               = 'Superpower Shell'
			GeneratedAtUtc       = $generatedAt
			ComputerName         = $computerName
			IncludeAllStatuses   = [bool]$IncludeAllStatuses
			IncludeDeviceDetails = [bool]$IncludeDeviceProperties
			Sources              = @('Get-PnpDevice', 'Get-PnpDeviceProperty', 'Win32_PnPEntity', 'Win32_PnPSignedDriver')
		}
		Summary  = [PSCustomObject]@{
			TotalNodes   = $nodes.Count
			Adapters     = $adapterNodes.Count
			Radios       = $radioNodes.Count
			Devices      = $deviceNodes.Count
			Services     = $serviceNodes.Count
			Edges        = $edges.Count
			Findings     = $findings.Count
			StatusCounts = @($nodes | Group-Object Status | ForEach-Object { [PSCustomObject]@{ Status = $_.Name; Count = $_.Count } })
			KindCounts   = @($nodes | Group-Object Kind | ForEach-Object { [PSCustomObject]@{ Kind = $_.Name; Count = $_.Count } })
			TransportMap = @($nodes | Group-Object Transport | ForEach-Object { [PSCustomObject]@{ Transport = $_.Name; Count = $_.Count } })
		}
		Nodes    = @($nodes)
		Edges    = @($edges | Sort-Object SourceId, TargetId, Relationship)
		Findings = @($findings)
	}
}

$report = Get-BluetoothSurfaceMap -IncludeAllStatuses:$IncludeAllStatuses -IncludeDeviceProperties:$IncludeDeviceProperties

$report | ConvertTo-Json -Depth 12 | Set-Content -Path $OutputJson -Encoding UTF8

# Emit a flattened CSV view for quick inspection and spreadsheet-friendly triage.
$csvRows = $report.Nodes | ForEach-Object {
	[PSCustomObject]@{
		Id                 = $_.Id
		Kind               = $_.Kind
		Name               = $_.Name
		Status             = $_.Status
		Transport          = $_.Transport
		AddressCandidate   = $_.AddressCandidate
		Manufacturer       = $_.Manufacturer
		Service            = $_.Service
		ConfigManagerError = $_.ConfigManagerError
		Present            = $_.Present
		DriverProvider     = $_.DriverProvider
		DriverVersion      = $_.DriverVersion
		DriverDate         = $_.DriverDate
		InfName            = $_.InfName
		InstanceId         = $_.InstanceId
	}
}
$csvRows | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

[WindowsConsoleFormatter]::WriteSection('Run Summary', [System.ConsoleColor]::Green)
[WindowsConsoleFormatter]::WriteKeyValue('Nodes', $report.Summary.TotalNodes)
[WindowsConsoleFormatter]::WriteKeyValue('Edges', $report.Summary.Edges)
[WindowsConsoleFormatter]::WriteKeyValue('Findings', $report.Summary.Findings)
[WindowsConsoleFormatter]::WriteKeyValue('JSON', (Resolve-Path -Path $OutputJson).Path, [System.ConsoleColor]::Gray, [System.ConsoleColor]::Cyan)
[WindowsConsoleFormatter]::WriteKeyValue('CSV', (Resolve-Path -Path $OutputCsv).Path, [System.ConsoleColor]::Gray, [System.ConsoleColor]::Cyan)

if ($PassThru) {
	$report
}
