<#
.SYNOPSIS
    Export scheduled task inventory as JSON and CSV artifacts.
.DESCRIPTION
    Captures task metadata, run-time state, principal, trigger count, and next/last
    run details from Task Scheduler for posture and drift tracking.
.PARAMETER TaskNamePattern
    Wildcard task name filter (default: *).
.PARAMETER IncludeDisabled
    Include disabled tasks in output.
.PARAMETER OutputJson
    Path for JSON findings output.
.PARAMETER OutputCsv
    Path for CSV findings output.
.EXAMPLE
    pwsh ./windows/tasks/export-scheduled-task-inventory.ps1 -TaskNamePattern "Weekly*"
#>
[CmdletBinding()]
param(
	[string]$TaskNamePattern = '*',
	[switch]$IncludeDisabled,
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'export-scheduled-task-inventory/windows-scheduled-task-inventory.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'export-scheduled-task-inventory/windows-scheduled-task-inventory.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

$tasks = @(Get-ScheduledTask -TaskName $TaskNamePattern -ErrorAction Stop)
if (-not $IncludeDisabled) {
	$tasks = @($tasks | Where-Object State -NE 'Disabled')
}

$rows = @(foreach ($task in $tasks) {
	$info = $null
	$status = 'OK'
	try {
		$info = $task | Get-ScheduledTaskInfo -ErrorAction Stop
	}
	catch {
		$status = if ($_.Exception -is [UnauthorizedAccessException] -or $_.CategoryInfo.Category -in 'PermissionDenied','SecurityError') { 'DENIED' } else { 'ERROR' }
		$info = $null
	}

	[PSCustomObject]@{
		Status          = $status
		TaskPath        = [string]$task.TaskPath
		TaskName        = [string]$task.TaskName
		State           = [string]$task.State
		Enabled         = [bool]$task.Settings.Enabled
		Hidden          = [bool]$task.Settings.Hidden
		PrincipalUserId = [string]$task.Principal.UserId
		RunLevel        = [string]$task.Principal.RunLevel
		TriggerCount    = @($task.Triggers).Count
		ActionCount     = @($task.Actions).Count
		LastRunTime     = if ($info) { $info.LastRunTime } else { $null }
		NextRunTime     = if ($info) { $info.NextRunTime } else { $null }
		LastTaskResult  = if ($info) { $info.LastTaskResult } else { $null }
	}
})

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'export-scheduled-task-inventory'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Filters       = [PSCustomObject]@{
		TaskNamePattern = $TaskNamePattern
		IncludeDisabled = [bool]$IncludeDisabled
	}
	Summary       = [PSCustomObject]@{
		TotalTasks = @($rows).Count
		Ready      = @($rows | Where-Object State -EQ 'Ready').Count
		Running    = @($rows | Where-Object State -EQ 'Running').Count
		Disabled   = @($rows | Where-Object State -EQ 'Disabled').Count
		Hidden     = @($rows | Where-Object Hidden).Count
	}
	Findings      = @($rows)
}

$result | ConvertTo-Json -Depth 7 | Set-Content -Path $OutputJson -Encoding UTF8
$rows | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

Write-Host "Scheduled task inventory exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$rows | Sort-Object TaskPath, TaskName | Format-Table -AutoSize TaskPath, TaskName, State, Enabled, TriggerCount, LastTaskResult
