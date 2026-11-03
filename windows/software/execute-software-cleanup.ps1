<#
.SYNOPSIS
    Execute approved remediation actions from a Windows software cleanup plan.
.DESCRIPTION
    Applies selected plan actions with strong safety guardrails. Default behavior
    is dry-run. Execution requires a confirmation token.
.PARAMETER PlanJson
    Path to plan JSON produced by plan-software-cleanup.ps1.
.PARAMETER ActionIds
    Optional list of action IDs to execute. If omitted, all non-review actions are targeted.
.PARAMETER Execute
    Switch that enables real execution. Without this switch, actions are simulated.
.PARAMETER ConfirmToken
    Required token when Execute is used. Must match I_UNDERSTAND_THE_RISK.
.PARAMETER AllowRegistryChanges
    Permit RemoveRegistryEntry actions.
.EXAMPLE
    .\windows\software\execute-software-cleanup.ps1 -PlanJson windows-software-cleanup-plan.json
.EXAMPLE
    .\windows\software\execute-software-cleanup.ps1 -PlanJson windows-software-cleanup-plan.json -ActionIds WIN-ACT-10 -Execute -ConfirmToken I_UNDERSTAND_THE_RISK
#>
param(
	[string]$PlanJson = $null,
	[string[]]$ActionIds,
	[switch]$Execute,
	[string]$ConfirmToken,
	[switch]$AllowRegistryChanges
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('PlanJson')) { $PlanJson = Resolve-SpsToolOutputPath -RelativePath 'plan-software-cleanup/windows-software-cleanup-plan.json' }
Initialize-SpsTool -ScriptPath $PSCommandPath

if (-not (Test-Path $PlanJson)) {
	throw "Plan file not found: $PlanJson"
}

if ($Execute -and $ConfirmToken -ne 'I_UNDERSTAND_THE_RISK') {
	throw 'Execution blocked: -ConfirmToken I_UNDERSTAND_THE_RISK is required.'
}

$plan = Get-Content -Path $PlanJson -Raw | ConvertFrom-Json
$actions = @($plan.Actions)
if ($ActionIds -and $ActionIds.Count -gt 0) {
	$actions = $actions | Where-Object { $ActionIds -contains $_.ActionId }
}
else {
	$actions = $actions | Where-Object { -not $_.RequiresReview }
}

$results = @()
foreach ($action in $actions) {
	$status = 'Simulated'
	$message = 'Dry-run mode; no changes applied.'

	if ($Execute) {
		try {
			switch ($action.ActionType) {
				'WingetUpgrade' {
					if ($action.CommandPreview -match "--id '([^']+)'") {
						$pkgId = $matches[1]
						& winget upgrade --id $pkgId --accept-source-agreements --accept-package-agreements --disable-interactivity | Out-Null
						if ($LASTEXITCODE -ne 0) { throw "winget failed for $pkgId with exit code $LASTEXITCODE." }
						$status = 'Success'
						$message = "Upgraded package $pkgId"
					}
					else {
						throw 'Unable to parse package id from command preview.'
					}
				}
				'RemoveRegistryEntry' {
					if (-not $AllowRegistryChanges) {
						throw 'Registry cleanup blocked. Re-run with -AllowRegistryChanges if approved.'
					}
					if ($action.CommandPreview -match "-Path '([^']+)'") {
						$path = $matches[1]
						if (Test-Path $path) {
							Remove-Item -Path $path -Recurse -Force
							$status = 'Success'
							$message = "Removed registry path $path"
						}
						else {
							$status = 'Skipped'
							$message = "Registry path not found: $path"
						}
					}
					else {
						throw 'Unable to parse registry path from command preview.'
					}
				}
				default {
					$status = 'Skipped'
					$message = "Unsupported action type for execution: $($action.ActionType)"
				}
			}
		}
		catch {
			$status = 'Failed'
			$message = $_.Exception.Message
		}
	}

	$results += [PSCustomObject]@{
		ActionId   = $action.ActionId
		Name       = $action.Name
		ActionType = $action.ActionType
		Risk       = $action.Risk
		Status     = $status
		Message    = $message
	}
}

$results | Format-Table -AutoSize
$resultsPath = [System.IO.Path]::ChangeExtension($PlanJson, '.execution-results.json')
$results | ConvertTo-Json -Depth 4 | Set-Content -Path $resultsPath -Encoding UTF8
Write-Host "Execution report written to $resultsPath" -ForegroundColor Green
if (@($results | Where-Object Status -eq 'Failed').Count -gt 0) {
	throw "One or more cleanup actions failed. Inspect $resultsPath."
}
