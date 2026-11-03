<#
.SYNOPSIS
    Export a compact summary of currently pending Windows updates.
.DESCRIPTION
    Queries the Windows Update COM search API for pending software updates and
    emits grouped summary artifacts suitable for trend reporting.
.PARAMETER Criteria
    Windows Update search criteria expression.
.PARAMETER OutputJson
    Path for JSON findings output.
.PARAMETER OutputCsv
    Path for CSV findings output.
.EXAMPLE
    pwsh ./windows/updates/export-windows-update-pending-summary.ps1
#>
[CmdletBinding()]
param(
	[string]$Criteria = "IsInstalled=0 and Type='Software'",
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'export-windows-update-pending-summary/windows-update-pending-summary.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'export-windows-update-pending-summary/windows-update-pending-summary.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

$session = New-Object -ComObject Microsoft.Update.Session
$searcher = $session.CreateUpdateSearcher()
$searchResult = $searcher.Search($Criteria)
$updates = @()
for ($i = 0; $i -lt $searchResult.Updates.Count; $i++) {
	$updates += $searchResult.Updates.Item($i)
}

$breakdown = @(
	$updates |
		Group-Object { if ([string]::IsNullOrWhiteSpace($_.MsrcSeverity)) { 'Unknown' } else { $_.MsrcSeverity } } |
		Sort-Object Name |
		ForEach-Object {
			[PSCustomObject]@{
				Group = 'MsrcSeverity'
				Name  = $_.Name
				Count = $_.Count
			}
		}
) + @(
	$updates |
		Group-Object { if ($_.IsMandatory) { 'Mandatory' } else { 'Optional' } } |
		Sort-Object Name |
		ForEach-Object {
			[PSCustomObject]@{
				Group = 'Mandatory'
				Name  = $_.Name
				Count = $_.Count
			}
		}
)

if ($updates.Count -gt 0) {
	$sizeMeasure = $updates | Measure-Object -Property MaxDownloadSize -Sum
	$totalSizeBytes = if ($null -ne $sizeMeasure.Sum) { [double]$sizeMeasure.Sum } else { 0 }
}
else {
	$totalSizeBytes = 0
}

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'export-windows-update-pending-summary'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Criteria      = $Criteria
	Summary       = [PSCustomObject]@{
		PendingUpdates           = $updates.Count
		EstimatedDownloadSizeMB  = [math]::Round(($totalSizeBytes / 1MB), 2)
		RebootRequiredCandidates = @($updates | Where-Object { $_.RebootRequired }).Count
	}
	Breakdown     = @($breakdown)
}

$result | ConvertTo-Json -Depth 7 | Set-Content -Path $OutputJson -Encoding UTF8
$breakdown | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

Write-Host "Windows Update pending summary exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$breakdown | Format-Table -AutoSize Group, Name, Count
