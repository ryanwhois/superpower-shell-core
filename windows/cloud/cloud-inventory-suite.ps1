<#
.SYNOPSIS
    Export selected provider inventories into a new run directory.
.DESCRIPTION
    Inspects AWS EC2, Azure resources and GCP compute instances through their installed CLIs.
    Each selected provider has an explicit scope and a separate JSON receipt.
.PARAMETER Provider
    One or more providers to inspect: AWS, Azure or GCP.
.PARAMETER AwsProfile
    AWS CLI profile for the selected account.
.PARAMETER AwsRegion
    EC2 region to inspect.
.PARAMETER SubscriptionId
    Azure subscription GUID to inspect.
.PARAMETER ResourceGroup
    Optional group within the selected Azure subscription.
.PARAMETER Project
    Google Cloud project ID to inspect.
.PARAMETER OutputDirectory
    A new directory for this run. By default a unique directory is created under the SPS output root.
#>
[CmdletBinding()]
param(
    [Alias('Providers')][ValidateSet('AWS','Azure','GCP')][string[]]$Provider,
    [ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9_.-]*$')][string]$AwsProfile,
    [ValidatePattern('^[a-z0-9]+(-[a-z0-9]+)+$')][string]$AwsRegion,
    [guid]$SubscriptionId = [guid]::Empty,
    [ValidatePattern('^[\p{L}\p{Nd}_.-]+$')][string]$ResourceGroup,
    [ValidatePattern('^[a-z][a-z0-9-]{4,28}[a-z0-9]$')][string]$Project,
    [string]$OutputDirectory
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) { throw "Shared tool runtime not found: $toolRuntimePath" }
. (Resolve-Path -LiteralPath $toolRuntimePath)
. (Join-Path (Split-Path -Parent $toolRuntimePath) 'cloud-inventory.ps1')
if (-not $OutputDirectory) { $OutputDirectory = Resolve-SpsToolOutputPath -RelativePath ("cloud-inventory/" + [guid]::NewGuid().ToString('N')) }
Initialize-SpsTool -ScriptPath $PSCommandPath
$inventory = Invoke-SpsScopedCloudInventory -Provider $Provider -AwsProfile $AwsProfile -AwsRegion $AwsRegion -SubscriptionId $SubscriptionId -ResourceGroup $ResourceGroup -Project $Project -Directory $OutputDirectory
$inventory
if ($inventory.Status -ne 'Completed') { throw "Cloud inventory $($inventory.Status). See $OutputDirectory/inventory.json." }
