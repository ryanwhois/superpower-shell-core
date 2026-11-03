<#
.SYNOPSIS
    Find files older than a specified age.
.DESCRIPTION
    Scans for files not modified in a given number of days, exports to CSV.
.PARAMETER RootPath
    Root directory to scan.
.PARAMETER DaysOld
    Minimum age in days.
.PARAMETER OutputCsv
    Path to export results.
#>
param(
	[string]$RootPath = 'C:\',
	[int]$DaysOld = 180,
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'find-old-files/old-files.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

$cutoff = (Get-Date).AddDays(-$DaysOld)
$files = Get-ChildItem -Path $RootPath -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cutoff }
$files | Select-Object FullName, Length, LastWriteTime | Export-Csv -Path $OutputCsv -NoTypeInformation
$files | Format-Table -AutoSize FullName, Length, LastWriteTime
