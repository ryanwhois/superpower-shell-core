<#
.SYNOPSIS
    Compare two scheduled-task inventory CSV snapshots for drift.
.DESCRIPTION
    Compares baseline and current snapshots from export-scheduled-task-inventory.ps1
    and reports task additions/removals plus state and principal drift.
.PARAMETER BaselineCsv
    Path to baseline scheduled-task inventory CSV.
.PARAMETER CurrentCsv
    Path to current scheduled-task inventory CSV.
.PARAMETER OutputJson
    Path for JSON findings output.
.PARAMETER OutputCsv
    Path for CSV findings output.
.EXAMPLE
    pwsh ./windows/tasks/compare-scheduled-task-inventory.ps1 -BaselineCsv tasks-day1.csv -CurrentCsv tasks-day2.csv
#>
[CmdletBinding()]
param(
	[Parameter(Mandatory)]
	[string]$BaselineCsv,
	[Parameter(Mandatory)]
	[string]$CurrentCsv,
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'compare-scheduled-task-inventory/windows-scheduled-task-inventory-drift.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'compare-scheduled-task-inventory/windows-scheduled-task-inventory-drift.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

if (-not (Test-Path -LiteralPath $BaselineCsv)) {
	throw "Baseline CSV not found: $BaselineCsv"
}
if (-not (Test-Path -LiteralPath $CurrentCsv)) {
	throw "Current CSV not found: $CurrentCsv"
}

function Get-TaskKey {
	param([object]$Row)
	return ('{0}|{1}' -f [string]$Row.TaskPath, [string]$Row.TaskName)
}

$baseline = @(Import-Csv -LiteralPath $BaselineCsv)
$current = @(Import-Csv -LiteralPath $CurrentCsv)

$baselineByKey = @{}
foreach ($row in $baseline) {
	$baselineByKey[(Get-TaskKey -Row $row)] = $row
}
$currentByKey = @{}
foreach ($row in $current) {
	$currentByKey[(Get-TaskKey -Row $row)] = $row
}

$allKeys = @($baselineByKey.Keys + $currentByKey.Keys | Sort-Object -Unique)
$findings = foreach ($key in $allKeys) {
	$oldRow = $baselineByKey[$key]
	$newRow = $currentByKey[$key]
	$taskPath, $taskName = $key -split '\|', 2

	if ($null -eq $oldRow) {
		[PSCustomObject]@{
			TaskPath          = $taskPath
			TaskName          = $taskName
			DriftType         = 'Added'
			BaselineState     = $null
			CurrentState      = [string]$newRow.State
			BaselinePrincipal = $null
			CurrentPrincipal  = [string]$newRow.PrincipalUserId
		}
		continue
	}

	if ($null -eq $newRow) {
		[PSCustomObject]@{
			TaskPath          = $taskPath
			TaskName          = $taskName
			DriftType         = 'Removed'
			BaselineState     = [string]$oldRow.State
			CurrentState      = $null
			BaselinePrincipal = [string]$oldRow.PrincipalUserId
			CurrentPrincipal  = $null
		}
		continue
	}

	if ([string]$oldRow.State -ne [string]$newRow.State) {
		[PSCustomObject]@{
			TaskPath          = $taskPath
			TaskName          = $taskName
			DriftType         = 'StateChanged'
			BaselineState     = [string]$oldRow.State
			CurrentState      = [string]$newRow.State
			BaselinePrincipal = [string]$oldRow.PrincipalUserId
			CurrentPrincipal  = [string]$newRow.PrincipalUserId
		}
	}

	if ([string]$oldRow.PrincipalUserId -ne [string]$newRow.PrincipalUserId) {
		[PSCustomObject]@{
			TaskPath          = $taskPath
			TaskName          = $taskName
			DriftType         = 'PrincipalChanged'
			BaselineState     = [string]$oldRow.State
			CurrentState      = [string]$newRow.State
			BaselinePrincipal = [string]$oldRow.PrincipalUserId
			CurrentPrincipal  = [string]$newRow.PrincipalUserId
		}
	}
}

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'compare-scheduled-task-inventory'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	BaselineCsv   = (Resolve-Path -LiteralPath $BaselineCsv).Path
	CurrentCsv    = (Resolve-Path -LiteralPath $CurrentCsv).Path
	Summary       = [PSCustomObject]@{
		BaselineTasks    = $baseline.Count
		CurrentTasks     = $current.Count
		DriftEvents      = @($findings).Count
		Added            = @($findings | Where-Object DriftType -EQ 'Added').Count
		Removed          = @($findings | Where-Object DriftType -EQ 'Removed').Count
		StateChanged     = @($findings | Where-Object DriftType -EQ 'StateChanged').Count
		PrincipalChanged = @($findings | Where-Object DriftType -EQ 'PrincipalChanged').Count
	}
	Findings      = @($findings)
}

$result | ConvertTo-Json -Depth 8 | Set-Content -Path $OutputJson -Encoding UTF8
@($findings) | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

Write-Host "Scheduled task inventory drift exported to $OutputJson and $OutputCsv" -ForegroundColor Green
@($findings) | Sort-Object DriftType, TaskPath, TaskName | Format-Table -AutoSize TaskPath, TaskName, DriftType, BaselineState, CurrentState, BaselinePrincipal, CurrentPrincipal
