<#
.SYNOPSIS
    Inventory Azure Storage accounts and containers.
.DESCRIPTION
    Uses Azure CLI to list storage accounts and containers, exports details to CSV.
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
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'azure-storage-inventory/azure-storage-inventory.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

$accounts = az storage account list --subscription $SubscriptionId | ConvertFrom-Json
$results = @()
foreach ($acct in $accounts) {
	$containers = az storage container list --account-name $acct.name --auth-mode login | ConvertFrom-Json
	foreach ($c in $containers) {
		$results += [PSCustomObject]@{
			Account       = $acct.name
			Container     = $c.name
			Location      = $acct.location
			ResourceGroup = $acct.resourceGroup
		}
	}
}
$results | Format-Table -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
