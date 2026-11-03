<#
.SYNOPSIS
    Audit GCP IAM users and their roles.
.DESCRIPTION
    Uses gcloud CLI to list IAM users and their roles, exports to CSV.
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
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'gcp-iam-user-audit/gcp-iam-user-audit.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

$members = gcloud projects get-iam-policy $Project --format=json | ConvertFrom-Json
$results = @()
foreach ($binding in $members.bindings) {
	foreach ($member in $binding.members) {
		$results += [PSCustomObject]@{
			Member = $member
			Role   = $binding.role
		}
	}
}
$results | Format-Table -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
