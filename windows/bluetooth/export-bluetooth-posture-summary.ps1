<#
.SYNOPSIS
    Export a posture summary from a Bluetooth surface report.
.DESCRIPTION
    Reads the JSON output from map-bluetooth-surface.ps1 and produces compact
    JSON/CSV summary artifacts for fast reporting and trend tracking.
.PARAMETER ReportJson
    Path to a map-bluetooth-surface JSON report.
.PARAMETER OutputJson
    Path to export the summary JSON.
.PARAMETER OutputCsv
    Path to export flattened summary rows as CSV.
.EXAMPLE
    pwsh ./windows/bluetooth/export-bluetooth-posture-summary.ps1
#>
[CmdletBinding()]
param(
	[string]$ReportJson = $null,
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
if (-not $PSBoundParameters.ContainsKey('ReportJson')) { $ReportJson = Resolve-SpsToolOutputPath -RelativePath 'map-bluetooth-surface/windows-bluetooth-surface.json' }
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'export-bluetooth-posture-summary/windows-bluetooth-posture-summary.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'export-bluetooth-posture-summary/windows-bluetooth-posture-summary.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

if (-not (Test-Path -LiteralPath $ReportJson)) {
	throw "Bluetooth report not found: $ReportJson"
}

$report = Get-Content -LiteralPath $ReportJson -Raw | ConvertFrom-Json
$nodes = @($report.Nodes)
$findings = @($report.Findings)

$statusCounts = @($nodes | Group-Object Status | Sort-Object Name | ForEach-Object {
		[PSCustomObject]@{
			Group = 'Status'
			Name  = $_.Name
			Count = $_.Count
		}
	})
$kindCounts = @($nodes | Group-Object Kind | Sort-Object Name | ForEach-Object {
		[PSCustomObject]@{
			Group = 'Kind'
			Name  = $_.Name
			Count = $_.Count
		}
	})
$transportCounts = @($nodes | Group-Object Transport | Sort-Object Name | ForEach-Object {
		[PSCustomObject]@{
			Group = 'Transport'
			Name  = $_.Name
			Count = $_.Count
		}
	})
$severityCounts = @($findings | Group-Object Severity | Sort-Object Name | ForEach-Object {
		[PSCustomObject]@{
			Group = 'FindingSeverity'
			Name  = $_.Name
			Count = $_.Count
		}
	})

$riskLevel = if (@($findings | Where-Object Severity -EQ 'ERROR').Count -gt 0) {
	'High'
}
elseif (@($findings | Where-Object Severity -EQ 'WARNING').Count -gt 0) {
	'Medium'
}
else {
	'Low'
}

$summary = [PSCustomObject]@{
	TotalNodes    = $nodes.Count
	TotalEdges    = @($report.Edges).Count
	TotalFindings = $findings.Count
	RiskLevel     = $riskLevel
}

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'export-bluetooth-posture-summary'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	SourceReport  = (Resolve-Path -LiteralPath $ReportJson).Path
	Summary       = $summary
	Breakdown     = @($statusCounts + $kindCounts + $transportCounts + $severityCounts)
}

$result | ConvertTo-Json -Depth 8 | Set-Content -Path $OutputJson -Encoding UTF8
$result.Breakdown | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

Write-Host "Bluetooth posture summary exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$result.Breakdown | Sort-Object Group, Name | Format-Table -AutoSize Group, Name, Count
