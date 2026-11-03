<#
.SYNOPSIS
    Build a prioritized remediation plan from task health and timeline artifacts.
.DESCRIPTION
    Correlates output from export-task-execution-health.ps1 and
    export-task-failure-timeline.ps1 to produce ranked remediation guidance.
.PARAMETER HealthJson
    Path to task execution health JSON.
.PARAMETER FailureTimelineJson
    Path to task failure timeline JSON.
.PARAMETER OutputJson
    Path for JSON plan output.
.PARAMETER OutputCsv
    Path for CSV plan output.
.EXAMPLE
    pwsh ./windows/tasks/plan-task-reliability-remediation.ps1
#>
[CmdletBinding()]
param(
	[string]$HealthJson = $null,
	[string]$FailureTimelineJson = $null,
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
if (-not $PSBoundParameters.ContainsKey('HealthJson')) { $HealthJson = Resolve-SpsToolOutputPath -RelativePath 'export-task-execution-health/windows-task-execution-health.json' }
if (-not $PSBoundParameters.ContainsKey('FailureTimelineJson')) { $FailureTimelineJson = Resolve-SpsToolOutputPath -RelativePath 'export-task-failure-timeline/windows-task-failure-timeline.json' }
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'plan-task-reliability-remediation/windows-task-reliability-remediation-plan.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'plan-task-reliability-remediation/windows-task-reliability-remediation-plan.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

if (-not (Test-Path -LiteralPath $HealthJson)) {
	throw "Health JSON not found: $HealthJson"
}
if (-not (Test-Path -LiteralPath $FailureTimelineJson)) {
	throw "Failure timeline JSON not found: $FailureTimelineJson"
}

function Get-TaskKey {
	param([string]$TaskPath, [string]$TaskName)
	return ('{0}|{1}' -f $TaskPath, $TaskName)
}

function Add-TaskRecommendation {
	param(
		[ref]$Map,
		[string]$TaskPath,
		[string]$TaskName,
		[string]$Reason,
		[string]$Recommendation,
		[int]$PriorityDelta
	)

	$key = Get-TaskKey -TaskPath $TaskPath -TaskName $TaskName
	if (-not $Map.Value.ContainsKey($key)) {
		$Map.Value[$key] = [PSCustomObject]@{
			TaskPath        = $TaskPath
			TaskName        = $TaskName
			PriorityScore   = 0
			Reasons         = New-Object System.Collections.Generic.List[string]
			Recommendations = New-Object System.Collections.Generic.List[string]
		}
	}

	$item = $Map.Value[$key]
	$item.PriorityScore += $PriorityDelta
	if (-not $item.Reasons.Contains($Reason)) {
		[void]$item.Reasons.Add($Reason)
	}
	if (-not $item.Recommendations.Contains($Recommendation)) {
		[void]$item.Recommendations.Add($Recommendation)
	}
}

$healthDoc = Get-Content -LiteralPath $HealthJson -Raw | ConvertFrom-Json
$timelineDoc = Get-Content -LiteralPath $FailureTimelineJson -Raw | ConvertFrom-Json

$healthFindings = @($healthDoc.Findings)
$timelineFindings = @($timelineDoc.Findings)

$planMap = @{}

foreach ($finding in $healthFindings) {
	$taskPath = [string]$finding.TaskPath
	$taskName = [string]$finding.TaskName
	$issues = @(([string]$finding.Issues -split ';') | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
	$posture = [string]$finding.Posture

	if ($posture -eq 'AtRisk') {
		Add-TaskRecommendation -Map ([ref]$planMap) -TaskPath $taskPath -TaskName $taskName -Reason 'AtRiskHealthPosture' -Recommendation 'Run dependency check and inspect LastTaskResult.' -PriorityDelta 40
	}
	elseif ($posture -eq 'Degraded') {
		Add-TaskRecommendation -Map ([ref]$planMap) -TaskPath $taskPath -TaskName $taskName -Reason 'DegradedHealthPosture' -Recommendation 'Review trigger cadence and execution history.' -PriorityDelta 20
	}

	if ($issues -contains 'NonZeroLastTaskResult') {
		Add-TaskRecommendation -Map ([ref]$planMap) -TaskPath $taskPath -TaskName $taskName -Reason 'NonZeroLastTaskResult' -Recommendation 'Validate task action command, script path, and arguments.' -PriorityDelta 30
	}
	if ($issues -contains 'MissingNextRunTime') {
		Add-TaskRecommendation -Map ([ref]$planMap) -TaskPath $taskPath -TaskName $taskName -Reason 'MissingNextRunTime' -Recommendation 'Ensure at least one enabled trigger is configured.' -PriorityDelta 20
	}
	if ($issues -contains 'StaleExecution') {
		Add-TaskRecommendation -Map ([ref]$planMap) -TaskPath $taskPath -TaskName $taskName -Reason 'StaleExecution' -Recommendation 'Run task manually and verify dependencies and principals.' -PriorityDelta 15
	}
}

$timelineByTask = $timelineFindings | Where-Object TaskName | Group-Object TaskName
foreach ($group in $timelineByTask) {
	$taskName = [string]$group.Name
	$highRiskCount = @($group.Group | Where-Object Risk -EQ 'High').Count
	$mediumRiskCount = @($group.Group | Where-Object Risk -EQ 'Medium').Count

	# Timeline events do not always expose a TaskPath, so map with wildcard path.
	$taskPath = '\'
	if ($highRiskCount -ge 3) {
		Add-TaskRecommendation -Map ([ref]$planMap) -TaskPath $taskPath -TaskName $taskName -Reason 'RepeatedHighRiskTimelineEvents' -Recommendation 'Collect Task Scheduler Operational events and correlate failure windows.' -PriorityDelta 35
	}
	elseif ($highRiskCount -gt 0 -or $mediumRiskCount -ge 3) {
		Add-TaskRecommendation -Map ([ref]$planMap) -TaskPath $taskPath -TaskName $taskName -Reason 'ElevatedTimelineRisk' -Recommendation 'Review recurring warning/error timeline events for this task.' -PriorityDelta 15
	}
}

$rows = @(
	foreach ($key in $planMap.Keys) {
		$item = $planMap[$key]
		[PSCustomObject]@{
			TaskPath        = [string]$item.TaskPath
			TaskName        = [string]$item.TaskName
			PriorityScore   = [int]$item.PriorityScore
			Priority        = if ($item.PriorityScore -ge 60) { 'High' } elseif ($item.PriorityScore -ge 30) { 'Medium' } else { 'Low' }
			Reasons         = ($item.Reasons -join ';')
			Recommendations = ($item.Recommendations -join ';')
		}
	}
)

$sortedRows = @(
	$rows | Sort-Object -Property @{ Expression = 'PriorityScore'; Descending = $true }, TaskPath, TaskName
)

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'plan-task-reliability-remediation'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Inputs        = [PSCustomObject]@{
		HealthJson          = (Resolve-Path -LiteralPath $HealthJson).Path
		FailureTimelineJson = (Resolve-Path -LiteralPath $FailureTimelineJson).Path
	}
	Summary       = [PSCustomObject]@{
		PlannedTasks   = @($sortedRows).Count
		HighPriority   = @($sortedRows | Where-Object Priority -EQ 'High').Count
		MediumPriority = @($sortedRows | Where-Object Priority -EQ 'Medium').Count
		LowPriority    = @($sortedRows | Where-Object Priority -EQ 'Low').Count
	}
	Findings      = @($sortedRows)
}

$result | ConvertTo-Json -Depth 8 | Set-Content -Path $OutputJson -Encoding UTF8
$sortedRows | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

Write-Host "Task reliability remediation plan exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$sortedRows | Format-Table -AutoSize TaskPath, TaskName, Priority, PriorityScore, Reasons
