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

$folders = Get-ChildItem -Path $RootPath -Directory -Recurse -ErrorAction SilentlyContinue
$empty = $folders | Where-Object { @(Get-ChildItem -Path $_.FullName -Force -ErrorAction SilentlyContinue).Count -eq 0 }
$empty | Select-Object FullName | Export-Csv -Path $OutputCsv -NoTypeInformation
$empty | Format-Table -AutoSize FullName
