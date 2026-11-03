<#
.SYNOPSIS
    Audit AWS IAM users for MFA and last activity.
.DESCRIPTION
    Uses AWS CLI to list IAM users, checks MFA status and last activity, exports to CSV.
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
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'aws-iam-user-audit/aws-iam-user-audit.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

$users = aws iam list-users | ConvertFrom-Json
$results = @()
foreach ($user in $users.Users) {
	$mfa = aws iam list-mfa-devices --user-name $user.UserName | ConvertFrom-Json
	$last = aws iam get-user --user-name $user.UserName | ConvertFrom-Json
	$results += [PSCustomObject]@{
		UserName     = $user.UserName
		MFAEnabled   = ($mfa.MFADevices.Count -gt 0)
		LastActivity = $last.User.PasswordLastUsed
	}
}
$results | Format-Table -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
