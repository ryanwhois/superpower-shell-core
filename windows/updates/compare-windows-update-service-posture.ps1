<#
.SYNOPSIS
    Compare two Windows Update service-posture snapshots.
.DESCRIPTION
    Compares baseline and current CSV outputs from
    test-windows-update-service-posture.ps1 to identify service-state,
    startup-mode, or risk-level drift.
.PARAMETER BaselineCsv
    Path to the baseline service-posture CSV.
.PARAMETER CurrentCsv
    Path to the current service-posture CSV.
.PARAMETER OutputJson
    Path for JSON findings output.
.PARAMETER OutputCsv
    Path for CSV findings output.
.EXAMPLE
    pwsh ./windows/updates/compare-windows-update-service-posture.ps1 -BaselineCsv svc-day1.csv -CurrentCsv svc-day2.csv
#>
[CmdletBinding()]
param(
	[Parameter(Mandatory)]
	[string]$BaselineCsv,
	[Parameter(Mandatory)]
	[string]$CurrentCsv,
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'compare-windows-update-service-posture/windows-update-service-posture-drift.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'compare-windows-update-service-posture/windows-update-service-posture-drift.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

if (-not (Test-Path -LiteralPath $BaselineCsv)) {
	throw "Baseline CSV not found: $BaselineCsv"
}
if (-not (Test-Path -LiteralPath $CurrentCsv)) {
	throw "Current CSV not found: $CurrentCsv"
}

$baseline = @(Import-Csv -LiteralPath $BaselineCsv)
$current = @(Import-Csv -LiteralPath $CurrentCsv)

$baselineByName = @{}
foreach ($row in $baseline) {
	$baselineByName[[string]$row.Name] = $row
}
$currentByName = @{}
foreach ($row in $current) {
	$currentByName[[string]$row.Name] = $row
}

$allNames = @($baselineByName.Keys + $currentByName.Keys | Sort-Object -Unique)
$findings = foreach ($name in $allNames) {
	$oldRow = $baselineByName[$name]
	$newRow = $currentByName[$name]

	if ($null -eq $oldRow -and $null -ne $newRow) {
		[PSCustomObject]@{
			Service           = $name
			DriftType         = 'Added'
			BaselineState     = $null
			CurrentState      = [string]$newRow.State
			BaselineStartMode = $null
			CurrentStartMode  = [string]$newRow.StartMode
			BaselineRisk      = $null
			CurrentRisk       = [string]$newRow.Risk
		}
		continue
	}
	if ($null -ne $oldRow -and $null -eq $newRow) {
		[PSCustomObject]@{
			Service           = $name
			DriftType         = 'Removed'
			BaselineState     = [string]$oldRow.State
			CurrentState      = $null
			BaselineStartMode = [string]$oldRow.StartMode
			CurrentStartMode  = $null
			BaselineRisk      = [string]$oldRow.Risk
			CurrentRisk       = $null
		}
		continue
	}

	if ([string]$oldRow.State -ne [string]$newRow.State) {
		[PSCustomObject]@{
			Service           = $name
			DriftType         = 'StateChanged'
			BaselineState     = [string]$oldRow.State
			CurrentState      = [string]$newRow.State
			BaselineStartMode = [string]$oldRow.StartMode
			CurrentStartMode  = [string]$newRow.StartMode
			BaselineRisk      = [string]$oldRow.Risk
			CurrentRisk       = [string]$newRow.Risk
		}
	}

	if ([string]$oldRow.StartMode -ne [string]$newRow.StartMode) {
		[PSCustomObject]@{
			Service           = $name
			DriftType         = 'StartModeChanged'
			BaselineState     = [string]$oldRow.State
			CurrentState      = [string]$newRow.State
			BaselineStartMode = [string]$oldRow.StartMode
			CurrentStartMode  = [string]$newRow.StartMode
			BaselineRisk      = [string]$oldRow.Risk
			CurrentRisk       = [string]$newRow.Risk
		}
	}

	if ([string]$oldRow.Risk -ne [string]$newRow.Risk) {
		[PSCustomObject]@{
			Service           = $name
			DriftType         = 'RiskChanged'
			BaselineState     = [string]$oldRow.State
			CurrentState      = [string]$newRow.State
			BaselineStartMode = [string]$oldRow.StartMode
			CurrentStartMode  = [string]$newRow.StartMode
			BaselineRisk      = [string]$oldRow.Risk
			CurrentRisk       = [string]$newRow.Risk
		}
	}
}

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'compare-windows-update-service-posture'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	BaselineCsv   = (Resolve-Path -LiteralPath $BaselineCsv).Path
	CurrentCsv    = (Resolve-Path -LiteralPath $CurrentCsv).Path
	Summary       = [PSCustomObject]@{
		BaselineServices = $baseline.Count
		CurrentServices  = $current.Count
		DriftEvents      = @($findings).Count
		Added            = @($findings | Where-Object DriftType -EQ 'Added').Count
		Removed          = @($findings | Where-Object DriftType -EQ 'Removed').Count
		StateChanged     = @($findings | Where-Object DriftType -EQ 'StateChanged').Count
		StartModeChanged = @($findings | Where-Object DriftType -EQ 'StartModeChanged').Count
		RiskChanged      = @($findings | Where-Object DriftType -EQ 'RiskChanged').Count
	}
	Findings      = @($findings)
}

$result | ConvertTo-Json -Depth 8 | Set-Content -Path $OutputJson -Encoding UTF8
@($findings) | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

Write-Host "Windows Update service posture drift exported to $OutputJson and $OutputCsv" -ForegroundColor Green
@($findings) | Sort-Object DriftType, Service | Format-Table -AutoSize Service, DriftType, BaselineState, CurrentState, BaselineStartMode, CurrentStartMode, BaselineRisk, CurrentRisk
