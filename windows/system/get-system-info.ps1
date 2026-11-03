<#
.SYNOPSIS
    Gather basic system information.
.DESCRIPTION
    Outputs OS, CPU, memory, and disk info to the console and CSV.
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
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'get-system-info/system-info.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

$info = [PSCustomObject]@{
	ComputerName = $env:COMPUTERNAME
	OS           = (Get-CimInstance Win32_OperatingSystem).Caption
	CPU          = (Get-CimInstance Win32_Processor).Name
	MemoryGB     = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 2)
	DiskGB       = [math]::Round((Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'").Size / 1GB, 2)
}
$info | Format-List
$info | Export-Csv -Path $OutputCsv -NoTypeInformation
