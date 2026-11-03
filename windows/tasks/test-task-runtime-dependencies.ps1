<#
.SYNOPSIS
    Validate runtime dependencies for scheduled tasks.
.DESCRIPTION
    Inspects scheduled task actions and validates executable availability, referenced
    script paths, and working-directory posture. Produces JSON/CSV artifacts for
    operational readiness checks before relying on scheduled automation.
.PARAMETER TaskNamePattern
    Wildcard task filter (default: *).
.PARAMETER IncludeDisabled
    Include disabled tasks in dependency checks.
.PARAMETER OutputJson
    Path for JSON findings output.
.PARAMETER OutputCsv
    Path for CSV findings output.
.EXAMPLE
    pwsh ./windows/tasks/test-task-runtime-dependencies.ps1 -TaskNamePattern "Sps*"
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'test-task-runtime-dependencies/windows-task-runtime-dependencies.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'test-task-runtime-dependencies/windows-task-runtime-dependencies.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

function Resolve-TaskScriptPath {
	# Parse script path from a scheduled-task action argument list when -File is used.
	param([string]$Arguments)

	if ([string]::IsNullOrWhiteSpace($Arguments)) {
		return $null
	}

	# Capture path from common patterns: -File "C:\path\script.ps1" or -File C:\path\script.ps1
	$match = [regex]::Match($Arguments, '(?i)-file\s+(?:"([^"]+)"|([^\s]+))')
	if (-not $match.Success) {
		return $null
	}

	if (-not [string]::IsNullOrWhiteSpace($match.Groups[1].Value)) {
		return $match.Groups[1].Value
	}

	return $match.Groups[2].Value
}

$tasks = @(Get-ScheduledTask -TaskName $TaskNamePattern -ErrorAction Stop)
if (-not $IncludeDisabled) {
	$tasks = @($tasks | Where-Object State -NE 'Disabled')
}

$findings = foreach ($task in $tasks) {
	foreach ($action in @($task.Actions)) {
		$executeRaw = [string]$action.Execute
		$executeExpanded = if ([string]::IsNullOrWhiteSpace($executeRaw)) { $null } else { [Environment]::ExpandEnvironmentVariables($executeRaw) }

		$executeExists = $false
		if (-not [string]::IsNullOrWhiteSpace($executeExpanded)) {
			if (Test-Path -LiteralPath $executeExpanded) {
				$executeExists = $true
			}
			elseif (Get-Command -Name $executeExpanded -ErrorAction SilentlyContinue) {
				$executeExists = $true
			}
		}

		$scriptPath = Resolve-TaskScriptPath -Arguments ([string]$action.Arguments)
		$scriptExists = if ([string]::IsNullOrWhiteSpace($scriptPath)) { $null } else { [bool](Test-Path -LiteralPath ([Environment]::ExpandEnvironmentVariables($scriptPath))) }

		$workingDir = [string]$action.WorkingDirectory
		$workingDirExists = if ([string]::IsNullOrWhiteSpace($workingDir)) { $null } else { [bool](Test-Path -LiteralPath ([Environment]::ExpandEnvironmentVariables($workingDir))) }

		$risk = 'Low'
		$recommendation = 'None'
		if (-not $executeExists) {
			$risk = 'High'
			$recommendation = 'FixMissingExecutablePath'
		}
		elseif ($null -ne $scriptExists -and -not $scriptExists) {
			$risk = 'High'
			$recommendation = 'FixMissingScriptPathOrArguments'
		}
		elseif ($null -ne $workingDirExists -and -not $workingDirExists) {
			$risk = 'Medium'
			$recommendation = 'FixMissingWorkingDirectory'
		}

		[PSCustomObject]@{
			TaskPath               = [string]$task.TaskPath
			TaskName               = [string]$task.TaskName
			State                  = [string]$task.State
			Execute                = $executeRaw
			ExecuteResolved        = $executeExpanded
			ExecuteExists          = $executeExists
			Arguments              = [string]$action.Arguments
			ScriptPath             = $scriptPath
			ScriptExists           = $scriptExists
			WorkingDirectory       = $workingDir
			WorkingDirectoryExists = $workingDirExists
			Risk                   = $risk
			Recommendation         = $recommendation
		}
	}
}

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'test-task-runtime-dependencies'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Filters       = [PSCustomObject]@{
		TaskNamePattern = $TaskNamePattern
		IncludeDisabled = [bool]$IncludeDisabled
	}
	Summary       = [PSCustomObject]@{
		ActionsChecked = @($findings).Count
		HighRisk       = @($findings | Where-Object Risk -EQ 'High').Count
		MediumRisk     = @($findings | Where-Object Risk -EQ 'Medium').Count
	}
	Findings      = @($findings)
}

$result | ConvertTo-Json -Depth 8 | Set-Content -Path $OutputJson -Encoding UTF8
$findings | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

Write-Host "Task runtime dependency results exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$findings | Sort-Object Risk, TaskPath, TaskName | Format-Table -AutoSize TaskPath, TaskName, ExecuteExists, ScriptExists, WorkingDirectoryExists, Risk, Recommendation
