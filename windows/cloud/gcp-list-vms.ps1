<#
.SYNOPSIS
    List Google Cloud VMs in a project.
.DESCRIPTION
    Uses gcloud CLI to enumerate Compute Engine VMs, exports details to CSV.
.PARAMETER Project
    GCP project ID.
.PARAMETER OutputCsv
    Path to export results.
#>
param(
	[string]$Project,
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'gcp-list-vms/gcp-vm-list.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

$vms = gcloud compute instances list --project $Project --format=json | ConvertFrom-Json
$results = $vms | Select-Object name, zone, status, machineType, networkInterfaces
$results | Format-Table -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
