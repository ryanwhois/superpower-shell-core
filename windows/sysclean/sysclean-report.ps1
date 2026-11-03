<#
.SYNOPSIS
    Generate a summary report of system cleaning opportunities.
.DESCRIPTION
    Aggregates results from other sysclean scripts and summarizes potential areas to clean.
.PARAMETER OutputReport
    Path to export the summary report.
#>
param(
	[string]$OutputReport = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputReport')) { $OutputReport = Resolve-SpsToolOutputPath -RelativePath 'sysclean-report/sys-clean-summary.txt' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputReport)

$outputRoot = Split-Path -Parent (Split-Path -Parent $OutputReport)
$reports = @(
	(Join-Path $outputRoot 'scan-temp-folders/temp-folders-scan.csv'),
	(Join-Path $outputRoot 'find-large-folders/large-folders.csv'),
	(Join-Path $outputRoot 'find-old-files/old-files.csv'),
	(Join-Path $outputRoot 'find-empty-folders/empty-folders.csv'),
	(Join-Path $outputRoot 'find-duplicate-files/duplicate-files.csv'),
	(Join-Path $outputRoot 'scan-recycle-bin/recycle-bin-scan.csv'),
	(Join-Path $outputRoot 'find-large-files-by-type/large-files-by-type.csv'),
	(Join-Path $outputRoot 'find-broken-shortcuts/broken-shortcuts.csv'),
	(Join-Path $outputRoot 'find-unused-appdata/unused-app-data.csv')
)

$content = "System Cleaning Summary Report - $(Get-Date)" + "`n`n"
foreach ($file in $reports) {
	if (Test-Path $file) {
		$content += "--- $file ---`n"
		$content += (Get-Content $file | Select-Object -First 20) -join "`n"
		$content += "`n...`n"
	}
}
Set-Content -Path $OutputReport -Value $content
Write-Host "Summary report written to $OutputReport"
