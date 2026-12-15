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
		[string]$Recommendation = ''
	)

	$script:findings += [PSCustomObject]@{
		Section        = $Section
		Item           = $Item
		Status         = $Status
		Details        = $Details
		Recommendation = $Recommendation
	}
}

$metadata = [ordered]@{
	ComputerName = { $env:COMPUTERNAME }
	OSVersion = { [Environment]::OSVersion.VersionString }
	PowerShellVersion = { $PSVersionTable.PSVersion.ToString() }
}
foreach ($item in $metadata.Keys) {
	try {
		$value = & $metadata[$item]
		if ([string]::IsNullOrWhiteSpace($value)) { throw "No value returned for $item." }
		$status = if ($item -eq 'ComputerName') { 'OK' } else { 'INFO' }
		Add-Finding -Section Host -Item $item -Status $status -Details $value
	}
	catch {
		Add-Finding -Section Host -Item $item -Status ERROR -Details $_.Exception.Message
	}
}

try {
	$profiles = @(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop)
	if (!$profiles.Count) { throw 'ActiveStore returned no firewall profiles.' }
	foreach ($profile in $profiles) {
		$status = switch ([string]$profile.Enabled) {
			'True' { 'OK' }
			'False' { 'WARNING' }
			default { 'SKIPPED' }
		}
		$details = "PolicyStore=ActiveStore; Enabled=$($profile.Enabled); DefaultInboundAction=$($profile.DefaultInboundAction); DefaultOutboundAction=$($profile.DefaultOutboundAction)"
		$advice = if ($status -eq 'WARNING') { 'Review the disabled firewall profile.' } else { '' }
		Add-Finding -Section Firewall -Item $profile.Name -Status $status -Details $details -Recommendation $advice
	}
}
catch {
	Add-Finding -Section Firewall -Item 'Profile State' -Status SKIPPED -Details $_.Exception.Message
}

try {
	$defender = Get-MpComputerStatus -ErrorAction Stop
	$mode = $defender.AMRunningMode
	$av = $defender.AntivirusEnabled
	$realTime = $defender.RealTimeProtectionEnabled
	if (!$mode -or $av -isnot [bool] -or $realTime -isnot [bool]) { throw 'Incomplete Defender protection status.' }
	$status = if ($mode -ne 'Normal') { 'INFO' } elseif ($av -and $realTime) { 'OK' } else { 'WARNING' }
	$advice = if ($status -ne 'OK') { 'Verify the intended antivirus provider and its real-time coverage.' } else { '' }
	Add-Finding -Section Defender -Item Protection -Status $status -Details "AMRunningMode=$mode; AntivirusEnabled=$av; RealTimeProtectionEnabled=$realTime" -Recommendation $advice
}
catch {
	Add-Finding -Section Defender -Item Protection -Status SKIPPED -Details $_.Exception.Message
}

try {
	$socketCount = @(Get-NetTCPConnection -State Listen -ErrorAction Stop).Count
	Add-Finding -Section 'Network' -Item 'ListeningSockets' -Status 'INFO' -Details "Listening TCP sockets: $socketCount" -Recommendation 'Review exposed services and bind addresses.'
}
catch {
	Add-Finding -Section 'Network' -Item 'ListeningSockets' -Status 'SKIPPED' -Details $_.Exception.Message -Recommendation 'Run where NetTCPConnection cmdlets are available.'
}

$services = @('WinDefend', 'EventLog', 'MpsSvc', 'WinRM')
foreach ($serviceName in $services) {
	try {
		$service = Get-Service -Name $serviceName -ErrorAction Stop
		$status = if ($serviceName -eq 'WinRM') { 'INFO' } elseif ($service.Status -eq 'Running') { 'OK' } else { 'WARNING' }
		$advice = if ($status -eq 'WARNING') { 'Review the expected service state for this computer.' } else { '' }
		Add-Finding -Section 'Service' -Item $serviceName -Status $status -Details "State=$($service.Status); StartType=$($service.StartType)" -Recommendation $advice
	}
	catch {
		Add-Finding -Section 'Service' -Item $serviceName -Status 'SKIPPED' -Details $_.Exception.Message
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
