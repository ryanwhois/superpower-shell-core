<#
.SYNOPSIS
    Audit Azure AD users for MFA and last login.
.DESCRIPTION
    Uses AzureAD module to list users, checks MFA status and last login, exports to CSV.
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
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'azure-ad-user-audit/azure-ad-user-audit.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

Connect-AzureAD | Out-Null
$users = Get-AzureADUser -All $true
$results = @()
foreach ($user in $users) {
	$mfa = (Get-AzureADUserAuthenticationMethods -ObjectId $user.ObjectId | Where-Object { $_.Type -eq 'MicrosoftAuthenticator' })
	$lastLogin = $user.LastLogonDateTime
	$results += [PSCustomObject]@{
		UserPrincipalName = $user.UserPrincipalName
		MFAEnabled        = [bool]$mfa
		LastLogin         = $lastLogin
	}
}
$results | Format-Table -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
