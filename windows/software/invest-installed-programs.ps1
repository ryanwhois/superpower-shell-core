<#
.SYNOPSIS
    Investigate installed program entries and detect stale Add/Remove Programs records.
.DESCRIPTION
    Reads uninstall registry keys and classifies entries as healthy, stale, or review-needed.
    The script can also detect duplicate entries and optionally include Win32_Product data.
.PARAMETER OutputJson
    Path for JSON findings output.
.PARAMETER OutputCsv
    Path for CSV findings output.
.PARAMETER IncludeWmi
    Include Win32_Product inventory. Disabled by default because it can be slow.
.EXAMPLE
    .\windows\software\invest-installed-programs.ps1 -OutputJson windows-program-inventory.json
#>
param(
	[string]$OutputJson = $null,
	[string]$OutputCsv = $null,
	[switch]$IncludeWmi
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'invest-installed-programs/windows-program-inventory.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'invest-installed-programs/windows-program-inventory.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

function Get-PropertyValue {
	param(
		[Parameter(Mandatory)]$Object,
		[Parameter(Mandatory)][string]$Name
	)

	$prop = $Object.PSObject.Properties[$Name]
	if ($null -eq $prop) { return '' }
	return [string]$prop.Value
}

function Test-InstallPath {
	param([string]$PathValue)
	if ([string]::IsNullOrWhiteSpace($PathValue)) { return $false }
	return (Test-Path -LiteralPath $PathValue -ErrorAction SilentlyContinue)
}

function Test-UninstallCommand {
	param([string]$CommandValue)
	if ([string]::IsNullOrWhiteSpace($CommandValue)) { return $false }

	$candidate = $CommandValue.Trim()
	if ($candidate.StartsWith('"')) {
		$endQuote = $candidate.IndexOf('"', 1)
		if ($endQuote -gt 1) {
			$candidate = $candidate.Substring(1, $endQuote - 1)
		}
	}
	else {
		$candidate = ($candidate -split '\s+')[0]
	}

	return (Test-Path -LiteralPath $candidate -ErrorAction SilentlyContinue)
}

function Get-EntryState {
	param(
		[bool]$HasUninstallCommand,
		[bool]$HasInstallPath,
		[string]$Publisher,
		[string]$DisplayName
	)

	if (-not $HasUninstallCommand -and -not $HasInstallPath) {
		return 'PotentiallyOrphaned'
	}
	if (-not $HasUninstallCommand) {
		return 'MissingUninstallCommand'
	}
	if (-not $HasInstallPath) {
		return 'MissingInstallPath'
	}
	if ([string]::IsNullOrWhiteSpace($Publisher) -and $DisplayName -match 'Update|Runtime|Redistributable') {
		return 'ReviewPublisher'
	}
	return 'Healthy'
}

$regPaths = @(
	'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
	'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
	'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
)

$records = @()
foreach ($path in $regPaths) {
	$items = Get-ItemProperty -Path $path -ErrorAction SilentlyContinue
	foreach ($item in $items) {
		$displayName = Get-PropertyValue -Object $item -Name 'DisplayName'
		if ([string]::IsNullOrWhiteSpace($displayName)) { continue }

		$installPathValue = ''
		$installLocation = Get-PropertyValue -Object $item -Name 'InstallLocation'
		$displayIcon = Get-PropertyValue -Object $item -Name 'DisplayIcon'
		$publisher = Get-PropertyValue -Object $item -Name 'Publisher'
		$displayVersion = Get-PropertyValue -Object $item -Name 'DisplayVersion'
		$uninstallString = Get-PropertyValue -Object $item -Name 'UninstallString'

		if (-not [string]::IsNullOrWhiteSpace($installLocation)) {
			$installPathValue = $installLocation
		}
		elseif (-not [string]::IsNullOrWhiteSpace($displayIcon)) {
			$installPathValue = Split-Path -Path $displayIcon -Parent
		}

		$hasInstallPath = Test-InstallPath -PathValue $installPathValue
		$hasUninstall = Test-UninstallCommand -CommandValue $uninstallString
		$state = Get-EntryState -HasUninstallCommand $hasUninstall -HasInstallPath $hasInstallPath -Publisher $publisher -DisplayName $displayName

		$records += [PSCustomObject]@{
			Id                  = [string]($item.PSChildName)
			Name                = [string]$displayName
			Version             = [string]$displayVersion
			Publisher           = [string]$publisher
			Scope               = if ($path.StartsWith('HKCU')) { 'CurrentUser' } else { 'Machine' }
			InstallLocation     = [string]$installPathValue
			UninstallString     = [string]$uninstallString
			RegistryPath        = [string]$item.PSPath
			Source              = 'Registry'
			HasInstallPath      = $hasInstallPath
			HasUninstallCommand = $hasUninstall
			EntryState          = $state
			DuplicateKey        = ('{0}|{1}' -f $displayName.Trim().ToLowerInvariant(), [string]$displayVersion).ToLowerInvariant()
		}
	}
}

if ($IncludeWmi) {
	try {
		$wmiItems = Get-CimInstance -ClassName Win32_Product -ErrorAction Stop
		foreach ($item in $wmiItems) {
			$records += [PSCustomObject]@{
				Id                  = [string]$item.IdentifyingNumber
				Name                = [string]$item.Name
				Version             = [string]$item.Version
				Publisher           = [string]$item.Vendor
				Scope               = 'Machine'
				InstallLocation     = ''
				UninstallString     = ''
				RegistryPath        = ''
				Source              = 'Win32_Product'
				HasInstallPath      = $false
				HasUninstallCommand = $false
				EntryState          = 'WmiRecord'
				DuplicateKey        = ('{0}|{1}' -f $item.Name.Trim().ToLowerInvariant(), [string]$item.Version).ToLowerInvariant()
			}
		}
	}
	catch {
		Write-Warning "Failed to collect Win32_Product data: $($_.Exception.Message)"
	}
}

$duplicateCounts = @{}
foreach ($r in $records) {
	if (-not $duplicateCounts.ContainsKey($r.DuplicateKey)) { $duplicateCounts[$r.DuplicateKey] = 0 }
	$duplicateCounts[$r.DuplicateKey]++
}

$findings = $records | ForEach-Object {
	[PSCustomObject]@{
		Id                  = $_.Id
		Name                = $_.Name
		Version             = $_.Version
		Publisher           = $_.Publisher
		Scope               = $_.Scope
		InstallLocation     = $_.InstallLocation
		UninstallString     = $_.UninstallString
		RegistryPath        = $_.RegistryPath
		Source              = $_.Source
		HasInstallPath      = $_.HasInstallPath
		HasUninstallCommand = $_.HasUninstallCommand
		EntryState          = $_.EntryState
		DuplicateCount      = [int]$duplicateCounts[$_.DuplicateKey]
		SuggestedAction     = if ($_.EntryState -eq 'PotentiallyOrphaned') { 'ReviewForRegistryCleanup' } elseif ([int]$duplicateCounts[$_.DuplicateKey] -gt 1) { 'ReviewDuplicateEntry' } else { 'Keep' }
	}
}

$summary = [PSCustomObject]@{
	TotalEntries        = @($findings).Count
	PotentiallyOrphaned = @($findings | Where-Object EntryState -EQ 'PotentiallyOrphaned').Count
	MissingUninstall    = @($findings | Where-Object EntryState -EQ 'MissingUninstallCommand').Count
	MissingInstallPath  = @($findings | Where-Object EntryState -EQ 'MissingInstallPath').Count
	DuplicateRecords    = @($findings | Where-Object DuplicateCount -GT 1).Count
}

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'invest-installed-programs'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Summary       = $summary
	Findings      = $findings
}

$result | ConvertTo-Json -Depth 6 | Set-Content -Path $OutputJson -Encoding UTF8
$findings | Export-Csv -Path $OutputCsv -NoTypeInformation

Write-Host "Program inventory exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$findings |
	Sort-Object EntryState, Name |
	Select-Object Name, Version, EntryState, DuplicateCount, SuggestedAction |
	Format-Table -AutoSize
