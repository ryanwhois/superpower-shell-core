<#
.SYNOPSIS
    Scan system and user temp folders for files and size.
.DESCRIPTION
    Reports file count and total size in temp directories, exports to CSV.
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
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'scan-temp-folders/temp-folders-scan.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

$folders = @("$env:TEMP", "$env:WINDIR\Temp", "$env:LOCALAPPDATA\Temp")
$results = @()
foreach ($folder in $folders) {
	if (Test-Path $folder) {
		$files = Get-ChildItem -Path $folder -Recurse -File -ErrorAction SilentlyContinue
		$size = ($files | Measure-Object -Property Length -Sum).Sum
		$results += [PSCustomObject]@{
			Folder      = $folder
			FileCount   = $files.Count
			TotalSizeMB = [math]::Round($size / 1MB, 2)
		}
	}
}
$results | Format-Table -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
