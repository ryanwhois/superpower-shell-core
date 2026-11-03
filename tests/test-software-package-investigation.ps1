<#
.SYNOPSIS
    Test software/package investigation tooling across Windows and Linux folders.
.DESCRIPTION
    Verifies new scripts exist and validates key safe-mode behavior on Windows.
#>
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$testsPassed = 0
$testsFailed = 0

Write-Host 'Running software/package investigation tests...' -ForegroundColor Cyan

$newWindowsScripts = @(
	"$repoRoot/windows/software/invest-installed-programs.ps1",
	"$repoRoot/windows/software/audit-package-upgrades.ps1",
	"$repoRoot/windows/software/plan-software-cleanup.ps1",
	"$repoRoot/windows/software/execute-software-cleanup.ps1"
)

$newLinuxScripts = @(
	"$repoRoot/linux/software/invest-installed-programs.sh",
	"$repoRoot/linux/software/audit-package-upgrades.sh",
	"$repoRoot/linux/software/plan-software-cleanup.sh",
	"$repoRoot/linux/software/execute-software-cleanup.sh"
)

foreach ($path in ($newWindowsScripts + $newLinuxScripts)) {
	if (Test-Path $path) {
		Write-Host "PASS exists: $path" -ForegroundColor Green
		$testsPassed++
	}
	else {
		Write-Host "FAIL missing: $path" -ForegroundColor Red
		$testsFailed++
	}
}

$inventoryJson = Join-Path $repoRoot 'test-windows-program-inventory.json'
$inventoryCsv = Join-Path $repoRoot 'test-windows-program-inventory.csv'
$upgradeJson = Join-Path $repoRoot 'test-windows-upgrades.json'
$upgradeCsv = Join-Path $repoRoot 'test-windows-upgrades.csv'
$planJson = Join-Path $repoRoot 'test-windows-cleanup-plan.json'
$planCsv = Join-Path $repoRoot 'test-windows-cleanup-plan.csv'

try {
	& "$repoRoot/windows/software/invest-installed-programs.ps1" -OutputJson $inventoryJson -OutputCsv $inventoryCsv | Out-Null
	& "$repoRoot/windows/software/audit-package-upgrades.ps1" -OutputJson $upgradeJson -OutputCsv $upgradeCsv | Out-Null
	& "$repoRoot/windows/software/plan-software-cleanup.ps1" -ProgramInventoryJson $inventoryJson -PackageAuditJson $upgradeJson -OutputPlanJson $planJson -OutputPlanCsv $planCsv | Out-Null

	if ((Test-Path $inventoryJson) -and (Test-Path $upgradeJson) -and (Test-Path $planJson)) {
		Write-Host 'PASS Windows scripts generated outputs' -ForegroundColor Green
		$testsPassed++
	}
	else {
		Write-Host 'FAIL Windows scripts missing output files' -ForegroundColor Red
		$testsFailed++
	}
}
catch {
	Write-Host "FAIL Windows script execution: $($_.Exception.Message)" -ForegroundColor Red
	$testsFailed++
}

try {
	& "$repoRoot/windows/software/execute-software-cleanup.ps1" -PlanJson $planJson -Execute -ConfirmToken 'WRONG_TOKEN' | Out-Null
	Write-Host 'FAIL expected guardrail did not block execution' -ForegroundColor Red
	$testsFailed++
}
catch {
	Write-Host 'PASS guardrail blocked execution without correct token' -ForegroundColor Green
	$testsPassed++
}

if (-not $IsWindows -and (Get-Command bash -ErrorAction SilentlyContinue)) {
	foreach ($linuxScript in $newLinuxScripts) {
		$linuxPath = $linuxScript -replace '\\', '/'
		& bash -n $linuxPath
		if ($LASTEXITCODE -ne 0) {
			throw "bash -n failed for $linuxScript"
		}
	}
	Write-Host 'PASS Linux scripts passed bash syntax check' -ForegroundColor Green
	$testsPassed++
}
else {
	Write-Host 'SKIP Linux syntax check: Windows host or bash unavailable' -ForegroundColor Yellow
}

Remove-Item -Path $inventoryJson, $inventoryCsv, $upgradeJson, $upgradeCsv, $planJson, $planCsv -ErrorAction SilentlyContinue

Write-Host "Tests passed: $testsPassed"
Write-Host "Tests failed: $testsFailed"

if ($testsFailed -gt 0) {
	exit 1
}
exit 0
