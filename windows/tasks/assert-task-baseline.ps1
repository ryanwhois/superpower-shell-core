<#
.SYNOPSIS
    Assert current scheduled tasks against a baseline snapshot.
.DESCRIPTION
    Compares current scheduled-task posture against a baseline JSON from
    export-scheduled-task-inventory.ps1 and emits violations. Exits with an
    error when violations are detected to support compliance gating.
.PARAMETER BaselineJson
    Path to baseline inventory JSON.
.PARAMETER FailOnExtraTasks
    Flag unexpected tasks that are not in baseline.
.PARAMETER OutputJson
    Path for JSON findings output.
.PARAMETER OutputCsv
    Path for CSV findings output.
.EXAMPLE
    pwsh ./windows/tasks/assert-task-baseline.ps1 -BaselineJson .\baseline.json
#>
[CmdletBinding()]
param(
	[Parameter(Mandatory)]
	[string]$BaselineJson,
	[switch]$FailOnExtraTasks,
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'assert-task-baseline/windows-task-baseline-assertion.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'assert-task-baseline/windows-task-baseline-assertion.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

if (-not (Test-Path -LiteralPath $BaselineJson)) {
	throw "Baseline JSON not found: $BaselineJson"
}

function Get-TaskKey {
	# Build a stable identifier shared between baseline and current snapshots.
	param([string]$TaskPath, [string]$TaskName)
	return ('{0}|{1}' -f $TaskPath, $TaskName)
}

$baselineDoc = Get-Content -LiteralPath $BaselineJson -Raw | ConvertFrom-Json
$baselineRows = @($baselineDoc.Findings)
$currentRows = @()
foreach ($task in @(Get-ScheduledTask -TaskName '*' -ErrorAction Stop)) {
	$currentRows += [PSCustomObject]@{
		TaskPath        = [string]$task.TaskPath
		TaskName        = [string]$task.TaskName
		State           = [string]$task.State
		PrincipalUserId = [string]$task.Principal.UserId
		RunLevel        = [string]$task.Principal.RunLevel
		TriggerCount    = [int]@($task.Triggers).Count
		ActionCount     = [int]@($task.Actions).Count
		Enabled         = [bool]$task.Settings.Enabled
	}
}

$baselineByKey = @{}
foreach ($row in $baselineRows) {
	$baselineByKey[(Get-TaskKey -TaskPath ([string]$row.TaskPath) -TaskName ([string]$row.TaskName))] = $row
}
$currentByKey = @{}
foreach ($row in $currentRows) {
	$currentByKey[(Get-TaskKey -TaskPath ([string]$row.TaskPath) -TaskName ([string]$row.TaskName))] = $row
}

$violations = @()
foreach ($key in $baselineByKey.Keys) {
	$baseline = $baselineByKey[$key]
	$current = $currentByKey[$key]
	if ($null -eq $current) {
		$violations += [PSCustomObject]@{
			TaskPath      = [string]$baseline.TaskPath
			TaskName      = [string]$baseline.TaskName
			ViolationType = 'MissingTask'
			BaselineValue = 'Present'
			CurrentValue  = 'Missing'
		}
		continue
	}

	$comparisons = @(
		@{ Name = 'PrincipalChanged'; Baseline = [string]$baseline.PrincipalUserId; Current = [string]$current.PrincipalUserId },
		@{ Name = 'RunLevelChanged'; Baseline = [string]$baseline.RunLevel; Current = [string]$current.RunLevel },
		@{ Name = 'TriggerCountChanged'; Baseline = [string]$baseline.TriggerCount; Current = [string]$current.TriggerCount },
		@{ Name = 'ActionCountChanged'; Baseline = [string]$baseline.ActionCount; Current = [string]$current.ActionCount },
		@{ Name = 'EnabledChanged'; Baseline = [string]$baseline.Enabled; Current = [string]$current.Enabled }
	)
	foreach ($comparison in $comparisons) {
		if ($comparison.Baseline -ne $comparison.Current) {
			$violations += [PSCustomObject]@{
				TaskPath      = [string]$baseline.TaskPath
				TaskName      = [string]$baseline.TaskName
				ViolationType = [string]$comparison.Name
				BaselineValue = [string]$comparison.Baseline
				CurrentValue  = [string]$comparison.Current
			}
		}
	}
}

if ($FailOnExtraTasks) {
	foreach ($key in $currentByKey.Keys) {
		if (-not $baselineByKey.ContainsKey($key)) {
			$current = $currentByKey[$key]
			$violations += [PSCustomObject]@{
				TaskPath      = [string]$current.TaskPath
				TaskName      = [string]$current.TaskName
				ViolationType = 'UnexpectedTask'
				BaselineValue = 'Missing'
				CurrentValue  = 'Present'
			}
		}
	}
}

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'assert-task-baseline'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	BaselineJson  = (Resolve-Path -LiteralPath $BaselineJson).Path
	Summary       = [PSCustomObject]@{
		BaselineTasks = $baselineRows.Count
		CurrentTasks  = $currentRows.Count
		Violations    = @($violations).Count
		Pass          = (@($violations).Count -eq 0)
	}
	Violations    = @($violations)
}

$result | ConvertTo-Json -Depth 8 | Set-Content -Path $OutputJson -Encoding UTF8
@($violations) | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

if (@($violations).Count -gt 0) {
	Write-Error "Task baseline assertion failed with $(@($violations).Count) violation(s). See $OutputJson."
}

Write-Host "Task baseline assertion passed. Results exported to $OutputJson and $OutputCsv" -ForegroundColor Green
