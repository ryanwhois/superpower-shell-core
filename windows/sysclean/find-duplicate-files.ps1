<#
.SYNOPSIS
    Find duplicate files by hash under a given path.
.DESCRIPTION
    Scans for files with identical hashes, exports groups to CSV.
.PARAMETER RootPath
    Root directory to scan.
.PARAMETER OutputCsv
    Path to export results.
#>
param(
	[string]$RootPath = 'C:\',
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'find-duplicate-files/duplicate-files.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

# Recursively Scan All Files Under the Root Path
$files = Get-ChildItem -Path $RootPath -Recurse -File -ErrorAction SilentlyContinue
$hashes = @{}

# Calculate hash for each file and group by hash value
foreach ($file in $files) {
	$hash = (Get-FileHash $file.FullName -Algorithm SHA256).Hash
	# Initialize Array for This Hash If Not Exists
	if (-not $hashes.ContainsKey($hash)) { $hashes[$hash] = @() }
	# Add File Path to the Hash Group
	$hashes[$hash] += $file.FullName
}

# Filter to only hashes that have more than one file (duplicates)
$dupes = $hashes.GetEnumerator() | Where-Object { $_.Value.Count -gt 1 }

# Flatten the duplicate groups into individual records for export
$results = @()
foreach ($d in $dupes) {
	foreach ($f in $d.Value) {
		$results += [PSCustomObject]@{ Hash = $d.Key; File = $f }
	}
}
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
$results | Format-Table -AutoSize Hash, File
