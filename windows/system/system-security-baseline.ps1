<#
.SYNOPSIS
    Collect a compact Windows system security baseline.
.DESCRIPTION
    Captures host, firewall, socket, and critical service posture with bounded,
    read-only checks comparable to Linux system security baseline coverage.
.PARAMETER OutputJson
    Path to export JSON output.
.PARAMETER OutputCsv
    Path to export CSV output.
.EXAMPLE
    pwsh ./windows/system/system-security-baseline.ps1 -OutputCsv windows-system-security-baseline.csv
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'system-security-baseline/windows-system-security-baseline.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'system-security-baseline/windows-system-security-baseline.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

$findings = @()

<#
.SYNOPSIS
    Appends one baseline finding row.
#>
function Add-Finding {
	param(
		[Parameter(Mandatory)] [string]$Section,
		[Parameter(Mandatory)] [string]$Item,
		[Parameter(Mandatory)] [string]$Status,
		[Parameter(Mandatory)] [string]$Details,
		[Parameter(Mandatory)] [string]$Recommendation
	)

	$script:findings += [PSCustomObject]@{
		Section        = $Section
		Item           = $Item
		Status         = $Status
		Details        = $Details
		Recommendation = $Recommendation
	}
}

try {
	Add-Finding -Section 'Host' -Item 'ComputerName' -Status 'OK' -Details $env:COMPUTERNAME -Recommendation ''
	Add-Finding -Section 'Host' -Item 'OSVersion' -Status 'INFO' -Details ([System.Environment]::OSVersion.VersionString) -Recommendation ''
	Add-Finding -Section 'Host' -Item 'PowerShellVersion' -Status 'INFO' -Details $PSVersionTable.PSVersion.ToString() -Recommendation 'Prefer PowerShell 7+ for consistent script behavior.'
}
catch {
	Add-Finding -Section 'Host' -Item 'Host Metadata' -Status 'ERROR' -Details $_.Exception.Message -Recommendation 'Review host runtime access for baseline collection.'
}

try {
	$profiles = @(Get-NetFirewallProfile -ErrorAction Stop)
	foreach ($profile in $profiles) {
		$status = if ($profile.Enabled) { 'OK' } else { 'WARNING' }
		Add-Finding -Section 'Firewall' -Item $profile.Name -Status $status -Details "Enabled=$($profile.Enabled); DefaultInboundAction=$($profile.DefaultInboundAction); DefaultOutboundAction=$($profile.DefaultOutboundAction)" -Recommendation 'Enable firewall profiles and restrict inbound defaults where possible.'
	}
}
catch {
	Add-Finding -Section 'Firewall' -Item 'Profile State' -Status 'SKIPPED' -Details $_.Exception.Message -Recommendation 'Run on Windows host with NetSecurity cmdlets available.'
}

try {
	$socketCount = @(Get-NetTCPConnection -State Listen -ErrorAction Stop).Count
	Add-Finding -Section 'Network' -Item 'ListeningSockets' -Status 'INFO' -Details "Listening TCP sockets: $socketCount" -Recommendation 'Review exposed services and bind addresses.'
}
catch {
	Add-Finding -Section 'Network' -Item 'ListeningSockets' -Status 'SKIPPED' -Details $_.Exception.Message -Recommendation 'Run where NetTCPConnection cmdlets are available.'
}

$criticalServices = @('WinDefend', 'EventLog', 'MpsSvc', 'WinRM')
foreach ($serviceName in $criticalServices) {
	try {
		$service = Get-Service -Name $serviceName -ErrorAction Stop
		$status = if ($service.Status -eq 'Running') { 'OK' } else { 'WARNING' }
		Add-Finding -Section 'Service' -Item $serviceName -Status $status -Details "State=$($service.Status); StartType=$($service.StartType)" -Recommendation 'Investigate stopped critical security and telemetry services.'
	}
	catch {
		Add-Finding -Section 'Service' -Item $serviceName -Status 'SKIPPED' -Details 'Service not present on this host.' -Recommendation 'No action required unless service is expected.'
	}
}

$report = [ordered]@{
	SchemaVersion = '1.0'
	Tool          = 'system-security-baseline'
	GeneratedAt   = [DateTime]::UtcNow.ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Summary       = [ordered]@{
		TotalFindings = @($findings).Count
		OK            = @($findings | Where-Object Status -EQ 'OK').Count
		Warning       = @($findings | Where-Object Status -EQ 'WARNING').Count
		Info          = @($findings | Where-Object Status -EQ 'INFO').Count
		Skipped       = @($findings | Where-Object Status -EQ 'SKIPPED').Count
		Error         = @($findings | Where-Object Status -EQ 'ERROR').Count
	}
	Findings      = $findings
}

$findings | Export-Csv -Path $OutputCsv -NoTypeInformation
$report | ConvertTo-Json -Depth 7 | Set-Content -Path $OutputJson -Encoding utf8
Write-Host "System security baseline exported to $OutputJson and $OutputCsv" -ForegroundColor Green
