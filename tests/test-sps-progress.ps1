<#
.SYNOPSIS
    Verifies task-backed Sps console progress behavior.
.DESCRIPTION
    Exercises determinate and indeterminate progress, state transitions, action
    output, current-session execution, validation, and failure propagation.
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$modulePath = Join-Path $PSScriptRoot '..\windows\cli\SuperpowerShell\SuperpowerShellConsole.psm1'
Import-Module $modulePath -Force
Initialize-SpsConsolePreference -AnimationEnabled $false -ColorEnabled $false

function Assert-SpsProgressCondition {
	param(
		[Parameter(Mandatory)][bool]$Condition,
		[Parameter(Mandatory)][string]$Message
	)

	if (-not $Condition) {
		throw $Message
	}
}

$progress = Start-SpsProgress -Activity 'Manual progress' -TotalProgress 8
Assert-SpsProgressCondition ($progress.State -eq 'Running') 'A new progress task was not running.'
Assert-SpsProgressCondition ($progress.PercentComplete -eq 0) 'A new determinate task did not start at zero percent.'

Update-SpsProgress -Progress $progress -CurrentProgress 2 -Status 'Second item'
Assert-SpsProgressCondition ($progress.CurrentProgress -eq 2) 'The current progress value was not updated.'
Assert-SpsProgressCondition ($progress.PercentComplete -eq 25) 'The progress percentage was calculated incorrectly.'
Assert-SpsProgressCondition ($progress.Status -eq 'Second item') 'The progress status was not updated.'

Update-SpsProgress -Progress $progress -CurrentProgress 20 -Status 'Clamped'
Assert-SpsProgressCondition ($progress.CurrentProgress -eq 8) 'Progress was not clamped to its total.'
Assert-SpsProgressCondition ($progress.PercentComplete -eq 100) 'Clamped progress did not reach 100 percent.'

Complete-SpsProgress -Progress $progress
Assert-SpsProgressCondition ($progress.State -eq 'Completed') 'The progress task did not complete.'
Assert-SpsProgressCondition ($null -ne $progress.CompletedAt) 'Completion time was not recorded.'

$updateAfterCompletionFailed = $false
try {
	Update-SpsProgress -Progress $progress -CurrentProgress 1
}
catch {
	$updateAfterCompletionFailed = $true
}
Assert-SpsProgressCondition $updateAfterCompletionFailed 'A completed task accepted another progress update.'

$script:progressActionReachedCallerState = $false
$result = Invoke-SpsProgressBar -Message 'Action progress' -TotalProgress 3 -Action {
	param($task)

	$script:progressActionReachedCallerState = $true
	1..3 | ForEach-Object {
		Update-SpsProgress -Progress $task -CurrentProgress $_ -Status "Item $_"
	}
	'first'
	'second'
}
Assert-SpsProgressCondition $script:progressActionReachedCallerState 'The action did not run in the current session state.'
Assert-SpsProgressCondition ($result.Count -eq 2) 'Multiple action output values were not preserved.'
Assert-SpsProgressCondition ($result[0] -eq 'first' -and $result[1] -eq 'second') 'Action output order changed.'

$spinnerResult = Invoke-SpsSpinner -Message 'Indeterminate task' -Action { 'spinner-result' }
Assert-SpsProgressCondition ($spinnerResult -eq 'spinner-result') 'The spinner wrapper did not preserve action output.'

$failureWasRethrown = $false
try {
	Invoke-SpsProgressBar -Message 'Expected failure' -Action { throw 'progress failure' }
}
catch {
	$failureWasRethrown = $_.Exception.Message -eq 'progress failure'
}
Assert-SpsProgressCondition $failureWasRethrown 'The progress helper did not rethrow the original task failure.'

Write-Output 'Sps progress checks passed.'
