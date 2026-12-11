<#
.SYNOPSIS
    Initialize shared branding, output, and command resolution for PowerShell tools.
.DESCRIPTION
    Distinguishes source-checkout execution from the immutable standalone-tools
    package. Source tools retain automatic branding and repository output paths;
    packaged tools validate branding and use the launcher-provided output root.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:SpsBrandingScript = Join-Path $PSScriptRoot 'branding.ps1'
$script:SpsRepositoryRoot = Split-Path -Parent $PSScriptRoot
$script:SpsPackageRoot = $null
$script:SpsPackageManifestPath = $null
$script:SpsPackageManifest = $null
$script:SpsPackagedMode = $false

if (-not [string]::IsNullOrWhiteSpace($env:SPS_PACKAGED_ROOT)) {
	$script:SpsPackageRoot = [IO.Path]::GetFullPath($env:SPS_PACKAGED_ROOT)
	$script:SpsPackageManifestPath = Join-Path $script:SpsPackageRoot 'standalone-tools-manifest.json'
	if (-not (Test-Path -LiteralPath $script:SpsPackageManifestPath -PathType Leaf)) {
		throw "SPS_PACKAGED_ROOT does not contain standalone-tools-manifest.json: $script:SpsPackageRoot"
	}

	$script:SpsPackageManifest = Get-Content -LiteralPath $script:SpsPackageManifestPath -Raw | ConvertFrom-Json -Depth 20
	if ([int]$script:SpsPackageManifest.schemaVersion -ne 1) {
		throw "Unsupported standalone tools manifest schema: $($script:SpsPackageManifest.schemaVersion)"
	}
	$script:SpsPackagedMode = $true
}

if ($script:SpsPackagedMode) {
	if ([string]::IsNullOrWhiteSpace($env:SPS_OUTPUT_ROOT) -or -not [IO.Path]::IsPathFullyQualified($env:SPS_OUTPUT_ROOT)) {
		throw 'SPS_OUTPUT_ROOT must be an absolute path when a packaged tool starts.'
	}
	$script:SpsOutputRoot = [IO.Path]::GetFullPath($env:SPS_OUTPUT_ROOT)
}
else {
	$script:SpsOutputRoot = Join-Path $script:SpsRepositoryRoot 'output'
}

# Resolve a path beneath the active output root while rejecting traversal.
function Resolve-SpsToolOutputPath {
	[CmdletBinding()]
	param([Parameter(Mandatory)][string]$RelativePath)

	if ([IO.Path]::IsPathFullyQualified($RelativePath)) {
		return [IO.Path]::GetFullPath($RelativePath)
	}

	$root = [IO.Path]::GetFullPath($script:SpsOutputRoot)
	$candidate = [IO.Path]::GetFullPath((Join-Path $root $RelativePath))
	$rootPrefix = $root.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
	if (-not $candidate.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
		throw "Output path escapes the configured SPS output root: $RelativePath"
	}
	return $candidate
}

# Verify an executable support file against the immutable package manifest.
function Assert-SpsPackageFile {
	[CmdletBinding()]
	param([Parameter(Mandatory)][string]$Path)

	if (-not $script:SpsPackagedMode) {
		return
	}
	$fullPath = [IO.Path]::GetFullPath($Path)
	$packagePrefix = $script:SpsPackageRoot.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
	if (-not $fullPath.StartsWith($packagePrefix, [StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
		throw "Packaged support file is missing or outside SPS_PACKAGED_ROOT: $fullPath"
	}
	$relativePath = [IO.Path]::GetRelativePath($script:SpsPackageRoot, $fullPath).Replace('\', '/')
	$manifestEntries = @($script:SpsPackageManifest.tools | Where-Object scriptPath -IEQ $relativePath) +
		@($script:SpsPackageManifest.supportFiles | Where-Object path -IEQ $relativePath)
	if ($manifestEntries.Count -ne 1) {
		throw "Packaged support file is not declared uniquely in the manifest: $relativePath"
	}
	$expectedHash = if ($manifestEntries[0].PSObject.Properties.Name -contains 'sourceSha256') { [string]$manifestEntries[0].sourceSha256 } else { [string]$manifestEntries[0].sha256 }
	$actualHash = (Get-FileHash -LiteralPath $fullPath -Algorithm SHA256).Hash.ToLowerInvariant()
	if ($actualHash -ne $expectedHash) {
		throw "Packaged support file SHA-256 does not match the manifest: $relativePath"
	}
}

# Validate and return the complete packaged command catalog.
function Get-SpsPackagedToolCatalog {
	[CmdletBinding()]
	param()

	if (-not $script:SpsPackagedMode) {
		throw 'The packaged tool catalog is only available inside a standalone tools distribution.'
	}

	$tools = @($script:SpsPackageManifest.tools)
	if ($tools.Count -ne [int]$script:SpsPackageManifest.toolCount) {
		throw "Standalone package is incomplete: manifest declares $($script:SpsPackageManifest.toolCount) tools but contains $($tools.Count) entries."
	}

	foreach ($tool in $tools) {
		if ([string]$tool.version -ne [string]$script:SpsPackageManifest.version) {
			throw "Standalone package has a mixed-version command entry: $($tool.name)."
		}
		foreach ($relativePath in @([string]$tool.scriptPath, [string]$tool.exePath)) {
			$path = Join-Path $script:SpsPackageRoot ($relativePath -replace '/', [IO.Path]::DirectorySeparatorChar)
			if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
				throw "Standalone package is missing the command file '$relativePath'."
			}
		}
	}

	return $tools
}

# Resolve a sibling tool to its EXE in packaged mode or script in source mode.
function Resolve-SpsToolCommand {
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)][string]$Name,
		[string]$Category,
		[switch]$AllowMissing
	)

	if ($script:SpsPackagedMode) {
		$commandMatches = @(Get-SpsPackagedToolCatalog | Where-Object {
			$_.name -ieq $Name -and ([string]::IsNullOrWhiteSpace($Category) -or $_.category -ieq $Category)
		})
		if ($commandMatches.Count -eq 0 -and $AllowMissing) { return $null }
		if ($commandMatches.Count -ne 1) {
			throw "Packaged command '$Name' could not be resolved uniquely."
		}
		return [IO.Path]::GetFullPath((Join-Path $script:SpsPackageRoot ($commandMatches[0].exePath -replace '/', [IO.Path]::DirectorySeparatorChar)))
	}

	$windowsRoots = @(Join-Path $script:SpsRepositoryRoot 'windows')
	if (-not [string]::IsNullOrWhiteSpace($env:SPS_EXTENSION_ROOT) -and -not (Test-Path -LiteralPath (Join-Path $script:SpsRepositoryRoot '.sps-core-distribution'))) {
		. (Join-Path $script:SpsRepositoryRoot 'script-style/extension-runtime.ps1')
		$windowsRoots += (Get-SpsSourceExtension -CoreRoot $script:SpsRepositoryRoot).WindowsRoot
	}
	$commandMatches = @(foreach ($windowsRoot in $windowsRoots) {
		Get-ChildItem -LiteralPath $windowsRoot -Recurse -File -Filter "$Name.ps1" | Where-Object {
			$relativePath = [IO.Path]::GetRelativePath($windowsRoot, $_.FullName)
			$isPrivateCorePath = $windowsRoot -eq (Join-Path $script:SpsRepositoryRoot 'windows') -and $relativePath -match '^(?i:purple|_restricted_red)[\\/]'
			-not $isPrivateCorePath -and $relativePath -notmatch '^(?i:cli|ui)[\\/]' -and ([string]::IsNullOrWhiteSpace($Category) -or $_.Directory.Name -ieq $Category)
		}
	})
	if ($commandMatches.Count -eq 0 -and $AllowMissing) { return $null }
	if ($commandMatches.Count -ne 1) {
		throw "Source command '$Name' could not be resolved uniquely."
	}
	return $commandMatches[0].FullName
}

# Initializes a PowerShell tool with branding and output directories.
function Initialize-SpsTool {
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)][string]$ScriptPath,
		[AllowEmptyCollection()][string[]]$OutputPath = @()
	)

	if ($script:SpsPackagedMode) {
		$scriptFullPath = [IO.Path]::GetFullPath($ScriptPath)
		$packagePrefix = $script:SpsPackageRoot.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
		if (-not $scriptFullPath.StartsWith($packagePrefix, [StringComparison]::OrdinalIgnoreCase)) {
			throw "Packaged tool path is outside SPS_PACKAGED_ROOT: $scriptFullPath"
		}
		Assert-SpsPackageFile -Path $scriptFullPath
		$packagedBrandingPath = Join-Path $script:SpsPackageRoot 'script-style/branding.ps1'
		Assert-SpsPackageFile -Path $packagedBrandingPath
		. $packagedBrandingPath
		Write-SpsBanner
	}
	else {
		if (-not (Test-Path -LiteralPath $script:SpsBrandingScript -PathType Leaf)) {
			throw "Shared branding script not found: $script:SpsBrandingScript"
		}
		. (Resolve-Path -LiteralPath $script:SpsBrandingScript)
		Write-SpsBanner
	}

	foreach ($path in $OutputPath) {
		if ([string]::IsNullOrWhiteSpace($path)) {
			continue
		}
		if ($env:SPS_WORKBENCH_OUTPUT -eq '1' -and (Get-Variable SpsWorkbenchOutputFiles -Scope Global -ErrorAction SilentlyContinue)) {
			$absolute = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
			if (!$global:SpsWorkbenchOutputFiles.ContainsKey($absolute)) {
				$global:SpsWorkbenchOutputFiles[$absolute] = [IO.File]::GetLastWriteTimeUtc($absolute).Ticks
			}
		}
		$directory = if ([IO.Path]::HasExtension($path)) { Split-Path -Parent $path } else { $path }
		if ($directory -and -not (Test-Path -LiteralPath $directory -PathType Container)) {
			New-Item -ItemType Directory -Path $directory -Force | Out-Null
		}
	}
}
