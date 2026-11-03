<#
.SYNOPSIS
    Compare two Windows performance evidence windows.
.DESCRIPTION
    Produces metric-level before/after deltas from comparable evidence files.
    Lower values are treated as favorable for the pressure metrics included.
.PARAMETER BaselineJson
    Earlier evidence JSON produced by collect-performance-evidence.ps1.
.PARAMETER CurrentJson
    Later evidence JSON from the same computer to compare with the baseline.
.PARAMETER OutputDirectory
    Destination for the comparison JSON and CSV artifacts.
#>
[CmdletBinding()]
param(
	[Parameter(Mandatory)][string]$BaselineJson,
	[Parameter(Mandatory)][string]$CurrentJson,
	[string]$OutputDirectory = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) { throw "Shared tool runtime not found: $toolRuntimePath" }
. (Resolve-Path -LiteralPath $toolRuntimePath)
# Resolve shared output locations after the runtime selects the repository or package root.
if (-not $PSBoundParameters.ContainsKey('OutputDirectory')) { $OutputDirectory = Resolve-SpsToolOutputPath -RelativePath 'compare-performance-evidence' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputDirectory)


function Read-Evidence {
	param([string]$Path)
	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Evidence not found: $Path" }
	$document = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
	if ([string]$document.Tool -ne 'collect-performance-evidence' -or [string]$document.SchemaVersion -ne '1.0') {
		throw "Unsupported evidence document: $Path"
	}
	return $document
}

function Get-AverageMetric {
	param([object[]]$Rows, [string]$Property)
	$value = ($Rows | Measure-Object -Property $Property -Average).Average
	if ($null -eq $value) { return 0 }
	return [math]::Round([double]$value, 2)
}

$baseline = Read-Evidence -Path $BaselineJson
$current = Read-Evidence -Path $CurrentJson
if ([string]$baseline.ComputerName -ne [string]$current.ComputerName) {
	throw 'Evidence files refer to different computers.'
}

$metrics = @(
	'CpuPercent', 'PhysicalMemoryPercent', 'CommitPercent', 'AvailableMemoryMB',
	'PagedPoolMB', 'NonPagedPoolMB', 'PageReadsPerSecond', 'PageWritesPerSecond',
	'DiskActivePercent', 'DiskQueueLength', 'NetworkMbps', 'ProcessCount',
	'ThreadCount', 'HandleCount'
)

$higherIsBetter = @('AvailableMemoryMB')
$rows = foreach ($metric in $metrics) {
	$before = Get-AverageMetric -Rows @($baseline.SystemSamples) -Property $metric
	$after = Get-AverageMetric -Rows @($current.SystemSamples) -Property $metric
	$delta = [math]::Round($after - $before, 2)
	$relativeDelta = if ([math]::Abs($before) -gt 0.001) { [math]::Round(($delta / [math]::Abs($before)) * 100, 2) } else { 0 }
	$directionalDelta = if ($higherIsBetter -contains $metric) { -$relativeDelta } else { $relativeDelta }
	$status = if ($directionalDelta -le -10) { 'Improved' } elseif ($directionalDelta -ge 10) { 'Regressed' } else { 'Stable' }

	[PSCustomObject]@{
		Metric               = $metric
		BaselineAverage      = $before
		CurrentAverage       = $after
		AbsoluteDelta        = $delta
		RelativeDeltaPercent = $relativeDelta
		Assessment           = $status
	}
}

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'compare-performance-evidence'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = [string]$baseline.ComputerName
	Comparability = [PSCustomObject]@{
		BaselineSamples  = [int]$baseline.Collection.SampleCount
		CurrentSamples   = [int]$current.Collection.SampleCount
		BaselineInterval = [int]$baseline.Collection.IntervalSeconds
		CurrentInterval  = [int]$current.Collection.IntervalSeconds
		SameInterval     = ([int]$baseline.Collection.IntervalSeconds -eq [int]$current.Collection.IntervalSeconds)
	}
	Summary       = [PSCustomObject]@{
		Improved  = @($rows | Where-Object Assessment -EQ 'Improved').Count
		Regressed = @($rows | Where-Object Assessment -EQ 'Regressed').Count
		Stable    = @($rows | Where-Object Assessment -EQ 'Stable').Count
	}
	Metrics       = @($rows)
}

$jsonPath = Join-Path $OutputDirectory 'performance-evidence-comparison.json'
$csvPath = Join-Path $OutputDirectory 'performance-evidence-comparison.csv'
$result | ConvertTo-Json -Depth 6 | Set-Content -Path $jsonPath -Encoding UTF8
$rows | Export-Csv -Path $csvPath -NoTypeInformation -Encoding UTF8

if (-not $result.Comparability.SameInterval) {
	Write-Warning 'Sampling intervals differ; interpret rate and workload comparisons cautiously.'
}
$rows | Format-Table -AutoSize
$result
