<#
.SYNOPSIS
    Validate integrity of a Bluetooth surface report artifact.
.DESCRIPTION
    Checks report schema presence, node ID uniqueness, edge endpoint validity,
    and finding severity shape for map-bluetooth-surface output.
.PARAMETER ReportJson
    Path to a map-bluetooth-surface JSON report.
.PARAMETER OutputJson
    Path to export integrity results JSON.
.PARAMETER OutputCsv
    Path to export integrity checks CSV.
.EXAMPLE
    pwsh ./windows/bluetooth/test-bluetooth-surface-report-integrity.ps1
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'test-bluetooth-surface-report-integrity/windows-bluetooth-surface-integrity.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'test-bluetooth-surface-report-integrity/windows-bluetooth-surface-integrity.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

if (-not (Test-Path -LiteralPath $ReportJson)) {
	throw "Bluetooth report not found: $ReportJson"
}

$report = Get-Content -LiteralPath $ReportJson -Raw | ConvertFrom-Json
$checks = @()

$requiredSections = @('Metadata', 'Summary', 'Nodes', 'Edges', 'Findings')
foreach ($section in $requiredSections) {
	$exists = $report.PSObject.Properties.Name -contains $section
	$checks += [PSCustomObject]@{
		Check   = "Section:$section"
		Passed  = [bool]$exists
		Details = if ($exists) { 'Present' } else { 'Missing required section.' }
	}
}

$nodes = @($report.Nodes)
$edges = @($report.Edges)
$findings = @($report.Findings)
$nodeIds = @($nodes | ForEach-Object { [string]$_.Id } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
$duplicateNodeIds = @($nodeIds | Group-Object | Where-Object Count -GT 1)

$checks += [PSCustomObject]@{
	Check   = 'NodeIds:Unique'
	Passed  = ($duplicateNodeIds.Count -eq 0)
	Details = if ($duplicateNodeIds.Count -eq 0) { 'All node IDs are unique.' } else { "Duplicate node IDs: $($duplicateNodeIds.Count)" }
}

$nodeIdSet = @{}
foreach ($node in $nodes) {
	$nodeIdSet[[string]$node.Id] = $true
}
$invalidEdges = @($edges | Where-Object {
		-not $nodeIdSet.ContainsKey([string]$_.SourceId) -or
		-not $nodeIdSet.ContainsKey([string]$_.TargetId)
	})

$checks += [PSCustomObject]@{
	Check   = 'Edges:EndpointsExist'
	Passed  = ($invalidEdges.Count -eq 0)
	Details = if ($invalidEdges.Count -eq 0) { 'All edge endpoints exist in node set.' } else { "Edges with missing endpoints: $($invalidEdges.Count)" }
}

$allowedSeverity = @('INFO', 'WARNING', 'ERROR')
$invalidSeverity = @($findings | Where-Object { [string]$_.Severity -notin $allowedSeverity })
$checks += [PSCustomObject]@{
	Check   = 'Findings:SeverityValid'
	Passed  = ($invalidSeverity.Count -eq 0)
	Details = if ($invalidSeverity.Count -eq 0) { 'All findings use allowed severity values.' } else { "Findings with invalid severity: $($invalidSeverity.Count)" }
}

$allPassed = (@($checks | Where-Object { -not $_.Passed }).Count -eq 0)
$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'test-bluetooth-surface-report-integrity'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	SourceReport  = (Resolve-Path -LiteralPath $ReportJson).Path
	Summary       = [PSCustomObject]@{
		Passed       = $allPassed
		TotalChecks  = $checks.Count
		FailedChecks = @($checks | Where-Object { -not $_.Passed }).Count
	}
	Checks        = @($checks)
}

$result | ConvertTo-Json -Depth 8 | Set-Content -Path $OutputJson -Encoding UTF8
$checks | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

if (-not $allPassed) {
	Write-Error "Bluetooth report integrity check failed. See $OutputJson for details."
}

Write-Host "Bluetooth report integrity results exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$checks | Format-Table -AutoSize Check, Passed, Details
