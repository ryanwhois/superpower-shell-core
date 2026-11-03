<#
.SYNOPSIS
    Export a recent timeline of Task Scheduler warning/error events.
.DESCRIPTION
    Reads Task Scheduler operational log events, normalizes task identity, and
    emits a triage-focused timeline with risk grading for rapid investigation.
.PARAMETER DaysBack
    Number of days of event history to include.
.PARAMETER TaskNamePattern
    Wildcard pattern for task name filtering after event parsing.
.PARAMETER MaxEvents
    Maximum number of events to process.
.PARAMETER OutputJson
    Path for JSON findings output.
.PARAMETER OutputCsv
    Path for CSV findings output.
.EXAMPLE
    pwsh ./windows/tasks/export-task-failure-timeline.ps1 -DaysBack 3 -TaskNamePattern "Sps*"
#>
[CmdletBinding()]
param(
	[ValidateRange(1, 90)]
	[int]$DaysBack = 7,
	[string]$TaskNamePattern = '*',
	[ValidateRange(1, 5000)]
	[int]$MaxEvents = 500,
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'export-task-failure-timeline/windows-task-failure-timeline.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'export-task-failure-timeline/windows-task-failure-timeline.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

function Get-TaskNameFromMessage {
	# Parse task name from localized Task Scheduler event message text.
	param([string]$Message)

	if ([string]::IsNullOrWhiteSpace($Message)) {
		return $null
	}

	$taskNameMatch = [regex]::Match($Message, '(?im)Task Name:\s*([^\r\n]+)')
	if ($taskNameMatch.Success) {
		return $taskNameMatch.Groups[1].Value.Trim()
	}

	return $null
}

function Get-EventRisk {
	param([int]$Id, [string]$LevelName)

	if ($LevelName -in @('Critical', 'Error') -or $Id -in @(103, 111, 203)) {
		return 'High'
	}
	if ($LevelName -eq 'Warning' -or $Id -in @(204, 214)) {
		return 'Medium'
	}

	return 'Low'
}

$startTime = (Get-Date).AddDays(-$DaysBack)
$eventFilter = @{
	LogName   = 'Microsoft-Windows-TaskScheduler/Operational'
	StartTime = $startTime
}

$events = @()
try {
	$events = @(Get-WinEvent -FilterHashtable $eventFilter -ErrorAction Stop | Select-Object -First $MaxEvents)
}
catch {
	if ($_.Exception.Message -like '*No events were found that match the specified selection criteria*') {
		$events = @()
	}
	else {
		throw
	}
}

$rows = foreach ($event in $events) {
	$taskName = Get-TaskNameFromMessage -Message ([string]$event.Message)
	if ($taskName -and $taskName -notlike $TaskNamePattern) {
		continue
	}

	[PSCustomObject]@{
		TimeCreated = $event.TimeCreated
		EventId     = [int]$event.Id
		Level       = [string]$event.LevelDisplayName
		Risk        = Get-EventRisk -Id ([int]$event.Id) -LevelName ([string]$event.LevelDisplayName)
		MachineName = [string]$event.MachineName
		TaskName    = $taskName
		Provider    = [string]$event.ProviderName
		Message     = ([string]$event.Message -replace '\s+', ' ').Trim()
	}
}

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'export-task-failure-timeline'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Filters       = [PSCustomObject]@{
		DaysBack        = $DaysBack
		TaskNamePattern = $TaskNamePattern
		MaxEvents       = $MaxEvents
	}
	Summary       = [PSCustomObject]@{
		Events        = @($rows).Count
		HighRisk      = @($rows | Where-Object Risk -EQ 'High').Count
		MediumRisk    = @($rows | Where-Object Risk -EQ 'Medium').Count
		DistinctTasks = @($rows | Where-Object TaskName | Select-Object -ExpandProperty TaskName -Unique).Count
	}
	Findings      = @($rows)
}

$result | ConvertTo-Json -Depth 8 | Set-Content -Path $OutputJson -Encoding UTF8
$rows | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

Write-Host "Task failure timeline exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$rows | Sort-Object TimeCreated -Descending | Select-Object -First 20 | Format-Table -AutoSize TimeCreated, EventId, Level, Risk, TaskName
