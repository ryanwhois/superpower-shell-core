<#
.SYNOPSIS
    Diagnose Windows keyboards, mice, HID, USB, Bluetooth, and other peripherals.
.DESCRIPTION
    Collects current or historical PnP state, Configuration Manager problem
    codes, driver metadata, supporting service state, and recent System events.
    Writes a versioned JSON report plus a flat device CSV. This command is
    read-only and does not require elevation.
.PARAMETER Class
    Supported PnP classes to include. Defaults to common local peripheral classes.
.PARAMETER Name
    Wildcard friendly-name filter.
.PARAMETER InstanceId
    Optional exact PnP instance IDs. Exact selections override class discovery.
.PARAMETER IncludeDisconnected
    Include historical and currently disconnected device entries.
.PARAMETER IncludeDeviceProperties
    Include driver provider, version, date, manufacturer, and service properties.
.PARAMETER EventLookbackHours
    Number of hours of recent System events to inspect.
.PARAMETER MaxEvents
    Maximum number of relevant events to include.
.PARAMETER OutputJson
    Versioned JSON report path.
.PARAMETER OutputCsv
    Flat device inventory CSV path.
.PARAMETER PassThru
    Return the full report object.
.EXAMPLE
    sps get-peripheral-diagnostics
.EXAMPLE
    sps get-peripheral-diagnostics -Class Keyboard,Mouse,HIDClass -EventLookbackHours 168 -PassThru
.EXAMPLE
    pwsh ./windows/peripherals/get-peripheral-diagnostics.ps1 -IncludeDisconnected
#>
[CmdletBinding()]
param(
	[string[]]$Class = @('Keyboard', 'Mouse', 'HIDClass', 'Bluetooth', 'USB', 'USBDevice', 'AudioEndpoint', 'Camera', 'Image', 'MEDIA', 'Monitor', 'Ports', 'Printer', 'Biometric', 'WPD'),
	[string]$Name = '*',
	[string[]]$InstanceId,
	[switch]$IncludeDisconnected,
	[bool]$IncludeDeviceProperties = $true,
	[ValidateRange(1, 8760)]
	[int]$EventLookbackHours = 72,
	[ValidateRange(1, 1000)]
	[int]$MaxEvents = 200,
	[string]$OutputJson = $null,
	[string]$OutputCsv = $null,
	[switch]$PassThru
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'get-peripheral-diagnostics/peripheral-diagnostics.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'get-peripheral-diagnostics/peripheral-devices.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputJson, $OutputCsv)

$windowsOutputFormatterPath = Join-Path $PSScriptRoot '..\utils\windows-output.ps1'
if (-not (Test-Path -LiteralPath $windowsOutputFormatterPath -PathType Leaf)) {
	throw "Shared Windows console formatter not found: $windowsOutputFormatterPath"
}
. (Resolve-Path -LiteralPath $windowsOutputFormatterPath)

$modulePath = Join-Path $PSScriptRoot 'SuperpowerShell.Peripherals.psd1'
Assert-SpsPackageFile -Path $modulePath
Assert-SpsPackageFile -Path (Join-Path $PSScriptRoot 'SuperpowerShell.Peripherals.psm1')
Import-Module $modulePath -Force -ErrorAction Stop

# Evidence Collection
$devices = @(Get-SpsPeripheralDevice `
	-Class $Class `
	-Name $Name `
	-InstanceId $InstanceId `
	-IncludeDisconnected:$IncludeDisconnected `
	-IncludeDeviceProperties:$IncludeDeviceProperties)
$events = @(Get-SpsPeripheralEvent -Since ([DateTimeOffset]::Now.AddHours(-$EventLookbackHours)) -MaxEvents $MaxEvents)
$services = @(Get-SpsPeripheralService)
$report = Get-SpsPeripheralDiagnosticReport -Device $devices -EventRecord $events -Service $services

# Report Serialization
$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $OutputJson -Encoding utf8
if ($devices.Count -gt 0) {
	$devices | Export-Csv -LiteralPath $OutputCsv -NoTypeInformation -Encoding utf8
}
else {
	[pscustomobject]@{
		Class = ''
		FriendlyName = ''
		Status = 'NoMatchingDevices'
		Health = 'Information'
		Present = $false
		InstanceId = ''
		Manufacturer = ''
		Service = ''
		ProblemCode = 0
		Problem = 'No devices matched the selected filters.'
		DriverProvider = ''
		DriverVersion = ''
		DriverDate = ''
		IsCriticalInput = $false
		Recommendation = 'Review -Class, -Name, or -InstanceId and rerun the command.'
	} | Export-Csv -LiteralPath $OutputCsv -NoTypeInformation -Encoding utf8
}

# Result Summary
[WindowsConsoleFormatter]::WriteBanner(
	'Superpower Shell · Peripheral Diagnostics',
	@(
		"Devices: $($report.Summary.Devices) ($($report.Summary.ProblemDevices) reporting problems).",
		"Recent critical driver events: $($report.Summary.CriticalEvents).",
		"Artifacts: $OutputJson and $OutputCsv"
	)
)

$summaryColor = if ($report.Summary.ProblemDevices -gt 0 -or $report.Summary.CriticalEvents -gt 0) { [ConsoleColor]::Yellow } else { [ConsoleColor]::Green }
[WindowsConsoleFormatter]::WriteLine("Peripheral diagnostics completed with $($report.Summary.Findings) finding(s).", $summaryColor, $false)

foreach ($finding in @($report.Findings | Select-Object -First 10)) {
	$color = if ($finding.Severity -eq 'Critical') { [ConsoleColor]::Red } elseif ($finding.Severity -in @('Error', 'Warning')) { [ConsoleColor]::Yellow } else { [ConsoleColor]::Gray }
	[WindowsConsoleFormatter]::WriteLine("[$($finding.Severity)] $($finding.Subject): $($finding.Recommendation)", $color, $false)
}

if ($PassThru) {
	$report
}
