<#
.SYNOPSIS
    Real-time Windows Performance Monitoring Dashboard with multi-metric tracking and alerts.
.DESCRIPTION
    Comprehensive performance monitoring solution that tracks CPU, memory, disk I/O, network,
    and process metrics in real-time. Provides configurable thresholds with alerting capabilities
    and exports trending data for analysis.
.PARAMETER IntervalSeconds
    Sampling interval in seconds (default: 5)
.PARAMETER DurationSeconds
    Total monitoring duration in seconds (default: 300)
.PARAMETER CpuThreshold
    CPU usage alert threshold percentage (default: 80)
.PARAMETER MemoryThreshold
    Memory usage alert threshold percentage (default: 85)
.PARAMETER DiskQueueThreshold
    Disk queue length alert threshold (default: 5)
.PARAMETER NetworkMbpsThreshold
    Network throughput alert threshold in Mbps (default: 100)
.PARAMETER OutputCsv
    Path to export performance metrics (default: performance-dashboard.csv)
.PARAMETER EnableWebhook
    Enable webhook notifications for alerts
.PARAMETER WebhookUrl
    Webhook URL for alert notifications (Teams, Slack, etc.)
.EXAMPLE
    .\monitor-performance-dashboard.ps1 -DurationSeconds 600 -IntervalSeconds 10
    Monitors performance for 10 minutes with 10-second intervals
.EXAMPLE
    .\monitor-performance-dashboard.ps1 -EnableWebhook -WebhookUrl "https://hooks.slack.com/..." -CpuThreshold 70
    Monitors with Slack webhook alerts when CPU exceeds 70%
#>
param(
	[int]$IntervalSeconds = 5,
	[int]$DurationSeconds = 300,
	[int]$CpuThreshold = 80,
	[int]$MemoryThreshold = 85,
	[int]$DiskQueueThreshold = 5,
	[int]$NetworkMbpsThreshold = 100,
	[string]$OutputCsv = $null,
	[switch]$EnableWebhook,
	[string]$WebhookUrl = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'monitor-performance-dashboard/performance-dashboard.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

# Validate PowerShell Version
if ($PSVersionTable.PSVersion.Major -lt 7) {
	Write-Warning 'This script is optimized for PowerShell 7+. Some features may not work on earlier versions.'
}

#region Helper Functions

<#
.SYNOPSIS
    Sends alert notification via webhook
#>
function Send-AlertNotification {
	param(
		[string]$Message,
		[string]$Severity = 'Warning'
	)

	if (-not $EnableWebhook -or [string]::IsNullOrEmpty($WebhookUrl)) {
		return
	}

	try {
		$payload = @{
			text        = "[$Severity] Performance Alert"
			attachments = @(@{
					color  = if ($Severity -eq 'Critical') { 'danger' } else { 'warning' }
					text   = $Message
					footer = 'Sps Performance Monitor'
					ts     = [int][double]::Parse((Get-Date -UFormat %s))
				})
		} | ConvertTo-Json -Depth 3

		Invoke-RestMethod -Uri $WebhookUrl -Method Post -Body $payload -ContentType 'application/json' -ErrorAction SilentlyContinue
	}
	catch {
		Write-Warning "Failed to send webhook notification: $_"
	}
}

<#
.SYNOPSIS
    Collects comprehensive performance metrics
#>
function Get-DashboardCounter([string]$Path, [double]$Scale = 1) {
	try {
		$counter = (Get-Counter $Path -ErrorAction Stop).CounterSamples[0]
		if ($counter.Status -in 0,1 -and $null -ne $counter.CookedValue) { return [math]::Round($counter.CookedValue * $Scale, 2) }
	} catch { return $null }
}

function Get-DashboardStatistic([array]$Values, [string]$Statistic) {
	if (-not $Values.Count) { return 'Unavailable' }
	$options = @{}; $options[$Statistic] = $true
	return [math]::Round(($Values | Measure-Object @options).$Statistic, 2)
}

function Get-PerformanceSnapshot {
	$networkMbps = $null
	try {
		$adapters = @(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object Status -eq 'Up')
		if ($adapters.Count) {
			$counters = (Get-Counter '\Network Interface(*)\Bytes Total/sec' -ErrorAction Stop).CounterSamples
			$rates = foreach ($adapter in $adapters) {
				$matching = @($counters | Where-Object {
					($_.InstanceName -eq $adapter.InterfaceDescription -or $_.InstanceName -eq $adapter.Name) -and $_.Status -in 0,1 -and $null -ne $_.CookedValue
				})
				if ($matching.Count -eq 1) { $matching[0].CookedValue }
			}
			if (@($rates | Where-Object { $null -ne $_ }).Count -eq $adapters.Count) {
				$networkMbps = [math]::Round((($rates | Measure-Object -Sum).Sum * 8 / 1MB), 2)
			}
		}
	} catch { $networkMbps = $null }
	$processes = @(Get-Process -ErrorAction SilentlyContinue)
	$topCpu = $processes | Where-Object { $null -ne $_.CPU } | Sort-Object CPU -Descending | Select-Object -First 1
	$topMemory = $processes | Sort-Object WorkingSet64 -Descending | Select-Object -First 1
	return [pscustomobject]@{
		Timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
		CpuPercent = Get-DashboardCounter '\Processor(_Total)\% Processor Time'
		MemoryPercent = Get-DashboardCounter '\Memory\% Committed Bytes In Use'
		MemoryAvailableMB = Get-DashboardCounter '\Memory\Available MBytes'
		DiskQueueLength = Get-DashboardCounter '\PhysicalDisk(_Total)\Current Disk Queue Length'
		DiskReadMBps = Get-DashboardCounter '\PhysicalDisk(_Total)\Disk Read Bytes/sec' (1 / 1MB)
		DiskWriteMBps = Get-DashboardCounter '\PhysicalDisk(_Total)\Disk Write Bytes/sec' (1 / 1MB)
		NetworkMbps = $networkMbps
		ProcessCount = if ($processes.Count) { $processes.Count }
		TopCpuProcess = if ($topCpu) { $topCpu.ProcessName }
		TopCpuProcessCPU = if ($topCpu) { [math]::Round($topCpu.CPU,2) }
		TopMemProcess = if ($topMemory) { $topMemory.ProcessName }
		TopMemProcessMB = if ($topMemory -and $null -ne $topMemory.WorkingSet64) { [math]::Round($topMemory.WorkingSet64 / 1MB,2) }
	}
}

<#
.SYNOPSIS
    Checks metrics against thresholds and generates alerts
#>
function Test-PerformanceThresholds {
	param($Snapshot)

	$alerts = @()

	if ($Snapshot.CpuPercent -ge $CpuThreshold) {
		$alert = "CPU usage at $($Snapshot.CpuPercent)% (threshold: $CpuThreshold%) - Top process: $($Snapshot.TopCpuProcess)"
		$alerts += $alert
		Write-Host "[ALERT] $alert" -ForegroundColor Red
		Send-AlertNotification -Message $alert -Severity 'Warning'
	}

	if ($Snapshot.MemoryPercent -ge $MemoryThreshold) {
		$alert = "Memory usage at $($Snapshot.MemoryPercent)% (threshold: $MemoryThreshold%) - Available: $($Snapshot.MemoryAvailableMB) MB"
		$alerts += $alert
		Write-Host "[ALERT] $alert" -ForegroundColor Red
		Send-AlertNotification -Message $alert -Severity 'Warning'
	}

	if ($Snapshot.DiskQueueLength -ge $DiskQueueThreshold) {
		$alert = "Disk queue length at $($Snapshot.DiskQueueLength) (threshold: $DiskQueueThreshold)"
		$alerts += $alert
		Write-Host "[ALERT] $alert" -ForegroundColor Yellow
		Send-AlertNotification -Message $alert -Severity 'Warning'
	}

	if ($Snapshot.NetworkMbps -ge $NetworkMbpsThreshold) {
		$alert = "Network throughput at $($Snapshot.NetworkMbps) Mbps (threshold: $NetworkMbpsThreshold Mbps)"
		$alerts += $alert
		Write-Host "[ALERT] $alert" -ForegroundColor Yellow
		Send-AlertNotification -Message $alert -Severity 'Warning'
	}

	return $alerts
}

<#
.SYNOPSIS
    Displays performance dashboard in console
#>
function Show-performance-dashboard {
	param($Snapshot, $Stats)

	Clear-Host
	Write-Host '═══════════════════════════════════════════════════════════════════════════════' -ForegroundColor Cyan
	Write-Host '                 Superpower Shell - Performance Dashboard                    ' -ForegroundColor Cyan
	Write-Host '═══════════════════════════════════════════════════════════════════════════════' -ForegroundColor Cyan
	Write-Host "Timestamp: $($Snapshot.Timestamp)                     Monitoring: $($Stats.SamplesCollected)/$($Stats.TotalSamples) samples" -ForegroundColor Gray
	Write-Host ''

	# CPU Section
	$cpuColor = if ($null -eq $Snapshot.CpuPercent) { 'Gray' } elseif ($Snapshot.CpuPercent -ge $CpuThreshold) { 'Red' } elseif ($Snapshot.CpuPercent -ge ($CpuThreshold * 0.8)) { 'Yellow' } else { 'Green' }
	Write-Host '┌─ CPU Usage ────────────────────────────────────────────────────────────────┐' -ForegroundColor White
	Write-Host '│ Current: ' -NoNewline -ForegroundColor White
	Write-Host "$($Snapshot.CpuPercent ?? 'Unavailable')%" -NoNewline -ForegroundColor $cpuColor
	Write-Host " │ Avg: $($Stats.AvgCpu)% │ Max: $($Stats.MaxCpu)% │ Min: $($Stats.MinCpu)%         " -ForegroundColor White
	Write-Host "│ Top Process: $($Snapshot.TopCpuProcess) (Cumulative CPU Time: $($Snapshot.TopCpuProcessCPU)s)                              " -ForegroundColor Gray
	Write-Host '└────────────────────────────────────────────────────────────────────────────┘' -ForegroundColor White
	Write-Host ''

	# Memory Section
	$memColor = if ($null -eq $Snapshot.MemoryPercent) { 'Gray' } elseif ($Snapshot.MemoryPercent -ge $MemoryThreshold) { 'Red' } elseif ($Snapshot.MemoryPercent -ge ($MemoryThreshold * 0.8)) { 'Yellow' } else { 'Green' }
	Write-Host '┌─ Memory Usage ─────────────────────────────────────────────────────────────┐' -ForegroundColor White
	Write-Host '│ Current: ' -NoNewline -ForegroundColor White
	Write-Host "$($Snapshot.MemoryPercent ?? 'Unavailable')%" -NoNewline -ForegroundColor $memColor
	Write-Host " │ Available: $($Snapshot.MemoryAvailableMB) MB                                     " -ForegroundColor White
	Write-Host "│ Top Process: $($Snapshot.TopMemProcess) ($($Snapshot.TopMemProcessMB) MB)                              " -ForegroundColor Gray
	Write-Host '└────────────────────────────────────────────────────────────────────────────┘' -ForegroundColor White
	Write-Host ''

	# Disk Section
	$diskColor = if ($null -eq $Snapshot.DiskQueueLength) { 'Gray' } elseif ($Snapshot.DiskQueueLength -ge $DiskQueueThreshold) { 'Red' } else { 'Green' }
	Write-Host '┌─ Disk I/O ─────────────────────────────────────────────────────────────────┐' -ForegroundColor White
	Write-Host '│ Queue Length: ' -NoNewline -ForegroundColor White
	Write-Host "$($Snapshot.DiskQueueLength ?? 'Unavailable')" -NoNewline -ForegroundColor $diskColor
	Write-Host '                                                               ' -ForegroundColor White
	Write-Host "│ Read: $($Snapshot.DiskReadMBps ?? 'Unavailable') MB/s │ Write: $($Snapshot.DiskWriteMBps ?? 'Unavailable') MB/s                              " -ForegroundColor Gray
	Write-Host '└────────────────────────────────────────────────────────────────────────────┘' -ForegroundColor White
	Write-Host ''

	# Network Section
	$netColor = if ($null -eq $Snapshot.NetworkMbps) { 'Gray' } elseif ($Snapshot.NetworkMbps -ge $NetworkMbpsThreshold) { 'Red' } elseif ($Snapshot.NetworkMbps -ge ($NetworkMbpsThreshold * 0.8)) { 'Yellow' } else { 'Green' }
	Write-Host '┌─ Network ──────────────────────────────────────────────────────────────────┐' -ForegroundColor White
	Write-Host '│ Throughput: ' -NoNewline -ForegroundColor White
	Write-Host "$($Snapshot.NetworkMbps ?? 'Unavailable') Mbps" -NoNewline -ForegroundColor $netColor
	Write-Host '                                                         ' -ForegroundColor White
	Write-Host '└────────────────────────────────────────────────────────────────────────────┘' -ForegroundColor White
	Write-Host ''

	# Process Count
	Write-Host '┌─ System ───────────────────────────────────────────────────────────────────┐' -ForegroundColor White
	Write-Host "│ Running Processes: $($Snapshot.ProcessCount)                                                     " -ForegroundColor Gray
	Write-Host '└────────────────────────────────────────────────────────────────────────────┘' -ForegroundColor White
	Write-Host ''

	if ($Stats.TotalAlerts -gt 0) {
		Write-Host "⚠ Total Alerts: $($Stats.TotalAlerts)" -ForegroundColor Red
	}

	Write-Host 'Press Ctrl+C to stop monitoring...' -ForegroundColor DarkGray
}

#endregion

# Main Execution
Write-Host '═══════════════════════════════════════════════════════════════════════════════' -ForegroundColor Cyan
Write-Host '         Superpower Shell - Windows Performance Monitoring Dashboard          ' -ForegroundColor Cyan
Write-Host '═══════════════════════════════════════════════════════════════════════════════' -ForegroundColor Cyan
Write-Host ''
Write-Host 'Configuration:' -ForegroundColor Yellow
Write-Host "  • Duration: $DurationSeconds seconds ($($DurationSeconds/60) minutes)" -ForegroundColor Gray
Write-Host "  • Interval: $IntervalSeconds seconds" -ForegroundColor Gray
Write-Host "  • CPU Threshold: $CpuThreshold%" -ForegroundColor Gray
Write-Host "  • Memory Threshold: $MemoryThreshold%" -ForegroundColor Gray
Write-Host "  • Disk Queue Threshold: $DiskQueueThreshold" -ForegroundColor Gray
Write-Host "  • Network Threshold: $NetworkMbpsThreshold Mbps" -ForegroundColor Gray
Write-Host "  • Output CSV: $OutputCsv" -ForegroundColor Gray
if ($EnableWebhook) {
	Write-Host '  • Webhook Alerts: Enabled' -ForegroundColor Green
}
Write-Host ''
Write-Host 'Starting monitoring in 3 seconds...' -ForegroundColor Yellow
Start-Sleep -Seconds 3

$endTime = (Get-Date).AddSeconds($DurationSeconds)
$results = @()
$totalAlerts = 0
$sampleCount = 0
$totalSamples = [math]::Ceiling($DurationSeconds / $IntervalSeconds)

# Initialize Statistics
$cpuStats = @()
$memStats = @()

try {
	while ((Get-Date) -lt $endTime) {
		$snapshot = Get-PerformanceSnapshot

		if ($null -eq $snapshot) {
			Write-Warning 'Failed to collect performance snapshot. Retrying...'
			Start-Sleep -Seconds $IntervalSeconds
			continue
		}

		$sampleCount++
		$results += $snapshot
		if ($null -ne $snapshot.CpuPercent) { $cpuStats += $snapshot.CpuPercent }
		if ($null -ne $snapshot.MemoryPercent) { $memStats += $snapshot.MemoryPercent }

		# Check Thresholds and Alert
		$alerts = @(Test-PerformanceThresholds -Snapshot $snapshot)
		$totalAlerts += $alerts.Count

		# Calculate Statistics
		$stats = @{
			SamplesCollected = $sampleCount
			TotalSamples     = $totalSamples
			TotalAlerts      = $totalAlerts
			AvgCpu           = Get-DashboardStatistic $cpuStats 'Average'
			MaxCpu           = Get-DashboardStatistic $cpuStats 'Maximum'
			MinCpu           = Get-DashboardStatistic $cpuStats 'Minimum'
			AvgMem           = Get-DashboardStatistic $memStats 'Average'
		}

		# Display Dashboard
		Show-performance-dashboard -Snapshot $snapshot -Stats $stats

		Start-Sleep -Seconds $IntervalSeconds
	}
}
catch {
	Write-Host "`n`nMonitoring interrupted." -ForegroundColor Yellow
}

# Final Report
Write-Host "`n"
Write-Host '═══════════════════════════════════════════════════════════════════════════════' -ForegroundColor Cyan
Write-Host '                           Monitoring Complete                                  ' -ForegroundColor Cyan
Write-Host '═══════════════════════════════════════════════════════════════════════════════' -ForegroundColor Cyan
Write-Host ''
Write-Host 'Summary Statistics:' -ForegroundColor Yellow
Write-Host "  • Total Samples: $sampleCount" -ForegroundColor Gray
Write-Host "  • Total Alerts: $totalAlerts" -ForegroundColor Gray
Write-Host "  • Average CPU: $(Get-DashboardStatistic $cpuStats 'Average')%" -ForegroundColor Gray
Write-Host "  • Peak CPU: $(Get-DashboardStatistic $cpuStats 'Maximum')%" -ForegroundColor Gray
Write-Host "  • Average Memory: $(Get-DashboardStatistic $memStats 'Average')%" -ForegroundColor Gray
Write-Host ''

# Export to CSV
Write-Host "Exporting performance data to $OutputCsv..." -ForegroundColor Yellow
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
Write-Host "Export complete. Data saved to: $OutputCsv" -ForegroundColor Green
Write-Host ''
Write-Host 'Superpower Shell | https://about.whoisryan.chatgpt.site/' -ForegroundColor Cyan
