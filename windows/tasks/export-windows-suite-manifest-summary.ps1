<#
.SYNOPSIS
    Export a compact summary from a Windows security suite manifest.
.DESCRIPTION
    Reads run-windows-security-suite manifest JSON and emits grouped status and
    duration insights as JSON/CSV artifacts.
.PARAMETER SuiteJson
    Path to windows-security-suite.json.
.PARAMETER OutputJson
    Path for JSON findings output.
.PARAMETER OutputCsv
    Path for CSV findings output.
.EXAMPLE
    pwsh ./windows/tasks/export-windows-suite-manifest-summary.ps1 -SuiteJson .\output\run-windows-security-suite\windows-security-suite.json
#>
[CmdletBinding()]
param(
	[string]$SuiteJson = $null,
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
if (-not $PSBoundParameters.ContainsKey('SuiteJson')) { $SuiteJson = Resolve-SpsToolOutputPath -RelativePath 'run-windows-security-suite/windows-security-suite.json' }
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'export-windows-suite-manifest-summary/windows-suite-manifest-summary.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'export-windows-suite-manifest-summary/windows-suite-manifest-summary.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

if (-not (Test-Path -LiteralPath $SuiteJson)) {
	throw "Suite manifest not found: $SuiteJson"
}

$suite = Get-Content -LiteralPath $SuiteJson -Raw | ConvertFrom-Json
$results = @($suite.Results)

$breakdown = @(
	$results |
		Group-Object Status |
		Sort-Object Name |
		ForEach-Object {
			[PSCustomObject]@{
				Group = 'Status'
				Name  = $_.Name
				Count = $_.Count
			}
		}
)

$slowest = @(
	$results |
		Sort-Object DurationSeconds -Descending |
		Select-Object -First 10 |
		ForEach-Object {
			[PSCustomObject]@{
				Group = 'SlowStep'
				Name  = [string]$_.Script
				Count = [double]$_.DurationSeconds
			}
		}
)

$result = [PSCustomObject]@{
	SchemaVersion       = '1.0'
	Tool                = 'export-windows-suite-manifest-summary'
	GeneratedAt         = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName        = $env:COMPUTERNAME
	SourceSuiteManifest = (Resolve-Path -LiteralPath $SuiteJson).Path
	Summary             = [PSCustomObject]@{
		Steps                = $results.Count
		Failed               = @($results | Where-Object Status -EQ 'ERROR').Count
		Skipped              = @($results | Where-Object Status -EQ 'SKIPPED').Count
		TotalDurationSeconds = [math]::Round((@($results | Measure-Object -Property DurationSeconds -Sum).Sum), 2)
	}
	Breakdown           = @($breakdown + $slowest)
}

$result | ConvertTo-Json -Depth 7 | Set-Content -Path $OutputJson -Encoding UTF8
$result.Breakdown | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

Write-Host "Windows suite manifest summary exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$result.Breakdown | Format-Table -AutoSize Group, Name, Count
