<#
.SYNOPSIS
    Audit available package upgrades using Winget.
.DESCRIPTION
    Collects upgrade candidates and highlights potential major-version jumps
    that may introduce breaking changes.
.PARAMETER OutputJson
    Path for JSON findings output.
.PARAMETER OutputCsv
    Path for CSV findings output.
.EXAMPLE
    .\windows\software\audit-package-upgrades.ps1 -OutputJson windows-package-upgrades.json
#>
param(
	[string]$OutputJson = $null,
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'audit-package-upgrades/windows-package-upgrades.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'audit-package-upgrades/windows-package-upgrades.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

function Get-MajorVersion {
	param([string]$Version)
	if ([string]::IsNullOrWhiteSpace($Version)) { return -1 }
	$match = [regex]::Match($Version, '^\D*(\d+)')
	if ($match.Success) { return [int]$match.Groups[1].Value }
	return -1
}

function Get-WingetUpgradePackagesFromJson {
	param([string]$RawJson)
	try {
		$parsed = $RawJson | ConvertFrom-Json -ErrorAction Stop
		if ($parsed.Sources -and $parsed.Sources[0].Packages) {
			return $parsed.Sources[0].Packages
		}
		if ($parsed.Packages) { return $parsed.Packages }
	}
	catch {
		return @()
	}
	return @()
}

if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
	Write-Warning 'winget is not available on this system. Producing empty result set.'
	$empty = [PSCustomObject]@{
		SchemaVersion = '1.0'
		Tool          = 'audit-package-upgrades'
		GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
		ComputerName  = $env:COMPUTERNAME
		Summary       = [PSCustomObject]@{ TotalUpgrades = 0; MajorVersionRisks = 0; WingetAvailable = $false }
		Findings      = @()
	}
	$empty | ConvertTo-Json -Depth 6 | Set-Content -Path $OutputJson -Encoding UTF8
	@() | Export-Csv -Path $OutputCsv -NoTypeInformation
	return
}

$raw = & winget upgrade --include-unknown --accept-source-agreements --disable-interactivity --output json 2>$null | Out-String
$packages = Get-WingetUpgradePackagesFromJson -RawJson $raw

$findings = @()
foreach ($pkg in $packages) {
	$name = [string]$pkg.PackageName
	if ([string]::IsNullOrWhiteSpace($name)) { $name = [string]$pkg.Name }

	$id = [string]$pkg.PackageIdentifier
	if ([string]::IsNullOrWhiteSpace($id)) { $id = [string]$pkg.Id }

	$installed = [string]$pkg.InstalledVersion
	if ([string]::IsNullOrWhiteSpace($installed)) { $installed = [string]$pkg.Version }

	$available = [string]$pkg.AvailableVersion
	if ([string]::IsNullOrWhiteSpace($available)) { $available = [string]$pkg.Available }

	$majorCurrent = Get-MajorVersion -Version $installed
	$majorNext = Get-MajorVersion -Version $available

	$risk = 'Low'
	$reason = 'PatchOrMinorUpgrade'
	if ($majorCurrent -ge 0 -and $majorNext -ge 0 -and $majorNext -gt $majorCurrent) {
		$risk = 'Medium'
		$reason = 'MajorVersionIncrease'
	}

	$findings += [PSCustomObject]@{
		Name             = $name
		Id               = $id
		InstalledVersion = $installed
		AvailableVersion = $available
		Source           = [string]$pkg.Source
		MajorCurrent     = $majorCurrent
		MajorAvailable   = $majorNext
		BreakingRisk     = $risk
		RiskReason       = $reason
		SuggestedAction  = if ($risk -eq 'Medium') { 'StageAndValidateBeforeProd' } else { 'SafeToSchedule' }
	}
}

$summary = [PSCustomObject]@{
	TotalUpgrades     = @($findings).Count
	MajorVersionRisks = @($findings | Where-Object BreakingRisk -EQ 'Medium').Count
	WingetAvailable   = $true
}

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'audit-package-upgrades'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Summary       = $summary
	Findings      = $findings
}

$result | ConvertTo-Json -Depth 6 | Set-Content -Path $OutputJson -Encoding UTF8
$findings | Export-Csv -Path $OutputCsv -NoTypeInformation

Write-Host "Winget upgrade audit exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$findings |
	Sort-Object BreakingRisk, Name |
	Select-Object Name, InstalledVersion, AvailableVersion, BreakingRisk, SuggestedAction |
	Format-Table -AutoSize
