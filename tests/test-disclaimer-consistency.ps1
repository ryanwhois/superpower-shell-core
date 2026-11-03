<#
.SYNOPSIS
    Verify every installer consumes the canonical disclaimer source.
.DESCRIPTION
    Prevents abbreviated or independently maintained disclaimer copies from
    drifting away from docs/disclaimer.md.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$canonicalPath = Join-Path $repositoryRoot 'docs/disclaimer.md'
$canonical = Get-Content -LiteralPath $canonicalPath -Raw

$requiredSections = @(
	'Authorized use only.',
	'Safe and responsible operation.',
	'Security and data handling.',
	'Operator responsibility and assumption of risk.',
	'No warranty.',
	'Limitation of liability.',
	'The Apache License 2.0',
	'Acceptance.'
)
foreach ($section in $requiredSections) {
	if (-not $canonical.Contains($section, [StringComparison]::Ordinal)) {
		throw "Canonical disclaimer is missing required content: $section"
	}
}

$installerPath = Join-Path $repositoryRoot 'windows/cli/install-toolkit.ps1'
$installer = Get-Content -LiteralPath $installerPath -Raw
foreach ($marker in @('docs/disclaimer.md', 'Get-CanonicalDisclaimerPath', 'Get-Content -LiteralPath $disclaimerPath')) {
	if (-not $installer.Contains($marker, [StringComparison]::Ordinal)) {
		throw "CLI installer does not consume the canonical disclaimer: $marker"
	}
}
if ($installer -match '(?s)\$disclaimer\s*=\s*@\(') {
	throw 'CLI installer contains an independently maintained disclaimer array.'
}

foreach ($relativePath in @('README.md', 'docs/responsible-use.md', 'docs/README.md', 'docs/installer-packaging.md')) {
	$content = Get-Content -LiteralPath (Join-Path $repositoryRoot $relativePath) -Raw
	if ($content -notmatch '(?:\./)?(?:docs/)?disclaimer\.md') {
		throw "$relativePath does not reference the canonical disclaimer."
	}
}

Write-Host 'Disclaimer consistency checks passed.' -ForegroundColor Green
