<#
.SYNOPSIS
    Export Windows Update policy posture from registry.
.DESCRIPTION
    Reads key Windows Update policy settings under HKLM and exports a compact
    machine-readable posture snapshot for audit and change tracking.
.PARAMETER OutputJson
    Path for JSON findings output.
.PARAMETER OutputCsv
    Path for CSV findings output.
.EXAMPLE
    pwsh ./windows/updates/export-windows-update-policy-posture.ps1
#>
[CmdletBinding()]
param(
	[string]$OutputJson = $null,
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'export-windows-update-policy-posture/windows-update-policy-posture.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'export-windows-update-policy-posture/windows-update-policy-posture.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

$wuPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
$auPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'

$wu = Get-ItemProperty -Path $wuPath -ErrorAction SilentlyContinue
$au = Get-ItemProperty -Path $auPath -ErrorAction SilentlyContinue

$rows = @(
	[PSCustomObject]@{ Setting = 'WURegistryPathPresent'; Value = [bool]($wu -ne $null); Risk = 'Info' },
	[PSCustomObject]@{ Setting = 'AURegistryPathPresent'; Value = [bool]($au -ne $null); Risk = 'Info' },
	[PSCustomObject]@{ Setting = 'UseWUServer'; Value = if ($au) { $au.UseWUServer } else { $null }; Risk = 'Info' },
	[PSCustomObject]@{ Setting = 'AUOptions'; Value = if ($au) { $au.AUOptions } else { $null }; Risk = 'Info' },
	[PSCustomObject]@{ Setting = 'NoAutoUpdate'; Value = if ($au) { $au.NoAutoUpdate } else { $null }; Risk = if ($au -and $au.NoAutoUpdate -eq 1) { 'Medium' } else { 'Low' } },
	[PSCustomObject]@{ Setting = 'ScheduledInstallDay'; Value = if ($au) { $au.ScheduledInstallDay } else { $null }; Risk = 'Info' },
	[PSCustomObject]@{ Setting = 'ScheduledInstallTime'; Value = if ($au) { $au.ScheduledInstallTime } else { $null }; Risk = 'Info' },
	[PSCustomObject]@{ Setting = 'WUServer'; Value = if ($wu) { $wu.WUServer } else { $null }; Risk = 'Info' },
	[PSCustomObject]@{ Setting = 'WUStatusServer'; Value = if ($wu) { $wu.WUStatusServer } else { $null }; Risk = 'Info' }
)

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'export-windows-update-policy-posture'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Summary       = [PSCustomObject]@{
		TotalSettings      = $rows.Count
		MediumRiskSettings = @($rows | Where-Object Risk -EQ 'Medium').Count
	}
	Findings      = @($rows)
}

$result | ConvertTo-Json -Depth 7 | Set-Content -Path $OutputJson -Encoding UTF8
$rows | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

Write-Host "Windows Update policy posture exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$rows | Format-Table -AutoSize Setting, Value, Risk
