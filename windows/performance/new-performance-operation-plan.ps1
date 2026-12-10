<#
.SYNOPSIS
    Convert Windows performance evidence into a prioritized operation plan.
.DESCRIPTION
    Applies transparent threshold rules to system and process time-series data.
    Findings are evidence-backed and actions are structured data, not executable
    command strings. Process termination candidates are excluded unless the
    operator explicitly requests them.
.PARAMETER EvidenceJson
    JSON produced by collect-performance-evidence.ps1.
.PARAMETER IncludeStopCandidates
    Include high-risk StopProcess candidates for qualifying user processes.
.PARAMETER OutputDirectory
    Destination for JSON, CSV, and Markdown plan artifacts.
.EXAMPLE
    pwsh ./windows/performance/new-performance-operation-plan.ps1
#>
[CmdletBinding()]
param(
	[string]$EvidenceJson = $null,

	[switch]$IncludeStopCandidates,

	[string]$OutputDirectory = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) { throw "Shared tool runtime not found: $toolRuntimePath" }
. (Resolve-Path -LiteralPath $toolRuntimePath)
# Resolve shared output locations after the runtime selects the repository or package root.
if (-not $PSBoundParameters.ContainsKey('EvidenceJson')) { $EvidenceJson = Resolve-SpsToolOutputPath -RelativePath 'collect-performance-evidence/performance-evidence.json' }
if (-not $PSBoundParameters.ContainsKey('OutputDirectory')) { $OutputDirectory = Resolve-SpsToolOutputPath -RelativePath 'new-performance-operation-plan' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputDirectory)


if (-not (Test-Path -LiteralPath $EvidenceJson -PathType Leaf)) {
	throw "Performance evidence not found: $EvidenceJson"
}

$evidence = Get-Content -LiteralPath $EvidenceJson -Raw | ConvertFrom-Json
if ([string]$evidence.SchemaVersion -ne '1.0' -or [string]$evidence.Tool -ne 'collect-performance-evidence') {
	throw 'Unsupported performance evidence schema or producer.'
}

function Get-Statistic {
	param(
		[object[]]$Rows,
		[Parameter(Mandatory)][string]$Property,
		[ValidateSet('Average', 'Maximum', 'Minimum', 'Sum')][string]$Kind
	)

	if (@($Rows).Count -eq 0) { return $null }
	foreach ($row in $Rows) {
		$field = $row.PSObject.Properties[$Property]
		if ($null -eq $field -or $null -eq $field.Value) { return $null }
	}
	$result = switch ($Kind) {
		'Average' { $Rows | Measure-Object -Property $Property -Average }
		'Maximum' { $Rows | Measure-Object -Property $Property -Maximum }
		'Minimum' { $Rows | Measure-Object -Property $Property -Minimum }
		'Sum'     { $Rows | Measure-Object -Property $Property -Sum }
	}
	$value = $result.$Kind
	if ($null -eq $value) { return $null }
	return [math]::Round([double]$value, 2)
}

function Test-ProtectedProcessName {
	param([string]$Name)

	$protectedNames = @(
		'csrss', 'dwm', 'idle', 'lsass', 'memory compression', 'msmpeng',
		'registry', 'services', 'smss', 'system', 'wininit', 'winlogon'
	)
	return $protectedNames -contains $Name.ToLowerInvariant()
}

$actions = [System.Collections.Generic.List[object]]::new()
$actionIndex = 1

function Add-PlanAction {
	param(
		[string]$Domain,
		[string]$Subject,
		[string]$Severity,
		[int]$Score,
		[string]$Finding,
		[string]$Recommendation,
		[string]$OperationType = 'Review',
		[bool]$Executable = $false,
		[string]$Risk = 'None',
		[object]$Target = $null
	)

	$script:actions.Add([PSCustomObject]@{
		ActionId       = ('PERF-ACT-{0:d3}' -f $script:actionIndex)
		Domain         = $Domain
		Subject        = $Subject
		Severity       = $Severity
		PriorityScore  = $Score
		Finding        = $Finding
		Recommendation = $Recommendation
		OperationType  = $OperationType
		Executable     = $Executable
		Risk           = $Risk
		Target         = $Target
	})
	$script:actionIndex++
}

$systemRows = @($evidence.SystemSamples)
if ($systemRows.Count -eq 0) { throw 'Evidence contains no system samples.' }

$avgCpu = Get-Statistic -Rows $systemRows -Property CpuPercent -Kind Average
$peakCpu = Get-Statistic -Rows $systemRows -Property CpuPercent -Kind Maximum
$avgPhysicalMemory = Get-Statistic -Rows $systemRows -Property PhysicalMemoryPercent -Kind Average
$peakPhysicalMemory = Get-Statistic -Rows $systemRows -Property PhysicalMemoryPercent -Kind Maximum
$avgCommit = Get-Statistic -Rows $systemRows -Property CommitPercent -Kind Average
$peakCommit = Get-Statistic -Rows $systemRows -Property CommitPercent -Kind Maximum
$avgPageReads = Get-Statistic -Rows $systemRows -Property PageReadsPerSecond -Kind Average
$avgPageWrites = Get-Statistic -Rows $systemRows -Property PageWritesPerSecond -Kind Average
$avgPagedPool = Get-Statistic -Rows $systemRows -Property PagedPoolMB -Kind Average
$avgNonPagedPool = Get-Statistic -Rows $systemRows -Property NonPagedPoolMB -Kind Average
$avgDiskActive = Get-Statistic -Rows $systemRows -Property DiskActivePercent -Kind Average
$peakDiskQueue = Get-Statistic -Rows $systemRows -Property DiskQueueLength -Kind Maximum

if ($avgCpu -ge 75 -or $peakCpu -ge 95) {
	Add-PlanAction -Domain 'System' -Subject 'CPU' -Severity 'High' -Score 80 `
		-Finding "CPU averaged $avgCpu% and peaked at $peakCpu%." `
		-Recommendation 'Correlate the CPU interval with per-process findings; investigate thermal or power throttling if no process explains the pressure.'
}
elseif ($avgCpu -ge 50) {
	Add-PlanAction -Domain 'System' -Subject 'CPU' -Severity 'Medium' -Score 45 `
		-Finding "CPU averaged $avgCpu% and peaked at $peakCpu%." `
		-Recommendation 'Repeat collection under a known idle baseline and compare the same workload.'
}

if ($avgPhysicalMemory -ge 80 -or $peakPhysicalMemory -ge 90 -or $peakCommit -ge 90) {
	$severity = if ($peakPhysicalMemory -ge 95 -or $peakCommit -ge 95) { 'High' } else { 'Medium' }
	$score = if ($severity -eq 'High') { 85 } else { 60 }
	Add-PlanAction -Domain 'System' -Subject 'Memory' -Severity $severity -Score $score `
		-Finding "Physical memory averaged $avgPhysicalMemory% (peak $peakPhysicalMemory%); commit averaged $avgCommit% (peak $peakCommit%)." `
		-Recommendation 'Prioritize large or growing private working sets. Confirm whether paging persists after closing expected workloads before changing startup or service configuration.'
}
elseif ($avgPhysicalMemory -ge 70 -or $peakPhysicalMemory -ge 80) {
	Add-PlanAction -Domain 'System' -Subject 'Memory' -Severity 'Low' -Score 30 `
		-Finding "Physical memory is elevated rather than acute: average $avgPhysicalMemory%, peak $peakPhysicalMemory%, with commit peaking at $peakCommit%." `
		-Recommendation 'Establish an idle baseline, then inspect large and growing process working sets before taking action.'
}

if ($avgPagedPool -ge 1024 -or $avgNonPagedPool -ge 1024) {
	Add-PlanAction -Domain 'System' -Subject 'Kernel memory pools' -Severity 'Medium' -Score 55 `
		-Finding "Paged pool averaged $avgPagedPool MB and non-paged pool averaged $avgNonPagedPool MB." `
		-Recommendation 'Repeat after reboot and during idle. If a pool grows monotonically, use PoolMon or Windows Performance Recorder to attribute the kernel allocation tag.'
}

if ($null -ne $avgPageReads -and $null -ne $avgPageWrites -and ($avgPageReads + $avgPageWrites) -ge 50 -and $avgPhysicalMemory -ge 75) {
	Add-PlanAction -Domain 'System' -Subject 'Paging' -Severity 'Medium' -Score 65 `
		-Finding "Paging averaged $avgPageReads reads/s and $avgPageWrites writes/s while physical memory averaged $avgPhysicalMemory%." `
		-Recommendation 'Treat memory pressure as active rather than cosmetic; identify process growth and confirm page-file configuration.'
}

if ($avgDiskActive -ge 80 -and $peakDiskQueue -ge 2) {
	Add-PlanAction -Domain 'System' -Subject 'Disk' -Severity 'High' -Score 75 `
		-Finding "Disk active time averaged $avgDiskActive% and queue length peaked at $peakDiskQueue." `
		-Recommendation 'Correlate with Resource Monitor or Windows Performance Recorder before attributing the bottleneck to a process.'
}

$processGroups = @($evidence.ProcessSamples | Group-Object { "{0}|{1}" -f $_.ProcessId, $_.StartTimeUtc })
foreach ($group in $processGroups) {
	$rows = @($group.Group | Sort-Object TimestampUtc)
	if ($rows.Count -lt 2) { continue }

	$latest = $rows[-1]
	$avgProcessCpu = Get-Statistic -Rows $rows -Property CpuPercent -Kind Average
	$peakProcessCpu = Get-Statistic -Rows $rows -Property CpuPercent -Kind Maximum
	$avgWorkingSet = Get-Statistic -Rows $rows -Property WorkingSetMB -Kind Average
	$peakPrivateMemory = Get-Statistic -Rows $rows -Property PrivateMemoryMB -Kind Maximum
	$workingSetGrowth = if ($null -ne $latest.WorkingSetMB -and $null -ne $rows[0].WorkingSetMB) {
		[math]::Round(($latest.WorkingSetMB - $rows[0].WorkingSetMB), 2)
	}
	$handleGrowth = if ($null -ne $latest.HandleCount -and $null -ne $rows[0].HandleCount) {
		$latest.HandleCount - $rows[0].HandleCount
	}
	$protected = Test-ProtectedProcessName -Name ([string]$latest.ProcessName)
	$subject = '{0} (PID {1})' -f $latest.ProcessName, $latest.ProcessId
	$target = [PSCustomObject]@{
		ProcessId    = [int]$latest.ProcessId
		ProcessName  = [string]$latest.ProcessName
		StartTimeUtc = [string]$latest.StartTimeUtc
		Path         = [string]$latest.Path
	}

	if ($avgProcessCpu -ge 20 -or $peakProcessCpu -ge 60) {
		$severity = if ($avgProcessCpu -ge 40 -or $peakProcessCpu -ge 85) { 'High' } else { 'Medium' }
		$score = if ($severity -eq 'High') { 80 } else { 55 }
		Add-PlanAction -Domain 'Process' -Subject $subject -Severity $severity -Score $score `
			-Finding "CPU averaged $avgProcessCpu% and peaked at $peakProcessCpu% across $($rows.Count) retained samples." `
			-Recommendation 'Confirm the process workload is unexpected, inspect its path and parent/application context, then re-sample before changing it.' `
			-Target $target

		if (-not $protected -and
			-not [string]::IsNullOrWhiteSpace([string]$latest.StartTimeUtc) -and
			-not [string]::IsNullOrWhiteSpace([string]$latest.Path)) {
			Add-PlanAction -Domain 'Process' -Subject $subject -Severity $severity -Score ($score - 5) `
				-Finding "The process sustained elevated CPU and is eligible for guarded priority reduction." `
				-Recommendation 'Preview setting the current process instance to BelowNormal priority; verify responsiveness and CPU pressure afterward.' `
				-OperationType 'SetPriorityBelowNormal' -Executable $true -Risk 'Medium' -Target $target
		}
	}

	if ($avgWorkingSet -ge 1024 -or $peakPrivateMemory -ge 1536 -or ($workingSetGrowth -ge 256 -and $workingSetGrowth -ge ([double]$rows[0].WorkingSetMB * 0.25))) {
		$severity = if ($peakPrivateMemory -ge 3072 -or $workingSetGrowth -ge 1024) { 'High' } else { 'Medium' }
		$score = if ($severity -eq 'High') { 85 } else { 60 }
		Add-PlanAction -Domain 'Process' -Subject $subject -Severity $severity -Score $score `
			-Finding "Working set averaged $avgWorkingSet MB, private memory peaked at $peakPrivateMemory MB, and working set changed by $workingSetGrowth MB." `
			-Recommendation 'Check whether growth follows expected workload or indicates an application leak; close documents safely before considering termination.' `
			-Target $target

		if ($IncludeStopCandidates -and -not $protected -and
			-not [string]::IsNullOrWhiteSpace([string]$latest.StartTimeUtc) -and
			-not [string]::IsNullOrWhiteSpace([string]$latest.Path)) {
			Add-PlanAction -Domain 'Process' -Subject $subject -Severity $severity -Score ($score - 5) `
				-Finding 'A high-memory process was explicitly included as a termination candidate.' `
				-Recommendation 'Preview the operation, save application state, and execute only if normal application shutdown is unavailable.' `
				-OperationType 'StopProcess' -Executable $true -Risk 'High' -Target $target
		}
	}

	if ($latest.HandleCount -ge 5000 -or $handleGrowth -ge 500) {
		Add-PlanAction -Domain 'Process' -Subject $subject -Severity 'Medium' -Score 50 `
			-Finding "Handle count reached $($latest.HandleCount) and changed by $handleGrowth over the retained samples." `
			-Recommendation 'Repeat a longer collection to confirm monotonic handle growth before treating it as a leak.' `
			-Target $target
	}
}

$sortedActions = @($actions | Sort-Object -Property @{ Expression = 'PriorityScore'; Descending = $true }, ActionId)
$plan = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'new-performance-operation-plan'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = [string]$evidence.ComputerName
	Evidence      = [PSCustomObject]@{
		Path              = (Resolve-Path -LiteralPath $EvidenceJson).Path
		GeneratedAt       = [string]$evidence.GeneratedAt
		SampleCount       = [int]$evidence.Collection.SampleCount
		IntervalSeconds   = [int]$evidence.Collection.IntervalSeconds
		LogicalProcessors = [int]$evidence.Collection.LogicalProcessors
	}
	Summary       = [PSCustomObject]@{
		TotalActions      = $sortedActions.Count
		ExecutableActions = @($sortedActions | Where-Object Executable -EQ $true).Count
		HighSeverity      = @($sortedActions | Where-Object Severity -EQ 'High').Count
		MediumSeverity    = @($sortedActions | Where-Object Severity -EQ 'Medium').Count
	}
	Actions       = $sortedActions
}

$planJson = Join-Path $OutputDirectory 'performance-operation-plan.json'
$planCsv = Join-Path $OutputDirectory 'performance-operation-plan.csv'
$planMarkdown = Join-Path $OutputDirectory 'performance-operation-plan.md'

$plan | ConvertTo-Json -Depth 10 | Set-Content -Path $planJson -Encoding UTF8
$sortedActions | Select-Object ActionId, Domain, Subject, Severity, PriorityScore, OperationType, Executable, Risk, Finding, Recommendation | Export-Csv -Path $planCsv -NoTypeInformation -Encoding UTF8

$markdown = [System.Collections.Generic.List[string]]::new()
$markdown.Add('# Windows Performance Operation Plan')
$markdown.Add('')
$markdown.Add("Generated: $($plan.GeneratedAt)")
$markdown.Add("Evidence: $($plan.Evidence.SampleCount) samples at $($plan.Evidence.IntervalSeconds)-second intervals")
$markdown.Add('')
$markdown.Add('## Prioritized Findings')
$markdown.Add('')
if ($sortedActions.Count -eq 0) {
	$markdown.Add('No threshold-based findings were produced. Capture a workload-specific baseline before concluding that the system is healthy.')
}
else {
	foreach ($action in $sortedActions) {
		$markdown.Add("### $($action.ActionId): $($action.Subject)")
		$markdown.Add('')
		$markdown.Add("- Severity: $($action.Severity); score: $($action.PriorityScore); risk: $($action.Risk)")
		$markdown.Add("- Finding: $($action.Finding)")
		$markdown.Add("- Recommendation: $($action.Recommendation)")
		$markdown.Add("- Operation: $($action.OperationType); executable: $($action.Executable)")
		$markdown.Add('')
	}
}
$markdown | Set-Content -Path $planMarkdown -Encoding UTF8

Write-Host "Performance operation plan written to $OutputDirectory" -ForegroundColor Green
$sortedActions | Format-Table -AutoSize ActionId, Severity, Domain, Subject, OperationType, Risk
$plan
