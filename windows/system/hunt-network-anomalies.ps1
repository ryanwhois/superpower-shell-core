<#
.SYNOPSIS
    Correlate Windows network sockets with process context for triage.
.DESCRIPTION
    Produces a bounded inventory of listeners and established connections with
    process metadata. The script is read-only and exports JSON/CSV.
.PARAMETER OutputJson
    Path to export the JSON report.
.PARAMETER OutputCsv
    Path to export the CSV report.
.PARAMETER MaxResults
    Maximum number of rows to return.
#>
param(
	[string]$OutputJson = $null,
	[string]$OutputCsv = $null,
	[int]$MaxResults = 200
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'hunt-network-anomalies/windows-network-anomalies.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'hunt-network-anomalies/windows-network-anomalies.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

$results = @()

function Get-UtcStamp {
	return [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
}

function Add-Finding {
	param(
		[Parameter(Mandatory)] [string]$Category,
		[Parameter(Mandatory)] [string]$Name,
		[Parameter(Mandatory)] [string]$Status,
		[Parameter(Mandatory)] [string]$Details,
		[Parameter(Mandatory)] [string]$Recommendation,
		[Parameter(Mandatory)] [string]$Source
	)

	$script:results += [PSCustomObject]@{
		Category       = $Category
		Name           = $Name
		Status         = $Status
		Details        = $Details
		Recommendation = $Recommendation
		Source         = $Source
	}
}

function Get-AddressScope {
	param([string]$Address)

	if ([string]::IsNullOrWhiteSpace($Address)) {
		return 'Unknown'
	}

	if ($Address -in '0.0.0.0', '::', '127.0.0.1', '::1') {
		return 'LoopbackOrAny'
	}

	$ip = $null
	if ([System.Net.IPAddress]::TryParse($Address, [ref]$ip)) {
		if ($ip.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) {
			$bytes = $ip.GetAddressBytes()
			if ($bytes[0] -eq 10 -or ($bytes[0] -eq 172 -and $bytes[1] -ge 16 -and $bytes[1] -le 31) -or ($bytes[0] -eq 192 -and $bytes[1] -eq 168)) {
				return 'Private'
			}

			return 'Public'
		}

		if ($ip.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6) {
			if ($Address.StartsWith('fe80') -or $Address.StartsWith('fc') -or $Address.StartsWith('fd')) {
				return 'Private'
			}

			return 'Public'
		}
	}

	return 'Unknown'
}

function Test-SuspiciousPath {
	param([string]$Path)

	if (-not $Path) {
		return $false
	}

	return $Path -match '(?i)(\\temp\\|\\appdata\\|\\downloads\\|\\users\\public\\|\\windows\\temp\\)'
}

# Collect process metadata up front so each socket can be correlated without
# repeatedly querying the process table.
$processMap = @{}
try {
	Get-CimInstance -ClassName Win32_Process -ErrorAction Stop | ForEach-Object {
		$processMap[$_.ProcessId] = [PSCustomObject]@{
			Name        = $_.Name
			Path        = $_.ExecutablePath
			CommandLine = $_.CommandLine
			ParentId    = $_.ParentProcessId
		}
	}
}
catch {
	Add-Finding -Category 'Tooling' -Name 'Win32_Process' -Status 'ERROR' -Details $_.Exception.Message -Recommendation 'Process metadata could not be loaded.' -Source 'Win32_Process'
}

try {
	$connections = Get-NetTCPConnection -ErrorAction Stop | Where-Object { $_.State -in 'Listen', 'Established' } | Sort-Object State, LocalAddress, LocalPort | Select-Object -First $MaxResults
}
catch {
	Add-Finding -Category 'Tooling' -Name 'Get-NetTCPConnection' -Status 'ERROR' -Details $_.Exception.Message -Recommendation 'Network socket inventory could not be collected.' -Source 'Get-NetTCPConnection'
	$connections = @()
}

foreach ($conn in $connections) {
	$proc = $processMap[$conn.OwningProcess]
	$procName = if ($proc) { $proc.Name } else { 'Unknown' }
	$procPath = if ($proc) { $proc.Path } else { $null }
	$cmdLine = if ($proc) { $proc.CommandLine } else { $null }
	$scope = Get-AddressScope -Address $conn.LocalAddress

	$status = 'OK'
	$recommendation = 'Socket activity observed.'

	if ($scope -eq 'LoopbackOrAny' -and $conn.State -eq 'Listen') {
		$status = 'INFO'
		$recommendation = 'Listener is local-only or wildcard-bound; confirm the exposure is expected.'
	}
	elseif ($scope -eq 'Private' -and $conn.State -eq 'Established') {
		$status = 'OK'
		$recommendation = 'Private connection observed.'
	}
	elseif ($scope -eq 'Private' -and $conn.State -eq 'Listen') {
		$status = 'INFO'
		$recommendation = 'Private listener observed.'
	}
	elseif ($scope -eq 'LoopbackOrAny' -and $conn.State -ne 'Listen') {
		$status = 'INFO'
		$recommendation = 'Loopback or wildcard socket observed.'
	}

	if ($scope -eq 'Public') {
		$status = 'WARNING'
		$recommendation = 'Socket is bound to a public-facing address.'
	}

	if (Test-SuspiciousPath -Path $procPath) {
		$status = 'WARNING'
		$recommendation = 'Owning process path is in a user-writable or staging location.'
	}

	$detailParts = @(
		"Local=$($conn.LocalAddress):$($conn.LocalPort)"
		"Remote=$($conn.RemoteAddress):$($conn.RemotePort)"
		"State=$($conn.State)"
		"Scope=$scope"
		"Process=$procName"
		"Path=$procPath"
	)

	$source = if ([string]::IsNullOrWhiteSpace($cmdLine)) { 'Get-NetTCPConnection' } else { $cmdLine }
	Add-Finding -Category 'Socket' -Name $conn.OwningProcess -Status $status -Details ($detailParts -join ' | ') -Recommendation $recommendation -Source $source
}

$summary = [ordered]@{
	totalFindings = $results.Count
	ok            = @($results | Where-Object { $_.Status -eq 'OK' }).Count
	warning       = @($results | Where-Object { $_.Status -eq 'WARNING' }).Count
	info          = @($results | Where-Object { $_.Status -eq 'INFO' }).Count
	error         = @($results | Where-Object { $_.Status -eq 'ERROR' }).Count
}

$report = [ordered]@{
	schemaVersion = '1.0'
	tool          = 'hunt-network-anomalies'
	generatedAt   = Get-UtcStamp
	computerName  = $env:COMPUTERNAME
	summary       = $summary
	findings      = $results
}

$results | Format-Table Category, Name, Status, Details -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
$report | ConvertTo-Json -Depth 6 | Set-Content -Path $OutputJson -Encoding utf8

Write-Host "Network anomaly hunt exported to $OutputJson and $OutputCsv" -ForegroundColor Green
