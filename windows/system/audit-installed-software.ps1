<#
.SYNOPSIS
    Audit installed software and versions on Windows.
.DESCRIPTION
    Enumerates installed programs from registry and WMI, outputs to console and CSV.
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
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'audit-installed-software/installed-software.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

$regPaths = @(
	'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
	'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
	'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
)
$results = @()
foreach ($path in $regPaths) {
	$items = Get-ItemProperty -Path $path -ErrorAction SilentlyContinue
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
$wmi = if ($PSVersionTable.PSEdition -eq 'Desktop' -and (Get-Command Get-WmiObject -ErrorAction SilentlyContinue)) {
	@(Get-WmiObject -Class Win32_Product -ErrorAction SilentlyContinue)
}
else {
	@()
}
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
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
