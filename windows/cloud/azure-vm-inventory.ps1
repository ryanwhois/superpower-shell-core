<#
.SYNOPSIS
    Inventory Azure VMs and their properties.
.DESCRIPTION
    Uses Azure CLI to list VMs, exports details to CSV.
.PARAMETER SubscriptionId
    Azure subscription ID.
.PARAMETER OutputCsv
    Path to export results.
#>
param(
	[string]$SubscriptionId,
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'azure-vm-inventory/azure-vm-inventory.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

$vms = az vm list --subscription $SubscriptionId --show-details | ConvertFrom-Json
$results = $vms | Select-Object name, resourceGroup, location, powerState, osType, publicIps, privateIps
$results | Format-Table -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
