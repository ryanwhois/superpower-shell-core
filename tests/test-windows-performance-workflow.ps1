<#
.SYNOPSIS
    Static and parser validation for the Windows performance workflow.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repositoryRoot = Split-Path -Parent $PSScriptRoot
$scripts = @(
	'windows/performance/collect-performance-evidence.ps1',
	'windows/performance/new-performance-operation-plan.ps1',
	'windows/performance/invoke-performance-operation.ps1',
	'windows/performance/compare-performance-evidence.ps1'
)

$failures = [System.Collections.Generic.List[string]]::new()
foreach ($relativePath in $scripts) {
	$path = Join-Path $repositoryRoot $relativePath
	if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
		$failures.Add("Missing script: $relativePath")
		continue
	}

	$tokens = $null
	$parseErrors = $null
	[void][System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$parseErrors)
	foreach ($parseError in @($parseErrors)) {
		$failures.Add("$relativePath parser error: $($parseError.Message)")
	}

	$content = Get-Content -LiteralPath $path -Raw
	if ($content -notmatch 'Initialize-SpsTool') {
		$failures.Add("$relativePath does not initialize the shared runtime")
	}
}

$executor = Get-Content -LiteralPath (Join-Path $repositoryRoot 'windows/performance/invoke-performance-operation.ps1') -Raw
foreach ($marker in 'SupportsShouldProcess', 'APPLY_PERFORMANCE_OPERATION', 'AllowStopProcess', 'StartTimeUtc', 'allowedOperations') {
	if ($executor -notmatch [regex]::Escape($marker)) {
		$failures.Add("Executor is missing safety marker: $marker")
	}
}

$planner = Get-Content -LiteralPath (Join-Path $repositoryRoot 'windows/performance/new-performance-operation-plan.ps1') -Raw
if ($planner -match 'Invoke-Expression|\biex\b') {
	$failures.Add('Planner must not evaluate generated command strings')
}

if ($failures.Count -gt 0) {
	throw ($failures -join [Environment]::NewLine)
}

Write-Host 'Windows performance workflow validation passed.' -ForegroundColor Green
