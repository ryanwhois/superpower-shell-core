<#
.SYNOPSIS
    Extract ZIP archives with filtering, flattening, and logging.
.DESCRIPTION
    Extracts ZIP files, supports file type filters, flattening directory structure, and logs extracted files.
.PARAMETER ZipPath
    Path to the ZIP archive.
.PARAMETER Destination
    Extraction destination directory.
.PARAMETER Filter
    Optional file extension filter (e.g., '*.txt').
.PARAMETER Flatten
    If set, flattens all files into the destination root.
.PARAMETER LogFile
    Optional log file for extracted files.
#>
param(
	[string]$ZipPath,
	[string]$Destination,
	[string]$Filter = '*',
	[switch]$Flatten,
	[string]$LogFile
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($LogFile)

Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
try {
	$destinationRoot = [IO.Path]::GetFullPath($Destination)
	$destinationPrefix = $destinationRoot.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
	$entries = $zip.Entries | Where-Object { $_.Name -like $Filter }
	foreach ($entry in $entries) {
		$candidateTarget = if ($Flatten) { Join-Path $destinationRoot $entry.Name } else { Join-Path $destinationRoot $entry.FullName }
		$target = [IO.Path]::GetFullPath($candidateTarget)
		if (-not $target.StartsWith($destinationPrefix, [StringComparison]::OrdinalIgnoreCase)) {
			throw "ZIP entry escapes the extraction destination: $($entry.FullName)"
		}
		$dir = Split-Path $target -Parent
		if (-not (Test-Path $dir)) { New-Item -Path $dir -ItemType Directory -Force | Out-Null }
		[System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $target, $true)
		$msg = "Extracted: $target"
		Write-Host $msg
		if ($LogFile) { $msg | Out-File -FilePath $LogFile -Append -Encoding utf8 }
	}
}
finally {
	$zip.Dispose()
}
