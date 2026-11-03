<#
.SYNOPSIS
    Validate Linux security toolkit scripts and documentation.
.DESCRIPTION
    Checks required Linux toolkit files, Bash syntax, and security documentation
    coverage from a Windows-hosted PowerShell test runner.
#>
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$files = @(
	'linux/utils/common.sh',
	'linux/utils/check-tool-prereqs.sh',
	'linux/utils/collect-host-facts.sh',
	'linux/software/invest-installed-programs.sh',
	'linux/software/audit-package-upgrades.sh',
	'linux/software/plan-software-cleanup.sh',
	'linux/software/execute-software-cleanup.sh',
	'linux/software/audit-third-party-repos.sh',
	'linux/software/snapshot-package-state.sh',
	'linux/system/system-security-baseline.sh',
	'linux/system/audit-systemd-units.sh',
	'linux/system/audit-scheduled-activity.sh',
	'linux/network/smoke-wsl-network.sh',
	'linux/network/network-triage.sh',
	'linux/network/audit-dns-resolver.sh',
	'linux/network/snapshot-socket-exposure.sh',
	'linux/detection/process-ioc-scan.sh',
	'linux/detection/scan-recent-executables.sh',
	'linux/detection/hunt-network-anomalies.sh',
	'linux/hardening/audit-ssh-exposure.sh',
	'linux/hardening/audit-sudoers-posture.sh',
	'linux/hardening/audit-filesystem-permissions.sh',
	'linux/forensics/persistence-audit.sh',
	'linux/forensics/collect-incident-bundle.sh',
	'linux/forensics/build-timeline-seed.sh',
	'linux/recon/authorized-surface-map.sh',
	'linux/recon/authorized-dns-enum.sh',
	'linux/recon/authorized-http-fingerprint.sh',
	'linux/recon/authorized-tls-review.sh',
	'linux/kali/bootstrap-kali-toolkit.sh',
	'linux/kali/toolkit-self-check.sh',
	'linux/kali/list-package-profiles.sh',
	'linux/kali/Dockerfile',
	'linux/tasks/run-linux-security-suite.sh',
	'linux/tasks/generate-linux-security-report.sh',
	'linux/tasks/run-linux-quick-triage.sh',
	'docs/linux-security-toolkit.md',
	'docs/kali-container-quickstart.md',
	'docs/linux-security-summary.md'
)

$missing = @()
foreach ($relativePath in $files) {
	$fullPath = Join-Path $repoRoot $relativePath
	if (-not (Test-Path $fullPath)) {
		$missing += $relativePath
	}
}

if ($missing.Count -gt 0) {
	throw "Missing expected Linux toolkit files: $($missing -join ', ')"
}

$shellScripts = $files | Where-Object { $_ -like '*.sh' }
$reportlessScripts = @(
	'linux/utils/common.sh',
	'linux/network/smoke-wsl-network.sh'
)

foreach ($relativePath in $shellScripts) {
	$fullPath = Join-Path $repoRoot $relativePath
	$content = Get-Content -LiteralPath $fullPath -Raw

	if ($content -notmatch '^#!/usr/bin/env bash') {
		throw "Missing bash shebang: $relativePath"
	}

	if ($content -notmatch 'set -euo pipefail') {
		throw "Missing strict mode: $relativePath"
	}

	if ($content -notmatch '(?m)^#') {
		throw "Missing file comment: $relativePath"
	}

	if ($relativePath -notin $reportlessScripts -and $content -notmatch 'schemaVersion' -and $content -notmatch 'lin_report_header') {
		throw "Missing report structure marker: $relativePath"
	}
}

$suiteRunner = Get-Content -LiteralPath (Join-Path $repoRoot 'linux/tasks/run-linux-security-suite.sh') -Raw
foreach ($requiredEntry in @(
		'check-tool-prereqs.sh',
		'collect-host-facts.sh',
		'plan-software-cleanup.sh',
		'audit-systemd-units.sh',
		'audit-dns-resolver.sh',
		'snapshot-socket-exposure.sh',
		'audit-filesystem-permissions.sh',
		'build-timeline-seed.sh',
		'toolkit-self-check.sh',
		'list-package-profiles.sh',
		'generate-linux-security-report.sh'
	)) {
	if ($suiteRunner -notmatch [regex]::Escape($requiredEntry)) {
		throw "Suite runner does not reference expected entry point: $requiredEntry"
	}
}

$quickTriageRunner = Get-Content -LiteralPath (Join-Path $repoRoot 'linux/tasks/run-linux-quick-triage.sh') -Raw
foreach ($requiredEntry in @(
		'check-tool-prereqs.sh',
		'collect-host-facts.sh',
		'snapshot-package-state.sh',
		'system-security-baseline.sh',
		'network-triage.sh',
		'scan-recent-executables.sh',
		'persistence-audit.sh'
	)) {
	if ($quickTriageRunner -notmatch [regex]::Escape($requiredEntry)) {
		throw "Quick triage runner does not reference expected entry point: $requiredEntry"
	}
}

$dockerfile = Get-Content -LiteralPath (Join-Path $repoRoot 'linux/kali/Dockerfile') -Raw
if ($dockerfile -notmatch 'kalilinux/kali-rolling') {
	throw 'Kali Dockerfile does not use the expected base image.'
}

$readme = Get-Content -LiteralPath (Join-Path $repoRoot 'README.md') -Raw
foreach ($requiredReadmeEntry in @('run-linux-security-suite', 'run-linux-quick-triage', 'generate-linux-security-report', 'bootstrap-kali-toolkit', 'authorized-surface-map')) {
	if ($readme -notmatch [regex]::Escape($requiredReadmeEntry)) {
		throw "README.md does not mention expected Linux toolkit entry point: $requiredReadmeEntry"
	}
}

$toolkitDoc = Get-Content -LiteralPath (Join-Path $repoRoot 'docs/linux-security-toolkit.md') -Raw
foreach ($requiredDocEntry in @('audit-third-party-repos', 'audit-systemd-units', 'snapshot-socket-exposure', 'audit-filesystem-permissions', 'authorized-tls-review', 'toolkit-self-check')) {
	if ($toolkitDoc -notmatch [regex]::Escape($requiredDocEntry)) {
		throw "docs/linux-security-toolkit.md is missing expected script reference: $requiredDocEntry"
	}
}

Write-Host 'Linux security toolkit static checks passed. Bash runtime validation is intentionally skipped in this Windows sandbox.' -ForegroundColor Green
