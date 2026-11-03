<#
.SYNOPSIS
    Inventory DNS zones and records across Azure, AWS, and GCP.
.DESCRIPTION
    Uses CLI tools to enumerate DNS zones and records, exports to CSV.
.PARAMETER Provider
    Cloud provider: Azure, AWS, or GCP.
.PARAMETER OutputCsv
    Path to export results.
#>
param(
	[ValidateSet('Azure', 'AWS', 'GCP')][string]$Provider,
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'cloud-dns-inventory/cloud-dns-inventory.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

switch ($Provider) {
	'Azure' {
		$zones = az network dns zone list | ConvertFrom-Json
		$results = $zones | Select-Object name, resourceGroup, numberOfRecordSets
	}
	'AWS' {
		$zones = aws route53 list-hosted-zones | ConvertFrom-Json
		$results = $zones.HostedZones | Select-Object Name, Id, ResourceRecordSetCount
	}
	'GCP' {
		$zones = gcloud dns managed-zones list --format=json | ConvertFrom-Json
		$results = $zones | Select-Object name, dnsName, description
	}
}
$results | Format-Table -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
