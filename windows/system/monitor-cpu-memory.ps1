<#
.SYNOPSIS
    Monitor CPU and memory usage over time.
.DESCRIPTION
    Samples CPU and memory usage at intervals, logs to console and CSV, and alerts if thresholds are exceeded.
.PARAMETER IntervalSeconds
    Sampling interval in seconds.
.PARAMETER DurationSeconds
    Total monitoring duration in seconds.
.PARAMETER CpuThreshold
    CPU usage alert threshold (percent).
.PARAMETER MemoryThreshold
    Memory usage alert threshold (percent).
.PARAMETER OutputCsv
    Path to export monitoring data.
#>
param(
	[int]$IntervalSeconds = 5,
	[int]$DurationSeconds = 60,
	[int]$CpuThreshold = 80,
	[int]$MemoryThreshold = 80,
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'monitor-cpu-memory/cpu-mem-monitor.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

# Calculate Monitoring End Time
$end = (Get-Date).AddSeconds($DurationSeconds)
$results = @()

# Continuous Monitoring Loop Until Duration Expires
while ((Get-Date) -lt $end) {
	# Query Windows Performance Counters for CPU usage (all cores combined)
	$cpu = (Get-Counter '\Processor(_Total)\% Processor Time').CounterSamples[0].CookedValue
	# Query Memory Usage as Percentage of Committed Bytes
	$mem = (Get-Counter '\Memory\% Committed Bytes In Use').CounterSamples[0].CookedValue
	$now = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'

	# Alert When Thresholds Are Exceeded
	if ($cpu -ge $CpuThreshold) { Write-Host "[ALERT] CPU usage high: $([math]::Round($cpu,2))% at $now" -ForegroundColor Red }
	if ($mem -ge $MemoryThreshold) { Write-Host "[ALERT] Memory usage high: $([math]::Round($mem,2))% at $now" -ForegroundColor Red }

	# Store Sample Data for Export
	$results += [PSCustomObject]@{ Timestamp = $now; CpuPercent = [math]::Round($cpu, 2); MemoryPercent = [math]::Round($mem, 2) }

	# Wait for Next Sampling Interval
	Start-Sleep -Seconds $IntervalSeconds
}
$results | Format-Table -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
