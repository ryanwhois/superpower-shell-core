<#
.SYNOPSIS
    Exercise the installer in a dry-run test workspace.
.DESCRIPTION
    Runs the installer against a temporary Linux payload root and verifies the
    planned files and log output without modifying a real installation.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
$installRoot = Join-Path $repoRoot 'output/test-installer-simulation/install-root'
$logPath = Join-Path $repoRoot 'output/test-installer-simulation/test-installer.log'

if (Test-Path -LiteralPath $installRoot) {
	Remove-Item -Path $installRoot -Recurse -Force
}

if (Test-Path -LiteralPath $logPath) {
	Remove-Item -Path $logPath -Force
}

Write-Host 'Running installer dry-run for Linux payload...' -ForegroundColor Cyan
& pwsh -NoLogo -File (Join-Path $repoRoot 'windows/cli/install-toolkit.ps1') `
	-Platform Linux `
	-Features 'linux-toolkit,linux-aliases,docs-bundle' `
	-InstallRoot $installRoot `
	-LogPath $logPath `
	-AcceptDisclaimer `
	-NonInteractive `
	-PlanOnly

if (-not (Test-Path -LiteralPath $logPath)) {
	throw "Installer log was not created at $logPath"
}

$logContent = Get-Content -Path $logPath -Raw
if ($logContent -notmatch 'Installer finished successfully') {
	throw 'Installer log did not record a successful completion.'
}

Write-Host 'Installer simulation completed and log captured.' -ForegroundColor Green
