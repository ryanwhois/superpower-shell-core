<#
.SYNOPSIS
    Validate documentation source and generated static-site contracts.
.DESCRIPTION
    Confirms every authored Markdown page is linked from the VitePress
    configuration, relative links resolve, retired portal assets stay removed,
    and an optional production build contains the expected static pages.
.PARAMETER RequireBuild
    Requires docs/.vitepress/dist and validates the generated site. Use this
    after npm run docs:build; source-only repository smoke checks may omit it.
#>
[CmdletBinding()]
param([switch]$RequireBuild)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$docsRoot = Join-Path $repoRoot 'docs'
$configPath = Join-Path $docsRoot '.vitepress/config.mts'
$packagePath = Join-Path $repoRoot 'package.json'
$packageLockPath = Join-Path $repoRoot 'package-lock.json'
$deploymentWorkflowPath = Join-Path $repoRoot '.github/workflows/docs-pages.yml'
$checkWorkflowPath = Join-Path $repoRoot '.github/workflows/docs-check.yml'

# Source Contract
$requiredFiles = @(
	'docs/README.md',
	'docs/toolbox-documentation-portal.md',
	'docs/github-pages-deployment.md',
	'docs/repository-review.md',
	'docs/.vitepress/config.mts',
	'docs/.vitepress/theme/index.ts',
	'docs/.vitepress/theme/custom.css',
	'docs/public/.nojekyll',
	'package.json',
	'package-lock.json',
	'.github/workflows/docs-check.yml',
	'.github/workflows/docs-pages.yml'
)

foreach ($relativePath in $requiredFiles) {
	if (-not (Test-Path -LiteralPath (Join-Path $repoRoot $relativePath) -PathType Leaf)) {
		throw "Missing documentation-system file: $relativePath"
	}
}

$forbiddenPaths = @(
	'docs/site',
	'docs/template-ingestion.md',
	'docs/tooling-package-registry.json'
)
foreach ($relativePath in $forbiddenPaths) {
	if (Test-Path -LiteralPath (Join-Path $repoRoot $relativePath)) {
		throw "Retired documentation asset still exists: $relativePath"
	}
}

$package = Get-Content -LiteralPath $packagePath -Raw | ConvertFrom-Json
if ($package.scripts.'docs:build' -ne 'vitepress build docs') {
	throw 'package.json must build the documentation from docs/ with VitePress.'
}
if (-not $package.devDependencies.vitepress) {
	throw 'package.json must pin a VitePress development dependency.'
}

$config = Get-Content -LiteralPath $configPath -Raw
foreach ($marker in @("search: {", "provider: 'local'", "'README.md': 'index.md'", 'process.env.DOCS_BASE')) {
	if (-not $config.Contains($marker, [StringComparison]::Ordinal)) {
		throw "VitePress configuration is missing: $marker"
	}
}

# Markdown Coverage and Link Integrity
$markdownFiles = @(Get-ChildItem -LiteralPath $docsRoot -File -Filter '*.md' | Sort-Object Name)
if ($markdownFiles.Count -lt 20) {
	throw "Expected at least 20 authored documentation pages; found $($markdownFiles.Count)."
}

foreach ($file in $markdownFiles) {
	$content = Get-Content -LiteralPath $file.FullName -Raw
	if ($content -notmatch '(?m)^#\s+\S') {
		throw "$($file.Name) does not contain a level-one title."
	}

	if ($file.Name -ne 'README.md') {
		$route = '/' + [IO.Path]::GetFileNameWithoutExtension($file.Name)
		if (-not $config.Contains("link: '$route'", [StringComparison]::Ordinal)) {
			throw "$($file.Name) is not linked from the VitePress navigation."
		}
	}

	$linkMatches = [regex]::Matches($content, '\[[^\]]+\]\((?<href>[^)#]+)(?:#[^)]+)?\)')
	foreach ($match in $linkMatches) {
		$href = $match.Groups['href'].Value.Trim('<>')
		if (-not $href -or $href -match '^(?:https?:|mailto:|/)') {
			continue
		}

		$target = [IO.Path]::GetFullPath((Join-Path $file.DirectoryName $href))
		if (-not (Test-Path -LiteralPath $target)) {
			throw "$($file.Name) contains a missing relative link target: $href"
		}
	}
}

$allDocs = ($markdownFiles | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw }) -join "`n"
foreach ($retiredMarker in @('docs/site/', 'template-content.json', 'content-manifest.json', 'search-index.json', 'template-ingestion.md')) {
	if ($allDocs.Contains($retiredMarker, [StringComparison]::OrdinalIgnoreCase)) {
		throw "Documentation still references retired portal material: $retiredMarker"
	}
}

if ($RequireBuild) { & (Join-Path $docsRoot '.vitepress/build-command-reference.ps1') -Check }
$rootReadme = Get-Content -LiteralPath (Join-Path $repoRoot 'README.md') -Raw
foreach ($marker in @('toolbox-documentation-portal', 'github-pages-deployment', 'repository-review', 'npm.cmd run docs:build')) {
	if (-not $rootReadme.Contains($marker, [StringComparison]::OrdinalIgnoreCase)) {
		throw "README.md is missing documentation-system reference: $marker"
	}
}

$deploymentWorkflow = Get-Content -LiteralPath $deploymentWorkflowPath -Raw
foreach ($marker in @('workflow_dispatch:', 'DOCS_BASE: /superpower-shell-core/', 'actions/upload-pages-artifact@v3', 'actions/deploy-pages@v4')) {
	if (-not $deploymentWorkflow.Contains($marker, [StringComparison]::Ordinal)) {
		throw "Pages workflow is missing: $marker"
	}
}

$checkWorkflow = Get-Content -LiteralPath $checkWorkflowPath -Raw
foreach ($marker in @('npm audit --audit-level=moderate', 'npm run docs:build', 'npm run test:docs')) {
	if (-not $checkWorkflow.Contains($marker, [StringComparison]::Ordinal)) {
		throw "Documentation check workflow is missing: $marker"
	}
}

# Generated Build Contract
$distRoot = Join-Path $docsRoot '.vitepress/dist'
if ($RequireBuild -and -not (Test-Path -LiteralPath $distRoot -PathType Container)) {
	throw 'Generated documentation is required but docs/.vitepress/dist does not exist.'
}

if (Test-Path -LiteralPath $distRoot -PathType Container) {
	foreach ($relativePath in @('index.html', '404.html', '.nojekyll')) {
		if (-not (Test-Path -LiteralPath (Join-Path $distRoot $relativePath) -PathType Leaf)) {
			throw "Generated documentation is missing: $relativePath"
		}
	}

	foreach ($file in $markdownFiles | Where-Object Name -ne 'README.md') {
		$pageName = [IO.Path]::GetFileNameWithoutExtension($file.Name) + '.html'
		if (-not (Test-Path -LiteralPath (Join-Path $distRoot $pageName) -PathType Leaf)) {
			throw "Generated documentation is missing page: $pageName"
		}
	}

	$indexHtml = Get-Content -LiteralPath (Join-Path $distRoot 'index.html') -Raw
	foreach ($marker in @('Superpower Shell', 'Operational Documentation')) {
		if (-not $indexHtml.Contains($marker, [StringComparison]::Ordinal)) {
			throw "Generated index.html is missing: $marker"
		}
	}

	$searchAssets = @(Get-ChildItem -LiteralPath (Join-Path $distRoot 'assets') -Recurse -File |
		Where-Object Name -Match '(?i)search')
	if (-not $searchAssets.Count) {
		throw 'Generated documentation does not contain a local-search asset.'
	}
}
elseif (-not $RequireBuild) {
	Write-Host 'Generated-site checks skipped because no local build is present.' -ForegroundColor Yellow
}

Write-Host "Documentation checks passed for $($markdownFiles.Count) authored pages." -ForegroundColor Green
