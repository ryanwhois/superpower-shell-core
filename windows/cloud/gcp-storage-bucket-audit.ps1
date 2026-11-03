<#
.SYNOPSIS
    Audit GCP storage buckets for public access and encryption.
.DESCRIPTION
    Uses gcloud CLI to list buckets, checks for public access and encryption, exports to CSV.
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
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'gcp-storage-bucket-audit/gcp-storage-bucket-audit.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

$buckets = gcloud storage buckets list --project $Project --format=json | ConvertFrom-Json
$results = @()
foreach ($bucket in $buckets) {
	$acl = gcloud storage buckets get-iam-policy $bucket.name --project $Project --format=json | ConvertFrom-Json
	$public = $acl.bindings | Where-Object { $_.members -contains 'allUsers' }
	$encrypted = $null -ne $bucket.encryption
	$results += [PSCustomObject]@{
		Bucket    = $bucket.name
		Public    = [bool]$public
		Encrypted = $encrypted
	}
}
$results | Format-Table -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
