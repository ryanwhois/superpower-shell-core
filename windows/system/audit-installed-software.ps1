<#
.SYNOPSIS
    Audit installed software and versions on Windows.
.DESCRIPTION
    Enumerates installed programs from registry and WMI, outputs to console and CSV.
.PARAMETER OutputCsv
    Path to export results.
.PARAMETER OutputCoverageJson
    Optional per-source collection receipt for a local investigation.
#>
param(
	[string]$OutputCsv = $null,
	[string]$OutputCoverageJson
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'audit-installed-software/installed-software.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)
$coverage = [Collections.Generic.List[object]]::new()
function Add-SourceCoverage($Name, $Items, $Problems) {
	$problemsToReport = @($Problems | Where-Object {
		$null -ne $_ -and $_.Exception -isnot [Management.Automation.ItemNotFoundException]
	})
	$denied = @($problemsToReport | Where-Object {
		$_.Exception -is [UnauthorizedAccessException] -or $_.CategoryInfo.Category -in 'PermissionDenied','SecurityError'
	})
	$status = if ($problemsToReport.Count -and $Items.Count) { 'Partial' }
		elseif ($denied.Count -gt 0 -and $denied.Count -eq $problemsToReport.Count) { 'Denied' }
		elseif ($problemsToReport.Count) { 'Failed' }
		elseif ($Items.Count) { 'Completed' } else { 'Empty' }
	$coverage.Add([pscustomobject]@{Source=$Name; Status=$status; Count=$Items.Count})
}

$regPaths = @(
	'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
	'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
	'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
)
$results = @()
foreach ($path in $regPaths) {
	$providerProblems = @()
	$items = @(Get-ItemProperty -Path $path -ErrorAction SilentlyContinue -ErrorVariable providerProblems)
	Add-SourceCoverage $path $items $providerProblems
	foreach ($item in $items) {
		$displayName = $item.PSObject.Properties['DisplayName']?.Value
		if ($displayName) {
			$results += [PSCustomObject]@{
				Name        = $displayName
				Version     = $item.PSObject.Properties['DisplayVersion']?.Value
				Publisher   = $item.PSObject.Properties['Publisher']?.Value
				InstallDate = $item.PSObject.Properties['InstallDate']?.Value
				Source      = 'Registry'
			}
		}
	}
}
# Add WMI Results
$providerProblems = @()
$wmi = @(if (-not $OutputCoverageJson -and $PSVersionTable.PSEdition -eq 'Desktop' -and (Get-Command Get-WmiObject -ErrorAction SilentlyContinue)) {
	@(Get-WmiObject -Class Win32_Product -ErrorAction SilentlyContinue -ErrorVariable providerProblems)
}
else {
	@()
})
if ($providerProblems.Count -or $wmi.Count) { Add-SourceCoverage 'Win32_Product' $wmi $providerProblems }
foreach ($app in $wmi) {
	$results += [PSCustomObject]@{
		Name        = $app.Name
		Version     = $app.Version
		Publisher   = $app.Vendor
		InstallDate = $app.InstallDate
		Source      = 'WMI'
	}
}
$results | Sort-Object Name | Format-Table -AutoSize
$results | Export-Csv -LiteralPath $OutputCsv -NoTypeInformation
$usable = @($coverage | Where-Object Status -In 'Completed','Empty')
$unavailable = @($coverage | Where-Object Status -NotIn 'Completed','Empty')
$status = if (-not $unavailable.Count) { if ($results.Count) { 'Completed' } else { 'Empty' } }
	elseif ($usable.Count -or 'Partial' -in $coverage.Status) { 'Partial' }
	elseif (@($unavailable | Where-Object Status -ne 'Denied').Count -eq 0) { 'Denied' } else { 'Failed' }
if ($OutputCoverageJson) {
	@{SchemaVersion='1.0'; Status=$status; Records=$results.Count; Sources=$coverage.ToArray()} |
		ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $OutputCoverageJson -Encoding utf8
}
if ($unavailable.Count) {
	Write-Warning "Software inventory $status. $($unavailable.Count) source(s) unavailable or partial."
	if (-not $OutputCoverageJson -and $status -in 'Failed','Denied') { throw "Software inventory $status." }
}
