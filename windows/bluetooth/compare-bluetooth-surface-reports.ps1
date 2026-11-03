<#
.SYNOPSIS
    Compare two Bluetooth surface reports for drift.
.DESCRIPTION
    Compares baseline and current map-bluetooth-surface JSON reports to identify
    added nodes, removed nodes, and node state drift.
.PARAMETER BaselineJson
    Path to the baseline Bluetooth surface report.
.PARAMETER CurrentJson
    Path to the current Bluetooth surface report.
.PARAMETER OutputJson
    Path to export drift findings JSON.
.PARAMETER OutputCsv
    Path to export drift findings CSV.
.EXAMPLE
    pwsh ./windows/bluetooth/compare-bluetooth-surface-reports.ps1 -BaselineJson .\old.json -CurrentJson .\new.json
#>
[CmdletBinding()]
param(
	[Parameter(Mandatory)]
	[string]$BaselineJson,
	[Parameter(Mandatory)]
	[string]$CurrentJson,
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'compare-bluetooth-surface-reports/windows-bluetooth-surface-drift.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'compare-bluetooth-surface-reports/windows-bluetooth-surface-drift.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

if (-not (Test-Path -LiteralPath $BaselineJson)) {
	throw "Baseline report not found: $BaselineJson"
}
if (-not (Test-Path -LiteralPath $CurrentJson)) {
	throw "Current report not found: $CurrentJson"
}

$baseline = Get-Content -LiteralPath $BaselineJson -Raw | ConvertFrom-Json
$current = Get-Content -LiteralPath $CurrentJson -Raw | ConvertFrom-Json

$baselineNodes = @($baseline.Nodes)
$currentNodes = @($current.Nodes)
$baselineById = @{}
foreach ($node in $baselineNodes) {
	$baselineById[[string]$node.Id] = $node
}
$currentById = @{}
foreach ($node in $currentNodes) {
	$currentById[[string]$node.Id] = $node
}

$allNodeIds = @($baselineById.Keys + $currentById.Keys | Sort-Object -Unique)
$findings = foreach ($nodeId in $allNodeIds) {
	$oldNode = $baselineById[$nodeId]
	$newNode = $currentById[$nodeId]

	if ($null -eq $oldNode) {
		[PSCustomObject]@{
			NodeId         = $nodeId
			DriftType      = 'Added'
			Name           = [string]$newNode.Name
			Kind           = [string]$newNode.Kind
			BaselineStatus = $null
			CurrentStatus  = [string]$newNode.Status
			Details        = 'Node appears only in current report.'
		}
		continue
	}
	if ($null -eq $newNode) {
		[PSCustomObject]@{
			NodeId         = $nodeId
			DriftType      = 'Removed'
			Name           = [string]$oldNode.Name
			Kind           = [string]$oldNode.Kind
			BaselineStatus = [string]$oldNode.Status
			CurrentStatus  = $null
			Details        = 'Node appears only in baseline report.'
		}
		continue
	}

	if ([string]$oldNode.Status -ne [string]$newNode.Status) {
		[PSCustomObject]@{
			NodeId         = $nodeId
			DriftType      = 'StatusChanged'
			Name           = [string]$newNode.Name
			Kind           = [string]$newNode.Kind
			BaselineStatus = [string]$oldNode.Status
			CurrentStatus  = [string]$newNode.Status
			Details        = 'Node status changed between reports.'
		}
	}
}

$result = [PSCustomObject]@{
	SchemaVersion  = '1.0'
	Tool           = 'compare-bluetooth-surface-reports'
	GeneratedAt    = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName   = $env:COMPUTERNAME
	BaselineReport = (Resolve-Path -LiteralPath $BaselineJson).Path
	CurrentReport  = (Resolve-Path -LiteralPath $CurrentJson).Path
	Summary        = [PSCustomObject]@{
		BaselineNodes = $baselineNodes.Count
		CurrentNodes  = $currentNodes.Count
		DriftEvents   = @($findings).Count
		Added         = @($findings | Where-Object DriftType -EQ 'Added').Count
		Removed       = @($findings | Where-Object DriftType -EQ 'Removed').Count
		StatusChanged = @($findings | Where-Object DriftType -EQ 'StatusChanged').Count
	}
	Findings       = @($findings)
}

$result | ConvertTo-Json -Depth 8 | Set-Content -Path $OutputJson -Encoding UTF8
@($findings) | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

Write-Host "Bluetooth surface drift comparison exported to $OutputJson and $OutputCsv" -ForegroundColor Green
@($findings) | Sort-Object DriftType, Name | Format-Table -AutoSize DriftType, Name, Kind, BaselineStatus, CurrentStatus
