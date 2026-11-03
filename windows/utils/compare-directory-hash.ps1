<#
.SYNOPSIS
    Compare file hashes between two directories.
.DESCRIPTION
    Computes and compares hashes for all files in two directories, reporting differences and matches.
.PARAMETER PathA
    First directory path.
.PARAMETER PathB
    Second directory path.
.PARAMETER OutputCsv
    Path to export results.
#>
param(
	[string]$PathA,
	[string]$PathB,
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'compare-directory-hash/directory-hash-comparison.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

<#
.SYNOPSIS
    Get a hashtable of file relative paths and SHA256 hashes for a directory.
.DESCRIPTION
    Recursively computes SHA256 hashes for all files in the given directory and returns a hashtable mapping relative paths to hashes.
.PARAMETER dir
    The root directory to scan.
.OUTPUTS
    Hashtable mapping relative file paths to SHA256 hashes.
#>
function Get-FileHashTable($dir) {
	$table = @{}
	# Recursively Get All Files and Compute Their SHA256 Hashes
	Get-ChildItem -Path $dir -Recurse -File | ForEach-Object {
		$hash = Get-FileHash $_.FullName -Algorithm SHA256
		# Store relative path as key for comparison (strips root directory)
		$rel = $_.FullName.Substring($dir.Length).TrimStart('\', '/')
		$table[$rel] = $hash.Hash
	}
	return $table
}

# Build Hash Tables for Both Directories
$hashA = Get-FileHashTable $PathA
$hashB = Get-FileHashTable $PathB

# Get union of all file paths from both directories
$allKeys = $hashA.Keys + $hashB.Keys | Sort-Object -Unique

# Compare Each File and Determine Status
$results = foreach ($key in $allKeys) {
	[PSCustomObject]@{
		File   = $key
		HashA  = $hashA[$key]
		HashB  = $hashB[$key]
		# Classify File Status: Match, Different, OnlyInA, or OnlyInB
		Status = if ($hashA[$key] -and $hashB[$key]) {
			if ($hashA[$key] -eq $hashB[$key]) { 'Match' } else { 'Different' }
		}
		elseif ($hashA[$key]) { 'OnlyInA' } else { 'OnlyInB' }
	}
}
$results | Format-Table -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
