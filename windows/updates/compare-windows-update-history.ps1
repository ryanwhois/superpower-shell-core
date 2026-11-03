<#
.SYNOPSIS
    Compare two Windows Update history CSV snapshots.
.DESCRIPTION
    Compares baseline and current CSV snapshots (from manage-windows-updates.ps1
    -Action GetHistory) to identify newly observed entries and dropped entries.
.PARAMETER BaselineCsv
    Path to the older history CSV snapshot.
.PARAMETER CurrentCsv
    Path to the newer history CSV snapshot.
.PARAMETER OutputJson
    Path for JSON findings output.
.PARAMETER OutputCsv
    Path for CSV findings output.
.EXAMPLE
    pwsh ./windows/updates/compare-windows-update-history.ps1 -BaselineCsv .\history-1.csv -CurrentCsv .\history-2.csv
#>
[CmdletBinding()]
param(
	[Parameter(Mandatory)]
	[string]$BaselineCsv,
	[Parameter(Mandatory)]
	[string]$CurrentCsv,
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'compare-windows-update-history/windows-update-history-drift.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'compare-windows-update-history/windows-update-history-drift.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

if (-not (Test-Path -LiteralPath $BaselineCsv)) {
	throw "Baseline CSV not found: $BaselineCsv"
}
if (-not (Test-Path -LiteralPath $CurrentCsv)) {
	throw "Current CSV not found: $CurrentCsv"
}

function Get-EntryKey {
	param([object]$Entry)
	return ('{0}|{1}|{2}|{3}' -f [string]$Entry.Date, [string]$Entry.Title, [string]$Entry.Operation, [string]$Entry.ResultCode)
}

$baseline = @(Import-Csv -LiteralPath $BaselineCsv)
$current = @(Import-Csv -LiteralPath $CurrentCsv)

$baselineByKey = @{}
foreach ($entry in $baseline) {
	$baselineByKey[(Get-EntryKey -Entry $entry)] = $entry
}
$currentByKey = @{}
foreach ($entry in $current) {
	$currentByKey[(Get-EntryKey -Entry $entry)] = $entry
}

$allKeys = @($baselineByKey.Keys + $currentByKey.Keys | Sort-Object -Unique)
$findings = foreach ($key in $allKeys) {
	$oldEntry = $baselineByKey[$key]
	$newEntry = $currentByKey[$key]

	if ($null -eq $oldEntry -and $null -ne $newEntry) {
		[PSCustomObject]@{
			DriftType  = 'Added'
			Date       = [string]$newEntry.Date
			Title      = [string]$newEntry.Title
			Operation  = [string]$newEntry.Operation
			ResultCode = [string]$newEntry.ResultCode
		}
		continue
	}

	if ($null -ne $oldEntry -and $null -eq $newEntry) {
		[PSCustomObject]@{
			DriftType  = 'Removed'
			Date       = [string]$oldEntry.Date
			Title      = [string]$oldEntry.Title
			Operation  = [string]$oldEntry.Operation
			ResultCode = [string]$oldEntry.ResultCode
		}
	}
}

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'compare-windows-update-history'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	BaselineCsv   = (Resolve-Path -LiteralPath $BaselineCsv).Path
	CurrentCsv    = (Resolve-Path -LiteralPath $CurrentCsv).Path
	Summary       = [PSCustomObject]@{
		BaselineEntries = $baseline.Count
		CurrentEntries  = $current.Count
		Added           = @($findings | Where-Object DriftType -EQ 'Added').Count
		Removed         = @($findings | Where-Object DriftType -EQ 'Removed').Count
	}
	Findings      = @($findings)
}

$result | ConvertTo-Json -Depth 7 | Set-Content -Path $OutputJson -Encoding UTF8
@($findings) | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

Write-Host "Windows Update history drift exported to $OutputJson and $OutputCsv" -ForegroundColor Green
@($findings) | Sort-Object DriftType, Date -Descending | Format-Table -AutoSize DriftType, Date, Operation, ResultCode, Title
