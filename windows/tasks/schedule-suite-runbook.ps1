<#
.SYNOPSIS
    Create or update a standardized Windows security runbook schedule.
.DESCRIPTION
    Defines a consistent scheduled-task runbook for suite and quick-triage
    execution using repository task scripts. Supports plan-only mode for
    change review before registration.
.PARAMETER TaskPrefix
    Prefix used for created task names.
.PARAMETER SuiteOutputDirectory
    Output directory used by scheduled suite runs.
.PARAMETER WeeklyTime
    Weekly suite run time (HH:mm).
.PARAMETER WeeklyDay
    Day of week for weekly suite runs.
.PARAMETER DailyTime
    Daily quick-triage run time (HH:mm).
.PARAMETER RunAsUser
    Account used for scheduled tasks (default: SYSTEM).
.PARAMETER RunElevated
    Run tasks with highest privileges.
.PARAMETER PlanOnly
    Do not register tasks; emit plan artifacts only.
.PARAMETER OutputJson
    Path for JSON findings output.
.PARAMETER OutputCsv
    Path for CSV findings output.
.EXAMPLE
    pwsh ./windows/tasks/schedule-suite-runbook.ps1 -TaskPrefix "SpsRunbook" -PlanOnly
#>
[CmdletBinding()]
param(
	[string]$TaskPrefix = 'SuperpowerShellWindowsSecurity',
	[string]$SuiteOutputDirectory = 'C:\ProgramData\Sps\WindowsSecuritySuite',
	[string]$WeeklyTime = '02:00',
	[ValidateSet('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday')]
	[string]$WeeklyDay = 'Sunday',
	[string]$DailyTime = '06:30',
	[string]$RunAsUser = 'SYSTEM',
	[bool]$RunElevated = $true,
	[switch]$PlanOnly,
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'schedule-suite-runbook/windows-suite-runbook-plan.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'schedule-suite-runbook/windows-suite-runbook-plan.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

function Get-PwshPath {
	# Resolve pwsh.exe deterministically so scheduled actions are stable.
	$command = Get-Command pwsh -ErrorAction SilentlyContinue
	if ($command) {
		return [string]$command.Source
	}

	$fallback = 'C:\Program Files\PowerShell\7\pwsh.exe'
	if (Test-Path -LiteralPath $fallback) {
		return $fallback
	}

	throw 'PowerShell 7 executable (pwsh.exe) was not found.'
}

function ConvertTo-WindowsCommandArgument {
	param([Parameter(Mandatory)][AllowEmptyString()][string]$Value)

	if ($Value -notmatch '[\s"]') {
		return $Value
	}
	$escaped = [regex]::Replace($Value, '(\\*)"', '$1$1\"')
	$escaped = [regex]::Replace($escaped, '(\\+)$', '$1$1')
	return '"' + $escaped + '"'
}

$suiteScript = Resolve-SpsToolCommand -Name 'run-windows-security-suite' -Category 'tasks'
$triageScript = Resolve-SpsToolCommand -Name 'run-windows-quick-triage' -Category 'tasks'
if (-not (Test-Path -LiteralPath $suiteScript)) {
	throw "Suite script not found: $suiteScript"
}
if (-not (Test-Path -LiteralPath $triageScript)) {
	throw "Quick triage script not found: $triageScript"
}

$pwshPath = if ($SpsPackagedMode) { $null } else { Get-PwshPath }
$suiteTaskName = "$TaskPrefix-WeeklySuite"
$triageTaskName = "$TaskPrefix-DailyQuickTriage"
$suiteReport = Join-Path $SuiteOutputDirectory 'windows-security-report.md'
$suiteArguments = "-OutputDirectory $(ConvertTo-WindowsCommandArgument $SuiteOutputDirectory) -ReportMarkdown $(ConvertTo-WindowsCommandArgument $suiteReport)"
$triageOutputDirectory = Join-Path $SuiteOutputDirectory 'quick-triage'
$triageArguments = "-OutputDirectory $(ConvertTo-WindowsCommandArgument $triageOutputDirectory)"
if (-not $SpsPackagedMode) {
	$suiteArguments = "-NoProfile -ExecutionPolicy Bypass -File $(ConvertTo-WindowsCommandArgument $suiteScript) $suiteArguments"
	$triageArguments = "-NoProfile -ExecutionPolicy Bypass -File $(ConvertTo-WindowsCommandArgument $triageScript) $triageArguments"
}

$plans = @(
	[PSCustomObject]@{
		TaskName    = $suiteTaskName
		ScriptPath  = $suiteScript
		Execute      = if ($SpsPackagedMode) { $suiteScript } else { $pwshPath }
		Arguments   = $suiteArguments
		TriggerType = 'Weekly'
		TriggerDay  = $WeeklyDay
		TriggerTime = $WeeklyTime
		RunAsUser   = $RunAsUser
		RunLevel    = if ($RunElevated) { 'Highest' } else { 'Limited' }
	},
	[PSCustomObject]@{
		TaskName    = $triageTaskName
		ScriptPath  = $triageScript
		Execute      = if ($SpsPackagedMode) { $triageScript } else { $pwshPath }
		Arguments   = $triageArguments
		TriggerType = 'Daily'
		TriggerDay  = ''
		TriggerTime = $DailyTime
		RunAsUser   = $RunAsUser
		RunLevel    = if ($RunElevated) { 'Highest' } else { 'Limited' }
	}
)

$rows = foreach ($plan in $plans) {
	$status = 'Planned'
	$message = 'Plan generated.'
	if (-not $PlanOnly) {
		try {
			$action = New-ScheduledTaskAction -Execute $plan.Execute -Argument $plan.Arguments
			$trigger = if ($plan.TriggerType -eq 'Weekly') {
				New-ScheduledTaskTrigger -Weekly -DaysOfWeek $plan.TriggerDay -At $plan.TriggerTime
			}
			else {
				New-ScheduledTaskTrigger -Daily -At $plan.TriggerTime
			}
			$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
			$principal = if ($RunElevated) {
				New-ScheduledTaskPrincipal -UserId $RunAsUser -RunLevel Highest
			}
			else {
				New-ScheduledTaskPrincipal -UserId $RunAsUser -RunLevel Limited
			}

			Register-ScheduledTask -TaskName $plan.TaskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null
			$status = 'CreatedOrUpdated'
			$message = 'Task registered successfully.'
		}
		catch {
			$status = 'Error'
			$message = $_.Exception.Message
		}
	}

	[PSCustomObject]@{
		TaskName    = $plan.TaskName
		ScriptPath  = $plan.ScriptPath
		Execute      = $plan.Execute
		TriggerType = $plan.TriggerType
		TriggerDay  = $plan.TriggerDay
		TriggerTime = $plan.TriggerTime
		RunAsUser   = $plan.RunAsUser
		RunLevel    = $plan.RunLevel
		PlanOnly    = [bool]$PlanOnly
		Status      = $status
		Message     = $message
	}
}

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'schedule-suite-runbook'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	PwshPath      = $pwshPath
	Summary       = [PSCustomObject]@{
		TasksPlanned     = @($rows).Count
		CreatedOrUpdated = @($rows | Where-Object Status -EQ 'CreatedOrUpdated').Count
		Errors           = @($rows | Where-Object Status -EQ 'Error').Count
		PlanOnly         = [bool]$PlanOnly
	}
	Tasks         = @($rows)
}

$result | ConvertTo-Json -Depth 8 | Set-Content -Path $OutputJson -Encoding UTF8
$rows | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

Write-Host "Suite runbook plan exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$rows | Format-Table -AutoSize TaskName, TriggerType, TriggerDay, TriggerTime, RunAsUser, RunLevel, Status
