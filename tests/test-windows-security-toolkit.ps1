<#
.SYNOPSIS
Static coverage test for the Windows security toolkit assets.

.DESCRIPTION
Verifies that the expected Windows security scripts and companion documentation exist,
retain required structural markers, and continue to expose the documented export and
reporting pathways used by the toolkit.
#>
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot

# Required Toolkit Surface
# Keep this inventory explicit so a rename or removal fails with the exact
# missing repository-relative path.
$requiredFiles = @(
	'windows/system/collect-host-facts.ps1',
	'windows/system/audit-startup-persistence.ps1',
	'windows/system/scan-recent-executables.ps1',
	'windows/system/hunt-network-anomalies.ps1',
	'windows/system/system-security-baseline.ps1',
	'windows/system/audit-service-startup-posture.ps1',
	'windows/hardening/audit-filesystem-permissions.ps1',
	'windows/hardening/audit-privilege-assignment-posture.ps1',
	'windows/hardening/audit-remote-management-exposure.ps1',
	'windows/software/invest-installed-programs.ps1',
	'windows/software/audit-package-upgrades.ps1',
	'windows/software/audit-package-sources.ps1',
	'windows/software/plan-software-cleanup.ps1',
	'windows/network/test-dns.ps1',
	'windows/network/audit-dns-client.ps1',
	'windows/network/snapshot-socket-exposure.ps1',
	'windows/firewall/manage-windows-firewall.ps1',
	'windows/firewall/audit-firewall-profile.ps1',
	'windows/events/monitor-event-logs.ps1',
	'windows/events/audit-logon-failures.ps1',
	'windows/utils/system-health-check.ps1',
	'windows/utils/parse-windows-eventlog.ps1',
	'windows/utils/collect-incident-bundle.ps1',
	'windows/tasks/run-windows-security-suite.ps1',
	'windows/tasks/run-windows-quick-triage.ps1',
	'windows/tasks/generate-windows-security-report.ps1',
	'windows/recon/authorized-surface-map.ps1',
	'windows/recon/authorized-http-fingerprint.ps1',
	'windows/recon/authorized-dns-enum.ps1',
	'windows/recon/authorized-tls-review.ps1',
	'docs/windows-security-toolkit.md',
	'docs/cross-platform-toolbox.md'
)

foreach ($relativePath in $requiredFiles) {
	$fullPath = Join-Path $repoRoot $relativePath
	if (-not (Test-Path $fullPath)) {
		throw "Missing expected Windows integration file: $relativePath"
	}
}

# Script Structure Validation
# These checks protect the minimum discoverability contract shared by scripts
# that are invoked directly or through the suite runners.
$structuredScripts = @(
	'windows/system/collect-host-facts.ps1',
	'windows/system/audit-startup-persistence.ps1',
	'windows/system/scan-recent-executables.ps1',
	'windows/system/hunt-network-anomalies.ps1',
	'windows/system/system-security-baseline.ps1',
	'windows/system/audit-service-startup-posture.ps1',
	'windows/hardening/audit-filesystem-permissions.ps1',
	'windows/hardening/audit-privilege-assignment-posture.ps1',
	'windows/hardening/audit-remote-management-exposure.ps1',
	'windows/software/invest-installed-programs.ps1',
	'windows/software/audit-package-upgrades.ps1',
	'windows/software/audit-package-sources.ps1',
	'windows/software/plan-software-cleanup.ps1',
	'windows/network/audit-dns-client.ps1',
	'windows/network/snapshot-socket-exposure.ps1',
	'windows/firewall/audit-firewall-profile.ps1',
	'windows/events/audit-logon-failures.ps1',
	'windows/utils/collect-incident-bundle.ps1',
	'windows/tasks/run-windows-security-suite.ps1',
	'windows/tasks/run-windows-quick-triage.ps1',
	'windows/recon/authorized-surface-map.ps1',
	'windows/recon/authorized-http-fingerprint.ps1',
	'windows/recon/authorized-dns-enum.ps1',
	'windows/recon/authorized-tls-review.ps1',
	'windows/tasks/generate-windows-security-report.ps1'
)

foreach ($relativePath in $structuredScripts) {
	$content = Get-Content -LiteralPath (Join-Path $repoRoot $relativePath) -Raw

	if ($content -notmatch '(?s)^\s*<#') {
		throw "Missing file header comment: $relativePath"
	}

	if ($content -notmatch '(?m)^\s*param\s*\(') {
		throw "Missing param block: $relativePath"
	}
}

# Artifact Schema Validation
# Schema markers are intentionally checked statically so this suite can run on
# hosts that do not provide every Windows cmdlet used by the target scripts.
$schemaScripts = @(
	'windows/system/collect-host-facts.ps1',
	'windows/system/audit-startup-persistence.ps1',
	'windows/system/scan-recent-executables.ps1',
	'windows/system/hunt-network-anomalies.ps1',
	'windows/system/system-security-baseline.ps1',
	'windows/system/audit-service-startup-posture.ps1',
	'windows/hardening/audit-filesystem-permissions.ps1',
	'windows/hardening/audit-privilege-assignment-posture.ps1',
	'windows/hardening/audit-remote-management-exposure.ps1',
	'windows/software/invest-installed-programs.ps1',
	'windows/software/audit-package-upgrades.ps1',
	'windows/software/audit-package-sources.ps1',
	'windows/software/plan-software-cleanup.ps1',
	'windows/network/audit-dns-client.ps1',
	'windows/network/snapshot-socket-exposure.ps1',
	'windows/firewall/audit-firewall-profile.ps1',
	'windows/events/audit-logon-failures.ps1',
	'windows/utils/collect-incident-bundle.ps1',
	'windows/tasks/run-windows-security-suite.ps1',
	'windows/tasks/run-windows-quick-triage.ps1',
	'windows/recon/authorized-surface-map.ps1',
	'windows/recon/authorized-http-fingerprint.ps1',
	'windows/recon/authorized-dns-enum.ps1',
	'windows/recon/authorized-tls-review.ps1',
	'windows/tasks/generate-windows-security-report.ps1'
)

foreach ($relativePath in $schemaScripts) {
	$content = Get-Content -LiteralPath (Join-Path $repoRoot $relativePath) -Raw

	foreach ($marker in @('SchemaVersion', 'ConvertTo-Json')) {
		if ($content -notmatch [regex]::Escape($marker)) {
			throw "Missing expected structural marker '$marker' in $relativePath"
		}
	}
}

# CSV Export Validation
# Preserve a tabular handoff path alongside JSON for operator inspection and
# downstream tools that do not consume the structured report schema.
$exportScripts = @(
	'windows/system/collect-host-facts.ps1',
	'windows/system/audit-startup-persistence.ps1',
	'windows/system/scan-recent-executables.ps1',
	'windows/system/hunt-network-anomalies.ps1',
	'windows/system/system-security-baseline.ps1',
	'windows/system/audit-service-startup-posture.ps1',
	'windows/hardening/audit-filesystem-permissions.ps1',
	'windows/hardening/audit-privilege-assignment-posture.ps1',
	'windows/hardening/audit-remote-management-exposure.ps1',
	'windows/software/invest-installed-programs.ps1',
	'windows/software/audit-package-upgrades.ps1',
	'windows/software/audit-package-sources.ps1',
	'windows/software/plan-software-cleanup.ps1',
	'windows/network/test-dns.ps1',
	'windows/network/audit-dns-client.ps1',
	'windows/network/snapshot-socket-exposure.ps1',
	'windows/firewall/audit-firewall-profile.ps1',
	'windows/events/audit-logon-failures.ps1',
	'windows/utils/system-health-check.ps1',
	'windows/utils/parse-windows-eventlog.ps1',
	'windows/utils/collect-incident-bundle.ps1',
	'windows/tasks/run-windows-security-suite.ps1',
	'windows/tasks/run-windows-quick-triage.ps1',
	'windows/recon/authorized-surface-map.ps1',
	'windows/recon/authorized-http-fingerprint.ps1',
	'windows/recon/authorized-dns-enum.ps1',
	'windows/recon/authorized-tls-review.ps1',
	'windows/tasks/generate-windows-security-report.ps1'
)

foreach ($relativePath in $exportScripts) {
	$content = Get-Content -LiteralPath (Join-Path $repoRoot $relativePath) -Raw
	if ($content -notmatch 'Export-Csv|Write-StructuredCsv|Write-CsvArtifact') {
		throw "Missing CSV export pathway in $relativePath"
	}
}

# Marker checks catch accidental script rewrites that drop core commands or report wiring.
$utilityMarkers = @{
	'windows/utils/system-health-check.ps1'              = @('Test-CpuHealth', 'Test-NetworkHealth', 'Export-Csv')
	'windows/utils/parse-windows-eventlog.ps1'           = @('Get-WinEvent', 'Export-Csv')
	'windows/events/monitor-event-logs.ps1'              = @('Get-WinEvent', 'ValidateSet')
	'windows/network/test-dns.ps1'                       = @('Resolve-DnsName', 'Export-Csv')
	'windows/network/scan-open-ports.ps1'                = @('Test-Port', 'Export-Csv')
	'windows/network/audit-dns-client.ps1'               = @('Get-DnsClient', 'Get-DnsClientServerAddress', 'Export-Csv')
	'windows/network/snapshot-socket-exposure.ps1'       = @('Get-NetTCPConnection', 'Get-NetUDPEndpoint', 'Export-Csv')
	'windows/firewall/manage-windows-firewall.ps1'       = @('Get-NetFirewallRule', 'New-NetFirewallRule')
	'windows/firewall/audit-firewall-profile.ps1'        = @('Get-NetFirewallProfile', 'Export-Csv')
	'windows/software/audit-package-sources.ps1'         = @('winget', 'choco', 'scoop', 'Get-AppxPackage', 'Export-Csv')
	'windows/recon/authorized-surface-map.ps1'           = @('Resolve-DnsName', 'Invoke-WebRequest', 'Test-NetConnection', 'AcknowledgeAuthorizedUse', 'Export-Csv')
	'windows/recon/authorized-http-fingerprint.ps1'      = @('Invoke-WebRequest', 'Get-HtmlTitle', 'Export-Csv')
	'windows/recon/authorized-dns-enum.ps1'              = @('Resolve-DnsName', 'AUTHORIZED_LAB_USE', 'Export-Csv')
	'windows/recon/authorized-tls-review.ps1'            = @('SslStream', 'X509Certificate2', 'Export-Csv')
	'windows/tasks/run-windows-security-suite.ps1'       = @('collect-host-facts', 'audit-startup-persistence', 'scan-recent-executables', 'hunt-network-anomalies', 'system-security-baseline', 'audit-service-startup-posture', 'audit-filesystem-permissions', 'audit-privilege-assignment-posture', 'audit-remote-management-exposure', 'audit-dns-client', 'snapshot-socket-exposure', 'audit-firewall-profile', 'invest-installed-programs', 'audit-package-sources', 'plan-software-cleanup', 'audit-logon-failures', 'collect-incident-bundle', 'generate-windows-security-report')
	'windows/tasks/run-windows-quick-triage.ps1'         = @('collect-host-facts', 'audit-startup-persistence', 'scan-recent-executables', 'hunt-network-anomalies', 'snapshot-socket-exposure', 'audit-dns-client', 'Export-Csv', 'ConvertTo-Json')
	'windows/tasks/generate-windows-security-report.ps1' = @('ConvertTo-MarkdownTable', 'audit-logon-failures', 'collect-incident-bundle', 'windows-security-suite.json', 'Export-Csv', 'ConvertTo-Json')
}

foreach ($entry in $utilityMarkers.GetEnumerator()) {
	$relativePath = $entry.Key
	$content = Get-Content -LiteralPath (Join-Path $repoRoot $relativePath) -Raw

	foreach ($marker in $entry.Value) {
		if ($content -notmatch [regex]::Escape($marker)) {
			throw "Missing expected structural marker '$marker' in $relativePath"
		}
	}
}

# The top-level README should continue to advertise the Windows and Linux entry points.
$readme = Get-Content -LiteralPath (Join-Path $repoRoot 'README.md') -Raw
foreach ($requiredReadmeEntry in @('cross-platform-toolbox', 'windows-security-toolkit', 'linux-security-toolkit', 'run-windows-security-suite', 'generate-windows-security-report', 'run-linux-quick-triage')) {
	if ($readme -notmatch [regex]::Escape($requiredReadmeEntry)) {
		throw "README.md does not mention expected cross-platform entry point: $requiredReadmeEntry"
	}
}

# Validate the Windows-specific documentation references the supported scripts.
$windowsDoc = Get-Content -LiteralPath (Join-Path $repoRoot 'docs/windows-security-toolkit.md') -Raw
foreach ($requiredDocEntry in @('run-windows-quick-triage', 'run-windows-security-suite', 'generate-windows-security-report', 'collect-incident-bundle', 'audit-logon-failures', 'collect-host-facts', 'audit-startup-persistence', 'scan-recent-executables', 'hunt-network-anomalies', 'system-security-baseline', 'audit-service-startup-posture', 'audit-filesystem-permissions', 'audit-privilege-assignment-posture', 'audit-remote-management-exposure', 'test-dns', 'audit-dns-client', 'snapshot-socket-exposure', 'audit-firewall-profile', 'audit-package-sources', 'manage-windows-firewall', 'authorized-surface-map', 'authorized-http-fingerprint', 'authorized-dns-enum', 'authorized-tls-review')) {
	if ($windowsDoc -notmatch [regex]::Escape($requiredDocEntry)) {
		throw "docs/windows-security-toolkit.md is missing expected script reference: $requiredDocEntry"
	}
}

# The cross-platform guide should keep the Windows toolkit visible next to Linux flows.
$crossDoc = Get-Content -LiteralPath (Join-Path $repoRoot 'docs/cross-platform-toolbox.md') -Raw
foreach ($requiredCrossEntry in @('Windows Security Toolkit', 'Windows quick triage', 'run-windows-quick-triage', 'Windows security suite', 'generate-windows-security-report', 'Linux quick triage', 'run-linux-quick-triage', 'run-linux-security-suite', 'generate-linux-security-report')) {
	if ($crossDoc -notmatch [regex]::Escape($requiredCrossEntry)) {
		throw "docs/cross-platform-toolbox.md is missing expected cross-platform reference: $requiredCrossEntry"
	}
}

Write-Host 'Windows security toolkit static checks passed.' -ForegroundColor Green
