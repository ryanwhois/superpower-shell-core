<#
.SYNOPSIS
    Export scheduled-task execution health with per-task risk scoring.
.DESCRIPTION
    Collects task state and runtime metadata, then computes a bounded health score
    and posture classification to surface degraded and at-risk automation.
.PARAMETER TaskNamePattern
    Wildcard task filter (default: *).
.PARAMETER IncludeDisabled
    Include disabled tasks in analysis.
.PARAMETER StaleRunDays
    Number of days without execution before marking task stale.
.PARAMETER OutputJson
    Path for JSON findings output.
.PARAMETER OutputCsv
    Path for CSV findings output.
.EXAMPLE
    pwsh ./windows/tasks/export-task-execution-health.ps1 -TaskNamePattern "Sps*" -StaleRunDays 7
#>
[CmdletBinding()]
param(
	[string]$TaskNamePattern = '*',
	[switch]$IncludeDisabled,
	[ValidateRange(1, 365)]
	[int]$StaleRunDays = 14,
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'export-task-execution-health/windows-task-execution-health.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'export-task-execution-health/windows-task-execution-health.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

$nowUtc = (Get-Date).ToUniversalTime()
$staleThresholdUtc = $nowUtc.AddDays(-$StaleRunDays)

$tasks = @(Get-ScheduledTask -TaskName $TaskNamePattern -ErrorAction Stop)
if (-not $IncludeDisabled) {
	$tasks = @($tasks | Where-Object State -NE 'Disabled')
}

$rows = foreach ($task in $tasks) {
	$info = $null
	$infoError = $null
	try {
		$info = $task | Get-ScheduledTaskInfo -ErrorAction Stop
	}
	catch {
		$infoError = $_.Exception.Message
	}

	$score = 100
	$issues = @()

	if ([string]$task.State -eq 'Disabled') {
		$score -= 35
		$issues += 'DisabledTask'
	}

	$lastResult = if ($info) { [long]$info.LastTaskResult } else { $null }
	if ($null -ne $lastResult -and $lastResult -ne 0) {
		$score -= 45
		$issues += 'NonZeroLastTaskResult'
	}

	$nextRunUtc = if ($info -and $info.NextRunTime -and $info.NextRunTime.Year -gt 1900) { ([datetime]$info.NextRunTime).ToUniversalTime() } else { $null }
	if ($null -eq $nextRunUtc) {
		$score -= 20
		$issues += 'MissingNextRunTime'
	}

	$lastRunUtc = if ($info -and $info.LastRunTime -and $info.LastRunTime.Year -gt 1900) { ([datetime]$info.LastRunTime).ToUniversalTime() } else { $null }
	if ($null -eq $lastRunUtc) {
		$score -= 10
		$issues += 'NeverRun'
	}
	elseif ($lastRunUtc -lt $staleThresholdUtc -and [string]$task.State -ne 'Disabled') {
		$score -= 15
		$issues += 'StaleExecution'
	}

	if ($infoError) {
		$score -= 25
		$issues += 'TaskInfoUnavailable'
	}

	if ($score -lt 0) {
		$score = 0
	}

	$posture = if ($score -ge 85) {
		'Healthy'
	}
	elseif ($score -ge 60) {
		'Degraded'
	}
	else {
		'AtRisk'
	}

	[PSCustomObject]@{
		TaskPath       = [string]$task.TaskPath
		TaskName       = [string]$task.TaskName
		State          = [string]$task.State
		Enabled        = [bool]$task.Settings.Enabled
		LastRunTime    = if ($info) { $info.LastRunTime } else { $null }
		NextRunTime    = if ($info) { $info.NextRunTime } else { $null }
		LastTaskResult = $lastResult
		HealthScore    = $score
		Posture        = $posture
		Issues         = ($issues -join ';')
		TaskInfoError  = $infoError
	}
}

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'export-task-execution-health'
	GeneratedAt   = $nowUtc.ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Filters       = [PSCustomObject]@{
		TaskNamePattern = $TaskNamePattern
		IncludeDisabled = [bool]$IncludeDisabled
		StaleRunDays    = $StaleRunDays
	}
	Summary       = [PSCustomObject]@{
		TotalTasks         = @($rows).Count
		Healthy            = @($rows | Where-Object Posture -EQ 'Healthy').Count
		Degraded           = @($rows | Where-Object Posture -EQ 'Degraded').Count
		AtRisk             = @($rows | Where-Object Posture -EQ 'AtRisk').Count
		AverageHealthScore = if (@($rows).Count -gt 0) { [math]::Round((@($rows | Measure-Object -Property HealthScore -Average).Average), 2) } else { 0 }
	}
	Findings      = @($rows)
}

$result | ConvertTo-Json -Depth 8 | Set-Content -Path $OutputJson -Encoding UTF8
$rows | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

Write-Host "Task execution health exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$rows | Sort-Object HealthScore, TaskPath, TaskName | Format-Table -AutoSize TaskPath, TaskName, Posture, HealthScore, LastTaskResult, Issues
