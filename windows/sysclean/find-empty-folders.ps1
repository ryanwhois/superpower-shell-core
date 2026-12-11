<#
.SYNOPSIS
    Find empty folders under a given path.
.DESCRIPTION
    Recursively scans for empty directories, exports to CSV.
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
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'find-empty-folders/empty-folders.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

if (!(Test-Path -LiteralPath $RootPath -PathType Container)) { throw "Scan root is not a directory: $RootPath" }
$scanErrors = @()
$empty = @(Get-ChildItem -LiteralPath $RootPath -Directory -Force -Recurse -ErrorAction SilentlyContinue -ErrorVariable +scanErrors | Where-Object {
	try { $null -eq (Get-ChildItem -LiteralPath $_.FullName -Force -ErrorAction Stop | Select-Object -First 1) }
	catch { $scanErrors += $_; $false }
})
if ($empty.Count) {
	$empty | Select-Object FullName | Export-Csv -LiteralPath $OutputCsv -NoTypeInformation
	$empty | ForEach-Object { $_.FullName }
}
else { Set-Content -LiteralPath $OutputCsv -Value '"FullName"' }
Write-Host "Found $($empty.Count) empty folders under $RootPath. CSV: $OutputCsv"
if ($scanErrors.Count) { Write-Warning "Scan incomplete: $($scanErrors.Count) entries could not be read." }
