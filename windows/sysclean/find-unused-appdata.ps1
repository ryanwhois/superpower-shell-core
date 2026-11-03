<#
.SYNOPSIS
    Find unused folders in AppData (not accessed in N days).
.DESCRIPTION
    Scans AppData for folders not accessed in a given number of days, exports to CSV.
.PARAMETER DaysOld
    Minimum age in days since last access.
.PARAMETER OutputCsv
    Path to export results.
#>
param(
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
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'find-unused-appdata/unused-app-data.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

$cutoff = (Get-Date).AddDays(-$DaysOld)
$folders = Get-ChildItem -Path $env:APPDATA -Directory -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.LastAccessTime -lt $cutoff }
$folders | Select-Object FullName, LastAccessTime | Export-Csv -Path $OutputCsv -NoTypeInformation
$folders | Format-Table -AutoSize FullName, LastAccessTime
