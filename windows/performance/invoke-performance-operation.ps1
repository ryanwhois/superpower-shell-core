<#
.SYNOPSIS
    Preview or execute one guarded Windows performance operation.
.DESCRIPTION
    Resolves a structured action from a performance operation plan, validates
    that the current process still matches the sampled PID, name, start time,
    and executable path, and applies only a fixed allowlist of operations.
    Command strings from plan files are never evaluated.
.PARAMETER PlanJson
    JSON produced by new-performance-operation-plan.ps1.
.PARAMETER ActionId
    Exact action identifier to preview or execute.
.PARAMETER ConfirmationToken
    Required for execution. Must equal APPLY_PERFORMANCE_OPERATION.
.PARAMETER AllowStopProcess
    Additional explicit opt-in required for StopProcess actions.
.PARAMETER OutputJson
    Destination for the guarded operation result JSON.
.EXAMPLE
    pwsh ./windows/performance/invoke-performance-operation.ps1 -ActionId PERF-ACT-002 -WhatIf
.EXAMPLE
    pwsh ./windows/performance/invoke-performance-operation.ps1 -ActionId PERF-ACT-002 -ConfirmationToken APPLY_PERFORMANCE_OPERATION
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
	[string]$PlanJson = $null,

	[Parameter(Mandatory)][ValidatePattern('^PERF-ACT-\d{3}$')]
	[string]$ActionId,

	[string]$ConfirmationToken = '',

	[switch]$AllowStopProcess,

	[string]$OutputJson = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) { throw "Shared tool runtime not found: $toolRuntimePath" }
. (Resolve-Path -LiteralPath $toolRuntimePath)
# Resolve shared output locations after the runtime selects the repository or package root.
if (-not $PSBoundParameters.ContainsKey('PlanJson')) { $PlanJson = Resolve-SpsToolOutputPath -RelativePath 'new-performance-operation-plan/performance-operation-plan.json' }
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'invoke-performance-operation/performance-operation-result.json' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputJson)


if (-not (Test-Path -LiteralPath $PlanJson -PathType Leaf)) {
	throw "Performance operation plan not found: $PlanJson"
}

$plan = Get-Content -LiteralPath $PlanJson -Raw | ConvertFrom-Json
if ([string]$plan.SchemaVersion -ne '1.0' -or [string]$plan.Tool -ne 'new-performance-operation-plan') {
	throw 'Unsupported performance operation plan schema or producer.'
}

$matches = @($plan.Actions | Where-Object ActionId -EQ $ActionId)
if ($matches.Count -ne 1) {
	throw "Expected exactly one action named '$ActionId'; found $($matches.Count)."
}

$action = $matches[0]
if (-not [bool]$action.Executable) {
	throw "Action '$ActionId' is advisory and cannot be executed. Follow its recommendation manually."
}

$allowedOperations = @('SetPriorityBelowNormal', 'StopProcess')
if ($allowedOperations -notcontains [string]$action.OperationType) {
	throw "Operation type '$($action.OperationType)' is not allowlisted."
}

$protectedNames = @(
	'csrss', 'dwm', 'idle', 'lsass', 'memory compression', 'msmpeng',
	'registry', 'services', 'smss', 'system', 'wininit', 'winlogon'
)
$targetName = [string]$action.Target.ProcessName
if ($protectedNames -contains $targetName.ToLowerInvariant()) {
	throw "Protected process '$targetName' cannot be modified by this tool."
}

$targetPid = [int]$action.Target.ProcessId
if ($targetPid -in @(0, 4, $PID)) {
	throw "Process ID $targetPid cannot be targeted by this tool."
}

function Get-NormalizedPath {
	param([string]$Path)
	if ([string]::IsNullOrWhiteSpace($Path)) { return '' }
	try { return [IO.Path]::GetFullPath($Path).TrimEnd('\').ToLowerInvariant() }
	catch { return $Path.Trim().TrimEnd('\').ToLowerInvariant() }
}

function Resolve-ValidatedProcess {
	param([object]$Target)

	$process = Get-Process -Id ([int]$Target.ProcessId) -ErrorAction Stop
	if ([string]$process.ProcessName -ne [string]$Target.ProcessName) {
		throw "PID reuse or identity drift detected: expected '$($Target.ProcessName)', found '$($process.ProcessName)'."
	}

	$expectedStart = [DateTimeOffset]::Parse([string]$Target.StartTimeUtc).ToUniversalTime()
	$actualStart = [DateTimeOffset]($process.StartTime.ToUniversalTime())
	if ([math]::Abs(($actualStart - $expectedStart).TotalSeconds) -gt 1) {
		throw 'Process start time no longer matches the evidence. Collect a new plan before acting.'
	}

	$expectedPath = Get-NormalizedPath -Path ([string]$Target.Path)
	$actualPath = Get-NormalizedPath -Path ([string]$process.Path)
	if ($expectedPath -and $actualPath -ne $expectedPath) {
		throw 'Process executable path no longer matches the evidence. Collect a new plan before acting.'
	}

	return $process
}

$process = Resolve-ValidatedProcess -Target $action.Target
$targetDescription = '{0} (PID {1}, started {2})' -f $process.ProcessName, $process.Id, $process.StartTime.ToString('o')
$operationDescription = switch ([string]$action.OperationType) {
	'SetPriorityBelowNormal' { 'Set process priority to BelowNormal' }
	'StopProcess'            { 'Stop process' }
}

$preview = -not $PSCmdlet.ShouldProcess($targetDescription, $operationDescription)
if (-not $preview) {
	if ($ConfirmationToken -cne 'APPLY_PERFORMANCE_OPERATION') {
		throw 'Execution requires -ConfirmationToken APPLY_PERFORMANCE_OPERATION. Use -WhatIf to preview.'
	}

	if ([string]$action.OperationType -eq 'StopProcess' -and -not $AllowStopProcess) {
		throw 'StopProcess also requires -AllowStopProcess. Save application state and prefer normal application shutdown.'
	}

	switch ([string]$action.OperationType) {
		'SetPriorityBelowNormal' {
			$process.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::BelowNormal
		}
		'StopProcess' {
			Stop-Process -Id $process.Id -ErrorAction Stop
		}
	}
}

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'invoke-performance-operation'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	ActionId      = [string]$action.ActionId
	OperationType = [string]$action.OperationType
	Risk          = [string]$action.Risk
	Target        = $action.Target
	Result        = if ($preview) { 'Preview' } else { 'Applied' }
	Verification  = 'Collect a new evidence window under the same workload and compare system and process metrics.'
}

$result | ConvertTo-Json -Depth 6 | Set-Content -Path $OutputJson -Encoding UTF8
$result
