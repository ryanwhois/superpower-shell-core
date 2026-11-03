<#
.SYNOPSIS
    Reset one or more Windows Bluetooth adapters.
.DESCRIPTION
    Discovers physical Bluetooth adapters, disables each selected adapter, waits
    for the requested interval, and enables it again. The enable operation is
    attempted from a finally block so a failure after disable does not
    intentionally leave the adapter offline. Administrator rights are required
    for execution; use -WhatIf to preview without elevation.
.PARAMETER InstanceId
    Exact PnP instance ID(s) to reset.a When omitted, physical Bluetooth adapters
    are discovered automatically.
.PARAMETER Name
    Wildcard friendly-name filter applied to discovered physical adapters.
.PARAMETER DelaySeconds
    Seconds to wait between disabling and enabling an adapter. Defaults to 2.
.PARAMETER PassThru
    Return one result object per selected adapter.
.EXAMPLE
    pwsh ./windows/bluetooth/reset-bluetooth-adapter.ps1 -WhatIf
.EXAMPLE
    pwsh ./windows/bluetooth/reset-bluetooth-adapter.ps1 -Name '*Intel*' -Confirm:$false
.EXAMPLE
    sps reset-bluetooth-adapter -InstanceId 'USB\VID_8087&PID_0033\001122334455' -Confirm:$false -PassThru
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
	[string[]]$InstanceId,
	[string]$Name = '*',
	[ValidateRange(0, 30)]
	[int]$DelaySeconds = 2,
	[switch]$PassThru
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

function Test-IsAdministrator {
	<#
    .SYNOPSIS
        Determine whether the current PowerShell session has Administrator rights.
    .DESCRIPTION
        Resolves the current Windows identity and checks membership in the local
        Administrators group. The reset operation requires elevation when not
        running in preview mode.
    .OUTPUTS
        System.Boolean. True when elevated; otherwise false.
    #>
	$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
	$principal = [Security.Principal.WindowsPrincipal]::new($identity)
	return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-PhysicalBluetoothAdapter {
	<#
    .SYNOPSIS
        Discover physical Bluetooth adapters from local PnP inventory.
    .DESCRIPTION
        Correlates PnP Bluetooth devices with optional CIM entity metadata to
        identify adapter-class hardware while filtering out common peripheral
        endpoints. The function returns candidate devices that can be safely reset.
    .OUTPUTS
        Microsoft.Management.Infrastructure.CimInstance or PnP device objects.
    #>
	[CmdletBinding()]
	param()

	Write-Verbose 'Discovering physical Bluetooth adapters from PnP inventory.'
	$cimByInstanceId = @{}
	if (Get-Command -Name Get-CimInstance -ErrorAction SilentlyContinue) {
		try {
			Get-CimInstance -ClassName Win32_PnPEntity -Filter "PNPClass = 'Bluetooth'" -ErrorAction Stop |
				ForEach-Object { $cimByInstanceId[[string]$_.DeviceID] = $_ }
			Write-Verbose "Loaded $($cimByInstanceId.Count) Bluetooth CIM entities for correlation."
		}
		catch {
			Write-Verbose "Bluetooth CIM correlation was unavailable: $($_.Exception.Message)"
		}
	}

	@(Get-PnpDevice -Class Bluetooth -ErrorAction Stop) | Where-Object {
		$id = [string]$_.InstanceId
		$friendlyName = [string]$_.FriendlyName
		$cimEntity = $cimByInstanceId[$id]
		$service = if ($null -ne $cimEntity) { [string]$cimEntity.Service } else { '' }

		$isPhysicalAdapter = ($id -match '^(USB|PCI)\\') -and
		($friendlyName -match '(?i)bluetooth|adapter|radio|wireless' -or $service -match '^BTH')
		Write-Verbose "PnP candidate '$friendlyName' [$id], service '$service', physical adapter: $isPhysicalAdapter"
		$isPhysicalAdapter
	}
}

function Resolve-BluetoothAdapter {
	<#
    .SYNOPSIS
        Resolve the final set of adapters targeted for reset.
    .DESCRIPTION
        Prefers explicit -InstanceId values when supplied and validates each
        entry belongs to the Bluetooth class. Otherwise discovers physical
        adapters and applies the provided friendly-name wildcard pattern.
    .PARAMETER RequestedInstanceId
        Optional explicit PnP instance IDs to resolve directly.
    .PARAMETER NamePattern
        Wildcard name filter applied during discovery mode.
    .OUTPUTS
        PnP device objects sorted by unique InstanceId.
    #>
	[CmdletBinding()]
	param(
		[string[]]$RequestedInstanceId,
		[Parameter(Mandatory)][string]$NamePattern
	)

	$requestedIds = @($RequestedInstanceId | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
	if ($requestedIds.Count -gt 0) {
		Write-Verbose "Resolving $($requestedIds.Count) explicit adapter instance ID(s)."
		$resolved = foreach ($id in $requestedIds) {
			$device = Get-PnpDevice -InstanceId $id -ErrorAction Stop
			if ($null -eq $device) {
				throw "PnP device '$id' was not found."
			}
			if ([string]$device.Class -ne 'Bluetooth') {
				throw "PnP device '$id' is not in the Bluetooth class."
			}
			Write-Verbose "Resolved explicit adapter '$([string]$device.FriendlyName)' [$id]."
			$device
		}
	}
	else {
		Write-Verbose "Resolving adapters using friendly-name pattern '$NamePattern'."
		$resolved = @(Get-PhysicalBluetoothAdapter | Where-Object FriendlyName -Like $NamePattern)
	}

	$uniqueResolved = @($resolved | Sort-Object InstanceId -Unique)
	Write-Verbose "Resolved $($uniqueResolved.Count) adapter(s) for reset."
	return $uniqueResolved
}

function Reset-BluetoothPnpAdapter {
	<#
    .SYNOPSIS
        Disable and then re-enable a single Bluetooth adapter.
    .DESCRIPTION
        Performs the adapter reset sequence and guarantees an enable attempt when
        disable succeeds. Emits verbose runtime details for each step so operators
        can diagnose timing or command failures quickly.
    .PARAMETER Adapter
        Adapter object containing InstanceId and FriendlyName fields.
    .PARAMETER WaitSeconds
        Delay between disable and enable operations.
    #>
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)][object]$Adapter,
		[Parameter(Mandatory)][int]$WaitSeconds
	)

	$adapterName = if ([string]::IsNullOrWhiteSpace([string]$Adapter.FriendlyName)) {
		[string]$Adapter.InstanceId
	}
	else {
		[string]$Adapter.FriendlyName
	}

	$disabled = $false
	try {
		Write-Verbose "Disabling adapter '$adapterName' [$($Adapter.InstanceId)]."
		Disable-PnpDevice -InstanceId $Adapter.InstanceId -Confirm:$false -ErrorAction Stop
		$disabled = $true
		Write-Information "Disabled adapter '$adapterName'." -InformationAction Continue
		if ($WaitSeconds -gt 0) {
			Write-Verbose "Waiting $WaitSeconds second(s) before re-enabling '$adapterName'."
			Start-Sleep -Seconds $WaitSeconds
		}
	}
	catch {
		throw "Failed to disable adapter '$adapterName' [$($Adapter.InstanceId)]: $($_.Exception.Message)"
	}
	finally {
		if ($disabled) {
			try {
				Write-Verbose "Re-enabling adapter '$adapterName' [$($Adapter.InstanceId)]."
				Enable-PnpDevice -InstanceId $Adapter.InstanceId -Confirm:$false -ErrorAction Stop
				Write-Information "Re-enabled adapter '$adapterName'." -InformationAction Continue
			}
			catch {
				throw "Adapter '$adapterName' was disabled but could not be re-enabled: $($_.Exception.Message)"
			}
		}
	}
}

# Validate that the required PnpDevice cmdlets are available.
foreach ($commandName in 'Get-PnpDevice', 'Disable-PnpDevice', 'Enable-PnpDevice') {
	if (-not (Get-Command -Name $commandName -ErrorAction SilentlyContinue)) {
		throw "Required PnpDevice command '$commandName' is unavailable. Run this tool on Windows with the PnpDevice module installed."
	}
}

# Validate that at least one adapter is selected for reset.
$adapters = @(Resolve-BluetoothAdapter -RequestedInstanceId $InstanceId -NamePattern $Name)
if ($adapters.Count -eq 0) {
	throw 'No physical Bluetooth adapters matched the requested selection. Use -InstanceId for an exact PnP device.'
}
Write-Verbose "Selected $($adapters.Count) adapter(s): $((@($adapters.InstanceId) -join ', '))."

# Print a banner and summary of the reset operation.
[WindowsConsoleFormatter]::WriteBanner(
	'Superpower Shell · Bluetooth Adapter Reset',
	@(
		"Disables and reenables $($adapters.Count) selected physical Bluetooth adapter(s).",
		"Delay between disable/enable: $DelaySeconds second(s).",
		'Connected Bluetooth peripherals will briefly disconnect.'
	)
)

# Reset each adapter and collect results for reporting.
$results = foreach ($adapter in $adapters) {
	$displayName = if ([string]::IsNullOrWhiteSpace([string]$adapter.FriendlyName)) {
		[string]$adapter.InstanceId
	}
	else {
		[string]$adapter.FriendlyName
	}

	$target = "$displayName [$($adapter.InstanceId)]"
	if (-not $PSCmdlet.ShouldProcess($target, 'Disable and reenable Bluetooth adapter')) {
		[WindowsConsoleFormatter]::WriteLine("Preview: would reset $target", [ConsoleColor]::Yellow, $false)
		[PSCustomObject]@{
			Adapter        = $displayName
			InstanceId     = [string]$adapter.InstanceId
			PreviousStatus = [string]$adapter.Status
			CurrentStatus  = [string]$adapter.Status
			Result         = 'Preview'
		}
		continue
	}

	if (-not (Test-IsAdministrator)) {
		throw 'Administrator rights are required to reset a Bluetooth adapter. Relaunch PowerShell as Administrator or use -WhatIf.'
	}

	# Output operation start info for the current adapter.
	[WindowsConsoleFormatter]::WriteLine("Resetting $displayName [$($adapter.InstanceId)]...", [ConsoleColor]::Cyan, $false)
	Write-Verbose "Starting reset workflow for '$displayName' with previous status '$([string]$adapter.Status)'."
	Reset-BluetoothPnpAdapter -Adapter $adapter -WaitSeconds $DelaySeconds
	$current = Get-PnpDevice -InstanceId $adapter.InstanceId -ErrorAction Stop
	$resultState = if ([string]$current.Status -eq 'OK') { 'Reset' } else { 'EnabledWithWarning' }
	if ($resultState -eq 'EnabledWithWarning') {
		Write-Warning "Adapter '$displayName' is enabled but reported status '$([string]$current.Status)'."
	}

	[PSCustomObject]@{
		Adapter        = $displayName
		InstanceId     = [string]$adapter.InstanceId
		PreviousStatus = [string]$adapter.Status
		CurrentStatus  = [string]$current.Status
		Result         = $resultState
	}
}

# Report results to the console with color-coded status.
foreach ($result in $results) {
	$color = if ($result.Result -eq 'Reset') { [ConsoleColor]::Green } elseif ($result.Result -eq 'Preview') { [ConsoleColor]::Yellow } else { [ConsoleColor]::DarkYellow }
	[WindowsConsoleFormatter]::WriteLine("$($result.Adapter): $($result.Result) (status: $($result.CurrentStatus))", $color, $false)
}

# Report completion of the reset workflow.
Write-Information "Completed Bluetooth adapter reset workflow for $($results.Count) adapter(s)." -InformationAction Continue

# Return results if requested.
if ($PassThru) {
	$results
}
