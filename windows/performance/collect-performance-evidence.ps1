<#
.SYNOPSIS
    Collect bounded Windows system and process performance evidence.
.DESCRIPTION
    Samples system pressure and per-process resource use over time. CPU use for
    each process is calculated from deltas in cumulative processor time and is
    normalized across logical processors. The tool is read-only and produces a
    versioned JSON evidence document plus flat CSV artifacts for inspection.
.PARAMETER IntervalSeconds
    Seconds between samples.
.PARAMETER DurationSeconds
    Total collection duration. The first interval establishes CPU deltas.
.PARAMETER TopProcessCount
    Maximum number of processes retained per ranking dimension and sample.
.PARAMETER OutputDirectory
    Destination for the JSON and CSV evidence artifacts.
.EXAMPLE
    pwsh ./windows/performance/collect-performance-evidence.ps1 -DurationSeconds 180 -IntervalSeconds 3
#>
[CmdletBinding()]
param(
	[ValidateRange(1, 60)]
	[int]$IntervalSeconds = 3,

	[ValidateRange(10, 3600)]
	[int]$DurationSeconds = 120,

	[ValidateRange(5, 100)]
	[int]$TopProcessCount = 20,

	[string]$OutputDirectory = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) { throw "Shared tool runtime not found: $toolRuntimePath" }
. (Resolve-Path -LiteralPath $toolRuntimePath)
# Resolve shared output locations after the runtime selects the repository or package root.
if (-not $PSBoundParameters.ContainsKey('OutputDirectory')) { $OutputDirectory = Resolve-SpsToolOutputPath -RelativePath 'collect-performance-evidence' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputDirectory)


function Get-SafeValue {
	param(
		[Parameter(Mandatory)][scriptblock]$Expression,
		[object]$Default = $null
	)

	try { return (& $Expression) }
	catch { return $Default }
}

function Get-SystemSnapshot {
	$processor = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction Stop
	$memory = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Memory -ErrorAction Stop
	$os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
	$disk = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfDisk_PhysicalDisk -Filter "Name='_Total'" -ErrorAction SilentlyContinue
	$network = @(Get-CimInstance -ClassName Win32_PerfFormattedData_Tcpip_NetworkInterface -ErrorAction SilentlyContinue)
	$processes = @(Get-Process -ErrorAction SilentlyContinue)

	$totalMemoryKB = [double]$os.TotalVisibleMemorySize
	$freeMemoryKB = [double]$os.FreePhysicalMemory
	$physicalMemoryPercent = if ($totalMemoryKB -gt 0) {
		(($totalMemoryKB - $freeMemoryKB) / $totalMemoryKB) * 100
	}
	else { 0 }

	$networkBytesPerSecond = ($network | Measure-Object -Property BytesTotalPersec -Sum).Sum
	if ($null -eq $networkBytesPerSecond) { $networkBytesPerSecond = 0 }

	[PSCustomObject]@{
		TimestampUtc          = (Get-Date).ToUniversalTime().ToString('o')
		CpuPercent            = [math]::Round([double]$processor.PercentProcessorTime, 2)
		PhysicalMemoryPercent = [math]::Round($physicalMemoryPercent, 2)
		CommitPercent         = [math]::Round([double]$memory.PercentCommittedBytesInUse, 2)
		AvailableMemoryMB     = [math]::Round($freeMemoryKB / 1KB, 2)
		PagedPoolMB           = [math]::Round(([double]$memory.PoolPagedBytes / 1MB), 2)
		NonPagedPoolMB        = [math]::Round(([double]$memory.PoolNonpagedBytes / 1MB), 2)
		PageReadsPerSecond    = [math]::Round([double]$memory.PageReadsPersec, 2)
		PageWritesPerSecond   = [math]::Round([double]$memory.PageWritesPersec, 2)
		DiskActivePercent     = if ($null -ne $disk) { [math]::Round([double]$disk.PercentDiskTime, 2) } else { 0 }
		DiskQueueLength       = if ($null -ne $disk) { [math]::Round([double]$disk.CurrentDiskQueueLength, 2) } else { 0 }
		DiskReadMBps          = if ($null -ne $disk) { [math]::Round(([double]$disk.DiskReadBytesPersec / 1MB), 2) } else { 0 }
		DiskWriteMBps         = if ($null -ne $disk) { [math]::Round(([double]$disk.DiskWriteBytesPersec / 1MB), 2) } else { 0 }
		NetworkMbps           = [math]::Round((([double]$networkBytesPerSecond * 8) / 1MB), 2)
		ProcessCount          = $processes.Count
		ThreadCount           = [int](($processes | ForEach-Object { $_.Threads.Count } | Measure-Object -Sum).Sum)
		HandleCount           = [int](($processes | Measure-Object -Property HandleCount -Sum).Sum)
	}
}

function Get-ProcessSnapshot {
	param(
		[hashtable]$PreviousCpuSeconds,
		[double]$ElapsedSeconds,
		[int]$LogicalProcessorCount,
		[int]$RankingLimit
	)

	$rows = foreach ($process in @(Get-Process -ErrorAction SilentlyContinue)) {
		$id = [int]$process.Id
		$cpuSeconds = [double](Get-SafeValue { $process.TotalProcessorTime.TotalSeconds } 0)
		$previousCpu = if ($PreviousCpuSeconds.ContainsKey($id)) { [double]$PreviousCpuSeconds[$id] } else { $cpuSeconds }
		$cpuDelta = [math]::Max(0, $cpuSeconds - $previousCpu)
		$cpuPercent = if ($ElapsedSeconds -gt 0 -and $LogicalProcessorCount -gt 0) {
			($cpuDelta / ($ElapsedSeconds * $LogicalProcessorCount)) * 100
		}
		else { 0 }

		$startTimeUtc = Get-SafeValue { $process.StartTime.ToUniversalTime().ToString('o') } ''
		$path = Get-SafeValue { [string]$process.Path } ''
		$company = Get-SafeValue { [string]$process.Company } ''

		[PSCustomObject]@{
			TimestampUtc     = (Get-Date).ToUniversalTime().ToString('o')
			ProcessId        = $id
			ProcessName      = [string]$process.ProcessName
			StartTimeUtc     = $startTimeUtc
			Path             = $path
			Company          = $company
			CpuPercent       = [math]::Round($cpuPercent, 2)
			WorkingSetMB     = [math]::Round(([double]$process.WorkingSet64 / 1MB), 2)
			PrivateMemoryMB  = [math]::Round(([double]$process.PrivateMemorySize64 / 1MB), 2)
			HandleCount      = [int](Get-SafeValue { $process.HandleCount } 0)
			ThreadCount      = [int](Get-SafeValue { $process.Threads.Count } 0)
			Responding       = [bool](Get-SafeValue { $process.Responding } $true)
			CumulativeCpuSec = [math]::Round($cpuSeconds, 2)
		}
	}

	$nextCpu = @{}
	foreach ($row in $rows) { $nextCpu[[int]$row.ProcessId] = [double]$row.CumulativeCpuSec }

	# Retain the union of the most relevant processes rather than every idle process.
	$selected = @(
		$rows | Sort-Object CpuPercent -Descending | Select-Object -First $RankingLimit
		$rows | Sort-Object WorkingSetMB -Descending | Select-Object -First $RankingLimit
		$rows | Sort-Object PrivateMemoryMB -Descending | Select-Object -First $RankingLimit
		$rows | Sort-Object HandleCount -Descending | Select-Object -First $RankingLimit
	) | Sort-Object ProcessId, StartTimeUtc -Unique

	[PSCustomObject]@{
		Rows       = @($selected)
		NextCpuMap = $nextCpu
	}
}

$logicalProcessors = [int](Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).NumberOfLogicalProcessors
$sampleTarget = [math]::Max(1, [math]::Floor($DurationSeconds / $IntervalSeconds))
$systemSamples = [System.Collections.Generic.List[object]]::new()
$processSamples = [System.Collections.Generic.List[object]]::new()
$startedAt = Get-Date
$previousAt = $startedAt
$previousCpu = @{}

# Establish a process CPU baseline before the first timed interval.
foreach ($process in @(Get-Process -ErrorAction SilentlyContinue)) {
	$previousCpu[[int]$process.Id] = [double](Get-SafeValue { $process.TotalProcessorTime.TotalSeconds } 0)
}

Write-Host "Collecting $sampleTarget performance samples every $IntervalSeconds second(s)..." -ForegroundColor Cyan

for ($sampleIndex = 1; $sampleIndex -le $sampleTarget; $sampleIndex++) {
	Start-Sleep -Seconds $IntervalSeconds
	$sampledAt = Get-Date
	$elapsedSeconds = [math]::Max(0.001, ($sampledAt - $previousAt).TotalSeconds)

	$systemSamples.Add((Get-SystemSnapshot))
	$processSnapshot = Get-ProcessSnapshot -PreviousCpuSeconds $previousCpu -ElapsedSeconds $elapsedSeconds -LogicalProcessorCount $logicalProcessors -RankingLimit $TopProcessCount
	foreach ($row in $processSnapshot.Rows) { $processSamples.Add($row) }

	$previousCpu = $processSnapshot.NextCpuMap
	$previousAt = $sampledAt
	Write-Progress -Activity 'Collecting Windows performance evidence' -Status "Sample $sampleIndex of $sampleTarget" -PercentComplete (($sampleIndex / $sampleTarget) * 100)
}

Write-Progress -Activity 'Collecting Windows performance evidence' -Completed

$systemCsv = Join-Path $OutputDirectory 'system-samples.csv'
$processCsv = Join-Path $OutputDirectory 'process-samples.csv'
$evidenceJson = Join-Path $OutputDirectory 'performance-evidence.json'

$systemSamples | Export-Csv -Path $systemCsv -NoTypeInformation -Encoding UTF8
$processSamples | Export-Csv -Path $processCsv -NoTypeInformation -Encoding UTF8

$evidence = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'collect-performance-evidence'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Host          = [PSCustomObject]@{
		OperatingSystem      = [Environment]::OSVersion.VersionString
		PowerShellVersion    = $PSVersionTable.PSVersion.ToString()
		LogicalProcessors    = $logicalProcessors
		TotalPhysicalMemoryGB = [math]::Round(([double](Get-CimInstance -ClassName Win32_ComputerSystem).TotalPhysicalMemory / 1GB), 2)
	}
	Collection    = [PSCustomObject]@{
		StartedAtUtc         = $startedAt.ToUniversalTime().ToString('o')
		CompletedAtUtc       = (Get-Date).ToUniversalTime().ToString('o')
		IntervalSeconds      = $IntervalSeconds
		RequestedDurationSec = $DurationSeconds
		SampleCount          = $systemSamples.Count
		LogicalProcessors    = $logicalProcessors
		TopProcessCount      = $TopProcessCount
	}
	SystemSamples = @($systemSamples)
	ProcessSamples = @($processSamples)
}

$evidence | ConvertTo-Json -Depth 8 | Set-Content -Path $evidenceJson -Encoding UTF8

Write-Host "Performance evidence written to $OutputDirectory" -ForegroundColor Green
$evidence
