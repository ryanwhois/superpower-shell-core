<#
.SYNOPSIS
    Audit Windows privilege assignment posture.
.DESCRIPTION
    Summarizes local administrative group membership and common risky local
    account posture to mirror Linux sudoers posture checks.
.PARAMETER OutputJson
    Path to export the JSON report.
.PARAMETER OutputCsv
    Path to export the CSV report.
.EXAMPLE
    pwsh ./windows/hardening/audit-privilege-assignment-posture.ps1 -OutputCsv windows-privilege-assignment-posture.csv
#>
param(
	[string]$OutputJson = $null,
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'audit-privilege-assignment-posture/windows-privilege-assignment-posture.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'audit-privilege-assignment-posture/windows-privilege-assignment-posture.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

$findings = @()

<#
.SYNOPSIS
    Appends a normalized finding row.
#>
function Add-Finding {
	param(
		[Parameter(Mandatory)] [string]$Category,
		[Parameter(Mandatory)] [string]$Name,
		[Parameter(Mandatory)] [string]$Status,
		[Parameter(Mandatory)] [string]$Details,
		[Parameter(Mandatory)] [string]$Recommendation,
		[Parameter(Mandatory)] [string]$Source
	)

	$script:findings += [PSCustomObject]@{
		Category       = $Category
		Name           = $Name
		Status         = $Status
		Details        = $Details
		Recommendation = $Recommendation
		Source         = $Source
	}
}

<#
.SYNOPSIS
    Enumerates local Administrators group members.
#>
function Test-LocalAdministrators {
	try {
		$members = @(Get-LocalGroupMember -Group 'Administrators' -ErrorAction Stop)
		if ($members.Count -eq 0) {
			Add-Finding -Category 'Privilege' -Name 'Local Administrators Group' -Status 'WARNING' -Details 'Administrators group has no visible members.' -Recommendation 'Verify local admin membership and account provisioning policy.' -Source 'Get-LocalGroupMember'
			return
		}

		foreach ($member in $members) {
			$status = if ($member.Name -match '(?i)domain admins|enterprise admins') { 'WARNING' } else { 'INFO' }
			Add-Finding -Category 'Privilege' -Name 'Local Administrators Group' -Status $status -Details "Member=$($member.Name); PrincipalSource=$($member.PrincipalSource)" -Recommendation 'Keep local admin scope minimal and justified.' -Source 'Get-LocalGroupMember'
		}
	}
	catch {
		Add-Finding -Category 'Privilege' -Name 'Local Administrators Group' -Status 'SKIPPED' -Details $_.Exception.Message -Recommendation 'Run with local account management cmdlets available.' -Source 'Get-LocalGroupMember'
	}
}

<#
.SYNOPSIS
    Reviews local account state for risky posture.
#>
function Test-LocalAccounts {
	try {
		$accounts = @(Get-LocalUser -ErrorAction Stop)
		foreach ($account in $accounts) {
			if (-not $account.Enabled) {
				continue
			}

			$isBuiltInAdmin = $account.Name -match '^(?i)administrator$'
			$status = if ($isBuiltInAdmin) { 'WARNING' } else { 'INFO' }
			$recommendation = if ($isBuiltInAdmin) {
				'Prefer disabling/renaming built-in Administrator and using dedicated privileged identities.'
			}
			else {
				'Review enabled local accounts against least-privilege policy.'
			}

			Add-Finding -Category 'Account' -Name $account.Name -Status $status -Details "Enabled=$($account.Enabled); PasswordExpires=$($account.PasswordExpires); LastLogon=$($account.LastLogon)" -Recommendation $recommendation -Source 'Get-LocalUser'
		}
	}
	catch {
		Add-Finding -Category 'Account' -Name 'Local User Inventory' -Status 'SKIPPED' -Details $_.Exception.Message -Recommendation 'Run with local account cmdlets available.' -Source 'Get-LocalUser'
	}
}

Test-LocalAdministrators
Test-LocalAccounts

$report = [ordered]@{
	SchemaVersion = '1.0'
	Tool          = 'audit-privilege-assignment-posture'
	GeneratedAt   = [DateTime]::UtcNow.ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Summary       = [ordered]@{
		Findings = @($findings).Count
		Warning  = @($findings | Where-Object Status -EQ 'WARNING').Count
		Info     = @($findings | Where-Object Status -EQ 'INFO').Count
		Skipped  = @($findings | Where-Object Status -EQ 'SKIPPED').Count
	}
	Findings      = $findings
}

$findings | Export-Csv -Path $OutputCsv -NoTypeInformation
$report | ConvertTo-Json -Depth 7 | Set-Content -Path $OutputJson -Encoding utf8
Write-Host "Privilege assignment posture audit exported to $OutputJson and $OutputCsv" -ForegroundColor Green
