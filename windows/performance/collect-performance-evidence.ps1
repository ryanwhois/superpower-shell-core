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

function Get-SampleValue($Record, [string]$Property, [double]$Scale = 1) {
	if ($null -eq $Record) { return $null }
	$field = $Record.PSObject.Properties[$Property]
	if ($null -eq $field -or $null -eq $field.Value) { return $null }
	return [math]::Round([double]$field.Value * $Scale, 2)
}

function Get-SystemSnapshot {
	$queryErrors = @()
	$processor = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction SilentlyContinue -ErrorVariable +queryErrors
	$memory = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Memory -ErrorAction SilentlyContinue -ErrorVariable +queryErrors
	$os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue -ErrorVariable +queryErrors
	$disk = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfDisk_PhysicalDisk -Filter "Name='_Total'" -ErrorAction SilentlyContinue -ErrorVariable +queryErrors
	$network = @(Get-CimInstance -ClassName Win32_PerfFormattedData_Tcpip_NetworkInterface -ErrorAction SilentlyContinue -ErrorVariable +queryErrors)
	$processes = @(Get-Process -ErrorAction SilentlyContinue -ErrorVariable +queryErrors)
	$totalMemoryKB = Get-SampleValue $os 'TotalVisibleMemorySize'
	$freeMemoryKB = Get-SampleValue $os 'FreePhysicalMemory'
	$networkMbps = if ($network.Count) {
		$rates = @(foreach ($adapter in $network) { Get-SampleValue $adapter 'BytesTotalPersec' })
		if (@($rates | Where-Object { $null -ne $_ }).Count -eq $network.Count) {
			[math]::Round((($rates | Measure-Object -Sum).Sum * 8 / 1MB), 2)
		}
	}
	$snapshot = [PSCustomObject]@{
		TimestampUtc          = [DateTimeOffset]::UtcNow.ToString('o')
		CpuPercent            = Get-SampleValue $processor 'PercentProcessorTime'
		PhysicalMemoryPercent = if ($totalMemoryKB -gt 0 -and $null -ne $freeMemoryKB) { [math]::Round((1 - $freeMemoryKB / $totalMemoryKB) * 100, 2) }
		CommitPercent         = Get-SampleValue $memory 'PercentCommittedBytesInUse'
		AvailableMemoryMB     = Get-SampleValue $os 'FreePhysicalMemory' (1 / 1KB)
		PagedPoolMB           = Get-SampleValue $memory 'PoolPagedBytes' (1 / 1MB)
		NonPagedPoolMB        = Get-SampleValue $memory 'PoolNonpagedBytes' (1 / 1MB)
		PageReadsPerSecond    = Get-SampleValue $memory 'PageReadsPersec'
		PageWritesPerSecond   = Get-SampleValue $memory 'PageWritesPersec'
		DiskActivePercent     = Get-SampleValue $disk 'PercentDiskTime'
		DiskQueueLength       = Get-SampleValue $disk 'CurrentDiskQueueLength'
		DiskReadMBps          = Get-SampleValue $disk 'DiskReadBytesPersec' (1 / 1MB)
		DiskWriteMBps         = Get-SampleValue $disk 'DiskWriteBytesPersec' (1 / 1MB)
		NetworkMbps           = $networkMbps
		ProcessCount          = if ($processes.Count) { $processes.Count }
		ThreadCount           = if ($processes.Count) { ($processes | ForEach-Object { $_.Threads.Count } | Measure-Object -Sum).Sum }
		HandleCount           = if ($processes.Count) { ($processes | Measure-Object -Property HandleCount -Sum).Sum }
	}
	$metrics = @($snapshot.PSObject.Properties | Where-Object Name -ne 'TimestampUtc')
	$missing = @($metrics | Where-Object { $null -eq $_.Value } | ForEach-Object Name)
	$denied = @($queryErrors | Where-Object { $_.Exception -is [UnauthorizedAccessException] -or $_.CategoryInfo.Category -in 'PermissionDenied','SecurityError' })
	$status = if (-not $missing.Count -and -not $queryErrors.Count) { 'Completed' }
		elseif ($missing.Count -lt $metrics.Count) { 'Partial' }
		elseif ($denied.Count -and $denied.Count -eq $queryErrors.Count) { 'Denied' } else { 'Failed' }
	$snapshot | Add-Member -NotePropertyName Availability -NotePropertyValue ([pscustomobject]@{Status=$status; UnavailableMetrics=$missing})
	return $snapshot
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
		$cpuSeconds = Get-SafeValue { $process.TotalProcessorTime.TotalSeconds }
		$previousCpu = $PreviousCpuSeconds[$id]
		$cpuPercent = if ($null -ne $previousCpu -and $null -ne $cpuSeconds -and $cpuSeconds -ge $previousCpu -and $ElapsedSeconds -gt 0 -and $LogicalProcessorCount -gt 0) {
			[math]::Round((($cpuSeconds - $previousCpu) / ($ElapsedSeconds * $LogicalProcessorCount)) * 100, 2)
		}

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
			CpuPercent       = $cpuPercent
			WorkingSetMB     = Get-SampleValue $process 'WorkingSet64' (1 / 1MB)
			PrivateMemoryMB  = Get-SampleValue $process 'PrivateMemorySize64' (1 / 1MB)
			HandleCount      = Get-SafeValue { $process.HandleCount }
			ThreadCount      = Get-SafeValue { $process.Threads.Count }
			Responding       = Get-SafeValue { $process.Responding }
			CumulativeCpuSec = $cpuSeconds
		}
	}

	$nextCpu = @{}
	foreach ($row in $rows) { $nextCpu[[int]$row.ProcessId] = $row.CumulativeCpuSec }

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

$computerSystem = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
$logicalProcessors = Get-SampleValue $computerSystem 'NumberOfLogicalProcessors'
$sampleTarget = [math]::Max(1, [math]::Floor($DurationSeconds / $IntervalSeconds))
$systemSamples = [System.Collections.Generic.List[object]]::new()
$processSamples = [System.Collections.Generic.List[object]]::new()
$startedAt = Get-Date
$previousAt = $startedAt
$previousCpu = @{}

# Establish a process CPU baseline before the first timed interval.
foreach ($process in @(Get-Process -ErrorAction SilentlyContinue)) {
	$previousCpu[[int]$process.Id] = Get-SafeValue { $process.TotalProcessorTime.TotalSeconds }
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

$systemSamples | Select-Object -Property * -ExcludeProperty Availability | Export-Csv -Path $systemCsv -NoTypeInformation -Encoding UTF8
$processSamples | Export-Csv -Path $processCsv -NoTypeInformation -Encoding UTF8

$evidence = [PSCustomObject]@{
	SchemaVersion = '1.0'
	CounterAvailability = 'NullWhenUnavailable'
	Tool          = 'collect-performance-evidence'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Host          = [PSCustomObject]@{
		OperatingSystem      = [Environment]::OSVersion.VersionString
		PowerShellVersion    = $PSVersionTable.PSVersion.ToString()
		LogicalProcessors    = $logicalProcessors
		TotalPhysicalMemoryGB = Get-SampleValue $computerSystem 'TotalPhysicalMemory' (1 / 1GB)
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
