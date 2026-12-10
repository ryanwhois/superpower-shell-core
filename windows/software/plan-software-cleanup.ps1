<#
.SYNOPSIS
    Build a remediation plan for stale program entries and package upgrades.
.DESCRIPTION
    Consumes outputs from invest-installed-programs and audit-package-upgrades,
    then generates a plan with risk levels and command previews.
.PARAMETER ProgramInventoryJson
    JSON produced by invest-installed-programs.ps1.
.PARAMETER PackageAuditJson
    JSON produced by audit-package-upgrades.ps1.
.PARAMETER OutputPlanJson
    Path for plan JSON output.
.PARAMETER OutputPlanCsv
    Path for plan CSV output.
.EXAMPLE
    .\windows\software\plan-software-cleanup.ps1 -ProgramInventoryJson windows-program-inventory.json -PackageAuditJson windows-package-upgrades.json
#>
param(
	[string]$ProgramInventoryJson = $null,
	[string]$PackageAuditJson = $null,
	[string]$OutputPlanJson = $null,
	[string]$OutputPlanCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('ProgramInventoryJson')) { $ProgramInventoryJson = Resolve-SpsToolOutputPath -RelativePath 'invest-installed-programs/windows-program-inventory.json' }
if (-not $PSBoundParameters.ContainsKey('PackageAuditJson')) { $PackageAuditJson = Resolve-SpsToolOutputPath -RelativePath 'audit-package-upgrades/windows-package-upgrades.json' }
if (-not $PSBoundParameters.ContainsKey('OutputPlanJson')) { $OutputPlanJson = Resolve-SpsToolOutputPath -RelativePath 'plan-software-cleanup/windows-software-cleanup-plan.json' }
if (-not $PSBoundParameters.ContainsKey('OutputPlanCsv')) { $OutputPlanCsv = Resolve-SpsToolOutputPath -RelativePath 'plan-software-cleanup/windows-software-cleanup-plan.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputPlanCsv, $OutputPlanJson)

$programData = Get-Content -LiteralPath $ProgramInventoryJson -Raw | ConvertFrom-Json
$packageData = Get-Content -LiteralPath $PackageAuditJson -Raw | ConvertFrom-Json
if ($programData.Findings -isnot [array] -or $packageData.Findings -isnot [array]) { throw 'Expected saved inventory and package audit findings arrays.' }
$programFindings = @($programData.Findings)
$packageFindings = @($packageData.Findings)

$actions = @()
$index = 1

foreach ($entry in $programFindings) {
	# Skip malformed rows so planning can still run when a source tool returns partial data.
	if ($null -eq $entry -or $null -eq $entry.PSObject.Properties['EntryState']) {
		continue
	}

	if ($entry.EntryState -eq 'PotentiallyOrphaned' -and -not [string]::IsNullOrWhiteSpace($entry.RegistryPath)) {
		$actions += [PSCustomObject]@{
			ActionId       = "WIN-ACT-$index"
			Domain         = 'Registry'
			Name           = $entry.Name
			CurrentVersion = $entry.Version
			TargetVersion  = ''
			Risk           = 'High'
			Reason         = 'Stale Add/Remove Programs entry with missing uninstall and install path'
			ActionType     = 'RemoveRegistryEntry'
			RegistryPath   = [string]$entry.RegistryPath
			CommandPreview = "Remove uninstall key '$($entry.RegistryPath)'"
			RequiresReview = $true
		}
		$index++
	}

	if ($null -ne $entry.PSObject.Properties['DuplicateCount'] -and [int]$entry.DuplicateCount -gt 1) {
		$actions += [PSCustomObject]@{
			ActionId       = "WIN-ACT-$index"
			Domain         = 'Program'
			Name           = $entry.Name
			CurrentVersion = $entry.Version
			TargetVersion  = ''
			Risk           = 'Medium'
			Reason         = 'Duplicate records detected across uninstall registry hives'
			ActionType     = 'ReviewDuplicates'
			CommandPreview = 'Manual verification required before deleting duplicate records'
			RequiresReview = $true
		}
		$index++
	}
}

foreach ($pkg in $packageFindings) {
	$risk = [string]$pkg.BreakingRisk
	if ([string]::IsNullOrWhiteSpace($risk)) { $risk = 'Low' }

	$actions += [PSCustomObject]@{
		ActionId       = "WIN-ACT-$index"
		Domain         = 'Package'
		Name           = $pkg.Name
		CurrentVersion = $pkg.InstalledVersion
		TargetVersion  = $pkg.AvailableVersion
		Risk           = if ($risk -eq 'Medium') { 'Medium' } else { 'Low' }
		Reason         = if ($risk -eq 'Medium') { 'Major version increase; validate for breaking changes' } else { 'Routine upgrade candidate' }
		ActionType     = 'WingetUpgrade'
		PackageId      = [string]$pkg.Id
		CommandPreview = "winget upgrade --id '$($pkg.Id)' --exact --version '$($pkg.AvailableVersion)'"
		RequiresReview = ($risk -eq 'Medium')
	}
	$index++
}

$plan = [PSCustomObject]@{
	SchemaVersion = '2.0'
	Platform      = 'Windows'
	Tool          = 'plan-software-cleanup'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Summary       = [PSCustomObject]@{
		TotalActions      = @($actions).Count
		HighRiskActions   = @($actions | Where-Object Risk -EQ 'High').Count
		MediumRiskActions = @($actions | Where-Object Risk -EQ 'Medium').Count
		LowRiskActions    = @($actions | Where-Object Risk -EQ 'Low').Count
	}
	Actions       = $actions
}

$plan | ConvertTo-Json -Depth 6 | Set-Content -Path $OutputPlanJson -Encoding UTF8
$actions | Export-Csv -Path $OutputPlanCsv -NoTypeInformation

Write-Host "Cleanup plan exported to $OutputPlanJson and $OutputPlanCsv" -ForegroundColor Green
$actions |
	Sort-Object Risk, Domain, Name |
	Select-Object ActionId, Domain, Name, Risk, ActionType, RequiresReview |
	Format-Table -AutoSize
