<#
.SYNOPSIS
    Audit Windows Firewall profile posture.
.DESCRIPTION
    Summarizes domain, private, and public firewall profiles, including enabled state,
    logging posture, and notable settings that influence exposure.
.PARAMETER OutputJson
    Path to the JSON report.
.PARAMETER OutputCsv
    Path to the CSV report.
.EXAMPLE
    .\windows\firewall\audit-firewall-profile.ps1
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'audit-firewall-profile/windows-firewall-profile-audit.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'audit-firewall-profile/windows-firewall-profile-audit.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

function Get-UtcStamp {
	return [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
}

function Get-LoggingPosture {
	param($Profile)

	if ($Profile.Enabled -eq $false) {
		return 'DisabledProfile'
	}

	if (-not $Profile.LogAllowed -and -not $Profile.LogBlocked) {
		return 'NoTrafficLogging'
	}

	if ($Profile.LogAllowed -and $Profile.LogBlocked) {
		return 'AllowedAndBlockedLogging'
	}

	if ($Profile.LogBlocked) {
		return 'BlockedOnlyLogging'
	}

	if ($Profile.LogAllowed) {
		return 'AllowedOnlyLogging'
	}

	return 'UnknownLogging'
}

function Get-OpenSettings {
	param($Profile)

	$items = @()

	if ($Profile.Enabled -eq $false) {
		$items += 'FirewallDisabled'
	}

	if ($Profile.DefaultInboundAction -eq 'Allow') {
		$items += 'DefaultInboundAllow'
	}

	if ($Profile.DefaultOutboundAction -eq 'Allow') {
		$items += 'DefaultOutboundAllow'
	}

	if ($Profile.AllowInboundRules) {
		$items += 'AllowInboundRules'
	}

	if ($Profile.AllowLocalFirewallRules) {
		$items += 'AllowLocalFirewallRules'
	}

	if ($Profile.AllowUnicastResponseToMulticast) {
		$items += 'AllowUnicastResponseToMulticast'
	}

	if ($Profile.NotifyOnListen) {
		$items += 'NotifyOnListenEnabled'
	}

	if (-not $Profile.LogAllowed -and -not $Profile.LogBlocked) {
		$items += 'LoggingDisabled'
	}

	return [string]([string]::Join('; ', $items))
}

function Get-RiskLevel {
	param($Profile)

	if ($Profile.Enabled -eq $false) {
		return 'High'
	}

	if ($Profile.DefaultInboundAction -eq 'Allow') {
		return 'High'
	}

	if (-not $Profile.LogAllowed -and -not $Profile.LogBlocked) {
		return 'Medium'
	}

	if ($Profile.AllowInboundRules -or $Profile.AllowLocalFirewallRules) {
		return 'Medium'
	}

	return 'Low'
}

$profiles = @()
try {
	$profiles = @(Get-NetFirewallProfile -ErrorAction Stop)
}
catch {
	Write-Warning "Unable to query firewall profiles: $($_.Exception.Message)"
}

$records = foreach ($profile in $profiles) {
	[PSCustomObject]@{
		Name                            = [string]$profile.Name
		Enabled                         = [bool]$profile.Enabled
		DefaultInboundAction            = [string]$profile.DefaultInboundAction
		DefaultOutboundAction           = [string]$profile.DefaultOutboundAction
		AllowInboundRules               = [bool]$profile.AllowInboundRules
		AllowLocalFirewallRules         = [bool]$profile.AllowLocalFirewallRules
		AllowLocalIPsecRules            = [bool]$profile.AllowLocalIPsecRules
		AllowUnicastResponseToMulticast = [bool]$profile.AllowUnicastResponseToMulticast
		NotifyOnListen                  = [bool]$profile.NotifyOnListen
		LogAllowed                      = [bool]$profile.LogAllowed
		LogBlocked                      = [bool]$profile.LogBlocked
		LogFileName                     = [string]$profile.LogFileName
		LogMaxSizeKilobytes             = [int]$profile.LogMaxSizeKilobytes
		LoggingPosture                  = Get-LoggingPosture -Profile $profile
		OpenSettings                    = Get-OpenSettings -Profile $profile
		RiskLevel                       = Get-RiskLevel -Profile $profile
	}
}

$summary = [PSCustomObject]@{
	ComputerName               = $env:COMPUTERNAME
	TotalProfiles              = [int]$records.Count
	EnabledProfiles            = [int](@($records | Where-Object Enabled -EQ $true).Count)
	DisabledProfiles           = [int](@($records | Where-Object Enabled -EQ $false).Count)
	ProfilesWithLogging        = [int](@($records | Where-Object { $_.LogAllowed -or $_.LogBlocked }).Count)
	ProfilesWithoutLogging     = [int](@($records | Where-Object { -not $_.LogAllowed -and -not $_.LogBlocked }).Count)
	ProfilesAllowingInbound    = [int](@($records | Where-Object DefaultInboundAction -EQ 'Allow').Count)
	ProfilesAllowingLocalRules = [int](@($records | Where-Object AllowLocalFirewallRules -EQ $true).Count)
}

$result = [PSCustomObject]@{
	schemaVersion = '1.0'
	tool          = 'audit-firewall-profile'
	generatedAt   = Get-UtcStamp
	computerName  = $env:COMPUTERNAME
	summary       = $summary
	findings      = $records
}

$result | ConvertTo-Json -Depth 6 | Set-Content -Path $OutputJson -Encoding utf8
$records | Export-Csv -Path $OutputCsv -NoTypeInformation

Write-Host "Firewall profile audit exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$records |
	Select-Object Name, Enabled, DefaultInboundAction, DefaultOutboundAction, LoggingPosture, RiskLevel, OpenSettings |
	Format-Table -AutoSize
