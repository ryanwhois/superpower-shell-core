<#
.SYNOPSIS
    Export a compact Windows Update history posture summary.
.DESCRIPTION
    Reads recent Windows Update history from the Microsoft.Update COM API and
    produces machine-readable JSON and CSV summary artifacts for reporting.
.PARAMETER MaxEntries
    Maximum number of most recent history entries to process.
.PARAMETER OutputJson
    Path for JSON findings output.
.PARAMETER OutputCsv
    Path for CSV findings output.
.EXAMPLE
    pwsh ./windows/updates/export-windows-update-history-summary.ps1 -MaxEntries 200
#>
[CmdletBinding()]
param(
	[int]$MaxEntries = 100,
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'export-windows-update-history-summary/windows-update-history-summary.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'export-windows-update-history-summary/windows-update-history-summary.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

function Convert-UpdateResultCode {
	param([int]$Code)

	switch ($Code) {
		0 { return 'NotStarted' }
		1 { return 'InProgress' }
		2 { return 'Succeeded' }
		3 { return 'SucceededWithErrors' }
		4 { return 'Failed' }
		5 { return 'Aborted' }
		default { return "Unknown:$Code" }
	}
}

function Convert-UpdateOperation {
	param([int]$Operation)

	switch ($Operation) {
		1 { return 'Installation' }
		2 { return 'Uninstallation' }
		default { return "Unknown:$Operation" }
	}
}

$session = New-Object -ComObject Microsoft.Update.Session
$searcher = $session.CreateUpdateSearcher()
$historyCount = $searcher.GetTotalHistoryCount()
$entryCount = [Math]::Min($historyCount, [Math]::Max(1, $MaxEntries))
$history = @($searcher.QueryHistory(0, $entryCount))

$findings = foreach ($entry in $history) {
	[PSCustomObject]@{
		Date       = [DateTime]$entry.Date
		Title      = [string]$entry.Title
		Operation  = Convert-UpdateOperation -Operation ([int]$entry.Operation)
		ResultCode = Convert-UpdateResultCode -Code ([int]$entry.ResultCode)
	}
}

$resultBreakdown = @(
	$findings |
		Group-Object ResultCode |
		Sort-Object Name |
		ForEach-Object {
			[PSCustomObject]@{
				Group = 'ResultCode'
				Name  = $_.Name
				Count = $_.Count
			}
		}
) + @(
	$findings |
		Group-Object Operation |
		Sort-Object Name |
		ForEach-Object {
			[PSCustomObject]@{
				Group = 'Operation'
				Name  = $_.Name
				Count = $_.Count
			}
		}
)

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'export-windows-update-history-summary'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Summary       = [PSCustomObject]@{
		TotalHistoryEntriesOnHost = $historyCount
		ProcessedEntries          = $entryCount
		FailureEntries            = @($findings | Where-Object ResultCode -EQ 'Failed').Count
		AbortedEntries            = @($findings | Where-Object ResultCode -EQ 'Aborted').Count
	}
	Breakdown     = @($resultBreakdown)
}

$result | ConvertTo-Json -Depth 7 | Set-Content -Path $OutputJson -Encoding UTF8
$resultBreakdown | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

Write-Host "Windows Update history summary exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$resultBreakdown | Format-Table -AutoSize Group, Name, Count
