<#
.SYNOPSIS
    Validate Windows Update service posture and readiness.
.DESCRIPTION
    Checks key update-related services and reports startup configuration and
    runtime status so operators can quickly triage patching blockers.
.PARAMETER OutputJson
    Path for JSON findings output.
.PARAMETER OutputCsv
    Path for CSV findings output.
.EXAMPLE
    pwsh ./windows/updates/test-windows-update-service-posture.ps1
#>
[CmdletBinding()]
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'test-windows-update-service-posture/windows-update-service-posture.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'test-windows-update-service-posture/windows-update-service-posture.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

# Service set chosen to cover scan, transfer, orchestration, and remediation.
$serviceNames = @('wuauserv', 'bits', 'UsoSvc', 'WaaSMedicSvc')
$rows = foreach ($name in $serviceNames) {
	try { $service = Get-CimInstance -ClassName Win32_Service -Filter "Name='$name'" -ErrorAction Stop }
	catch {
		$status = if ($_.Exception -is [UnauthorizedAccessException] -or $_.CategoryInfo.Category -in 'PermissionDenied','SecurityError') { 'DENIED' } else { 'ERROR' }
		[pscustomobject]@{Name=$name; DisplayName=$null; State='Unknown'; StartMode='Unknown'; StartName=$null; Risk='Unknown'; Recommendation='ReviewCollectionAccess'; Status=$status}
		continue
	}
	if ($null -eq $service) {
		[PSCustomObject]@{
			Name           = $name
			DisplayName    = $null
			State          = 'Missing'
			StartMode      = 'Unknown'
			StartName      = $null
			Status         = 'OK'
			Risk           = 'High'
			Recommendation = 'ServiceNotFoundReviewHostIntegrity'
		}
		continue
	}

	$risk = 'Low'
	$recommendation = 'None'
	if ($service.State -eq 'Stopped' -and $service.StartMode -eq 'Disabled') {
		$risk = 'High'
		$recommendation = 'EnableAndStartService'
	}
	elseif ($service.StartMode -eq 'Disabled') {
		$risk = 'Medium'
		$recommendation = 'ReviewDisabledServicePolicy'
	}
	elseif ($service.State -eq 'Stopped') {
		$risk = 'Medium'
		$recommendation = 'ValidateServiceCanStartOnDemand'
	}

	[PSCustomObject]@{
		Name           = [string]$service.Name
		DisplayName    = [string]$service.DisplayName
		State          = [string]$service.State
		StartMode      = [string]$service.StartMode
		StartName      = [string]$service.StartName
		Status         = 'OK'
		Risk           = $risk
		Recommendation = $recommendation
	}
}

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'test-windows-update-service-posture'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Summary       = [PSCustomObject]@{
		ServicesChecked = @($rows).Count
		HighRisk        = @($rows | Where-Object Risk -EQ 'High').Count
		MediumRisk      = @($rows | Where-Object Risk -EQ 'Medium').Count
	}
	Findings      = @($rows)
}

$result | ConvertTo-Json -Depth 6 | Set-Content -Path $OutputJson -Encoding UTF8
$rows | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

Write-Host "Windows Update service posture exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$rows | Format-Table -AutoSize Name, State, StartMode, Risk, Recommendation
