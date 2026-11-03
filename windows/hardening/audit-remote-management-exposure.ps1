<#
.SYNOPSIS
    Audit remote-management exposure on Windows hosts.
.DESCRIPTION
    Reviews SSH/RDP/WinRM service state and listener exposure with bounded,
    read-only checks similar to Linux SSH exposure posture auditing.
.PARAMETER OutputJson
    Path to export the JSON report.
.PARAMETER OutputCsv
    Path to export the CSV report.
.EXAMPLE
    pwsh ./windows/hardening/audit-remote-management-exposure.ps1 -OutputJson windows-remote-management-exposure.json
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'audit-remote-management-exposure/windows-remote-management-exposure.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'audit-remote-management-exposure/windows-remote-management-exposure.csv' }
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
    Records one service posture check.
#>
function Test-ServicePosture {
	param(
		[Parameter(Mandatory)] [string]$ServiceName,
		[Parameter(Mandatory)] [string]$DisplayLabel,
		[Parameter(Mandatory)] [string]$Recommendation
	)

	try {
		$service = Get-Service -Name $ServiceName -ErrorAction Stop
		$status = if ($service.Status -eq 'Running') { 'WARNING' } else { 'INFO' }
		Add-Finding -Category 'Service' -Name $DisplayLabel -Status $status -Details "State=$($service.Status); StartType=$($service.StartType)" -Recommendation $Recommendation -Source 'Get-Service'
	}
	catch {
		Add-Finding -Category 'Service' -Name $DisplayLabel -Status 'SKIPPED' -Details 'Service not present on this host.' -Recommendation 'No action required unless this service should be installed.' -Source 'Get-Service'
	}
}

<#
.SYNOPSIS
    Audits listening sockets for remote-management ports.
#>
function Test-ListenerExposure {
	param(
		[Parameter(Mandatory)] [int]$Port,
		[Parameter(Mandatory)] [string]$ProtocolLabel,
		[Parameter(Mandatory)] [string]$Recommendation
	)

	try {
		$listeners = @(Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction Stop)
		if ($listeners.Count -eq 0) {
			Add-Finding -Category 'Exposure' -Name $ProtocolLabel -Status 'OK' -Details "No TCP listeners found on port $Port." -Recommendation $Recommendation -Source 'Get-NetTCPConnection'
			return
		}

		foreach ($listener in $listeners) {
			$isWildcard = $listener.LocalAddress -in @('0.0.0.0', '::')
			$status = if ($isWildcard) { 'WARNING' } else { 'INFO' }
			$details = "ListenAddress=$($listener.LocalAddress); LocalPort=$($listener.LocalPort); OwningProcess=$($listener.OwningProcess)"
			Add-Finding -Category 'Exposure' -Name $ProtocolLabel -Status $status -Details $details -Recommendation $Recommendation -Source 'Get-NetTCPConnection'
		}
	}
	catch {
		Add-Finding -Category 'Exposure' -Name $ProtocolLabel -Status 'SKIPPED' -Details $_.Exception.Message -Recommendation 'Run on Windows with NetTCP cmdlets available for listener posture.' -Source 'Get-NetTCPConnection'
	}
}

# Service Posture Collection
# Service state supplies exposure context even when no listener is currently
# observable, such as a stopped service configured to start automatically.
Test-ServicePosture -ServiceName 'sshd' -DisplayLabel 'OpenSSH Server' -Recommendation 'Disable SSH service if not required and enforce key-based authentication.'
Test-ServicePosture -ServiceName 'TermService' -DisplayLabel 'Remote Desktop Services' -Recommendation 'Restrict RDP exposure and require NLA/MFA controls.'
Test-ServicePosture -ServiceName 'WinRM' -DisplayLabel 'Windows Remote Management' -Recommendation 'Limit WinRM listeners to trusted networks and JEA/JIT controls.'

# Listener Exposure Collection
# Treat wildcard listeners as warnings while retaining interface-bound sockets
# as informational findings for operator review.
Test-ListenerExposure -Port 22 -ProtocolLabel 'SSH Listener' -Recommendation 'Expose SSH only on approved interfaces and scopes.'
Test-ListenerExposure -Port 3389 -ProtocolLabel 'RDP Listener' -Recommendation 'Constrain RDP to management networks or brokered access paths.'
Test-ListenerExposure -Port 5985 -ProtocolLabel 'WinRM HTTP Listener' -Recommendation 'Prefer HTTPS WinRM and restrict unencrypted listener surfaces.'
Test-ListenerExposure -Port 5986 -ProtocolLabel 'WinRM HTTPS Listener' -Recommendation 'Validate certificate hygiene and listener scope.'

# Report Assembly
# Derive every summary count from the normalized finding collection before the
# same collection is emitted to both CSV and JSON.
$report = [ordered]@{
	SchemaVersion = '1.0'
	Tool          = 'audit-remote-management-exposure'
	GeneratedAt   = [DateTime]::UtcNow.ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Summary       = [ordered]@{
		Findings = @($findings).Count
		OK       = @($findings | Where-Object Status -EQ 'OK').Count
		Warning  = @($findings | Where-Object Status -EQ 'WARNING').Count
		Info     = @($findings | Where-Object Status -EQ 'INFO').Count
		Skipped  = @($findings | Where-Object Status -EQ 'SKIPPED').Count
	}
	Findings      = $findings
}

# Artifact Export
$findings | Export-Csv -Path $OutputCsv -NoTypeInformation
$report | ConvertTo-Json -Depth 7 | Set-Content -Path $OutputJson -Encoding utf8
Write-Host "Remote-management exposure audit exported to $OutputJson and $OutputCsv" -ForegroundColor Green
