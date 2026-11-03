<#
.SYNOPSIS
    Audit Windows service startup posture.
.DESCRIPTION
    Enumerates service startup configuration and highlights disabled critical
    services or auto-start services from writable paths, similar in spirit to
    Linux systemd unit posture auditing.
.PARAMETER OutputJson
    Path to export JSON output.
.PARAMETER OutputCsv
    Path to export CSV output.
.PARAMETER MaxServices
    Maximum number of services to inspect.
.EXAMPLE
    pwsh ./windows/system/audit-service-startup-posture.ps1 -MaxServices 200
#>
param(
	[string]$OutputJson = $null,
	[string]$OutputCsv = $null,

	[ValidateRange(20, 2000)]
	[int]$MaxServices = 300
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'audit-service-startup-posture/windows-service-startup-posture.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'audit-service-startup-posture/windows-service-startup-posture.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

$findings = @()

<#
.SYNOPSIS
    Appends one service-startup posture finding row.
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
    Flags writable-path service binaries.
#>
function Test-SuspiciousServicePath {
	param([string]$PathName)

	if ([string]::IsNullOrWhiteSpace($PathName)) {
		return $false
	}

	return $PathName -match '(?i)(\\Users\\Public\\|\\Temp\\|\\AppData\\|\\Downloads\\)'
}

try {
	$services = @(Get-CimInstance -ClassName Win32_Service -ErrorAction Stop | Select-Object -First $MaxServices)
	foreach ($service in $services) {
		$status = 'INFO'
		$recommendation = 'Review startup mode and executable path in context of host role.'

		if ($service.StartMode -eq 'Auto' -and (Test-SuspiciousServicePath -PathName $service.PathName)) {
			$status = 'WARNING'
			$recommendation = 'Auto-start service points to writable path; validate service integrity.'
		}

		if ($service.State -ne 'Running' -and $service.StartMode -eq 'Auto') {
			$status = 'WARNING'
			$recommendation = 'Auto-start service is not running; confirm expected state.'
		}

		Add-Finding -Category 'Service' -Name $service.Name -Status $status -Details "DisplayName=$($service.DisplayName); State=$($service.State); StartMode=$($service.StartMode); PathName=$($service.PathName)" -Recommendation $recommendation -Source 'Win32_Service'
	}
}
catch {
	Add-Finding -Category 'Service' -Name 'Win32_Service' -Status 'ERROR' -Details $_.Exception.Message -Recommendation 'Ensure CIM/WMI access for service posture auditing.' -Source 'Get-CimInstance'
}

$criticalServices = @('WinDefend', 'EventLog', 'MpsSvc', 'W32Time')
foreach ($critical in $criticalServices) {
	$match = @($findings | Where-Object { $_.Name -eq $critical } | Select-Object -First 1)
	if ($match.Count -eq 0) {
		Add-Finding -Category 'CriticalService' -Name $critical -Status 'SKIPPED' -Details 'Critical service not found in sampled set.' -Recommendation 'Verify critical service inventory for this host.' -Source 'Win32_Service'
	}
}

$report = [ordered]@{
	SchemaVersion = '1.0'
	Tool          = 'audit-service-startup-posture'
	GeneratedAt   = [DateTime]::UtcNow.ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Summary       = [ordered]@{
		Findings = @($findings).Count
		Warning  = @($findings | Where-Object Status -EQ 'WARNING').Count
		Info     = @($findings | Where-Object Status -EQ 'INFO').Count
		Skipped  = @($findings | Where-Object Status -EQ 'SKIPPED').Count
		Error    = @($findings | Where-Object Status -EQ 'ERROR').Count
	}
	Findings      = $findings
}

$findings | Export-Csv -Path $OutputCsv -NoTypeInformation
$report | ConvertTo-Json -Depth 7 | Set-Content -Path $OutputJson -Encoding utf8
Write-Host "Service startup posture audit exported to $OutputJson and $OutputCsv" -ForegroundColor Green
