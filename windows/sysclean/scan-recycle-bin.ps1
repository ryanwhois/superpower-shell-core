<#
.SYNOPSIS
    Scan the Windows Recycle Bin for file count and size.
.DESCRIPTION
    Reports number and total size of items in the Recycle Bin, exports to CSV.
.PARAMETER OutputCsv
    Path to export results.
#>
param(
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'scan-recycle-bin/recycle-bin-scan.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

$shell = New-Object -ComObject Shell.Application
$bin = $shell.Namespace(0xA)
$items = @(1..$bin.Items().Count | ForEach-Object { $bin.Items().Item($_ - 1) })
$totalSize = ($items | Measure-Object -Property Size -Sum).Sum
$results = [PSCustomObject]@{
	ItemCount   = $items.Count
	TotalSizeMB = [math]::Round($totalSize / 1MB, 2)
}
$results | Format-Table -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
