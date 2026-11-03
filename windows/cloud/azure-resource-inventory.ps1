<#
.SYNOPSIS
    Inventory Azure resources in a subscription or resource group.
.DESCRIPTION
    Uses Azure CLI to enumerate resources, exports details to CSV.
.PARAMETER SubscriptionId
    Azure subscription ID.
.PARAMETER ResourceGroup
    Optional resource group name.
.PARAMETER OutputCsv
    Path to export results.
#>
param(
	[string]$SubscriptionId,
	[string]$ResourceGroup,
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'azure-resource-inventory/azure-resource-inventory.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

# Keep operator inputs as argument values, never executable PowerShell source.
$azArguments = @('resource', 'list', '--output', 'json')
if ($SubscriptionId) { $azArguments += @('--subscription', $SubscriptionId) }
if ($ResourceGroup) { $azArguments += @('--resource-group', $ResourceGroup) }
$resourceJson = & az @azArguments
if ($LASTEXITCODE -ne 0) { throw "Azure CLI resource inventory failed with exit code $LASTEXITCODE." }
$resources = $resourceJson | ConvertFrom-Json
$results = $resources | Select-Object name, type, location, resourceGroup, id
$results | Format-Table -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
