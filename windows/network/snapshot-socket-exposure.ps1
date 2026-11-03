<#
.SYNOPSIS
    Snapshot listener and socket exposure on Windows.
.DESCRIPTION
    Collects TCP listeners and active sockets plus UDP endpoints, then classifies each
    socket by loopback, private, public, or unspecified exposure where visible.
.PARAMETER OutputJson
    Path to the JSON report.
.PARAMETER OutputCsv
    Path to the CSV report.
.PARAMETER IncludeTcp
    Include TCP sockets in the snapshot.
.PARAMETER IncludeUdp
    Include UDP endpoints in the snapshot.
#>
param(
	[string]$OutputJson = $null,
	[string]$OutputCsv = $null,
	[bool]$IncludeTcp = $true,
	[bool]$IncludeUdp = $true
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'snapshot-socket-exposure/windows-socket-exposure.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'snapshot-socket-exposure/windows-socket-exposure.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

function Get-UtcStamp {
	return [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
}

function Test-PrivateIpv4Address {
	param([string]$Address)

	if ([string]::IsNullOrWhiteSpace($Address)) {
		return $false
	}

	if ($Address -eq '127.0.0.1' -or $Address.StartsWith('127.')) {
		return $true
	}

	if ($Address.StartsWith('10.')) {
		return $true
	}

	if ($Address -match '^192\.168\.\d{1,3}\.\d{1,3}$') {
		return $true
	}

	if ($Address -match '^172\.(1[6-9]|2\d|3[0-1])\.\d{1,3}\.\d{1,3}$') {
		return $true
	}

	if ($Address -match '^169\.254\.\d{1,3}\.\d{1,3}$') {
		return $true
	}

	return $false
}

function Test-PrivateIpv6Address {
	param([string]$Address)

	if ([string]::IsNullOrWhiteSpace($Address)) {
		return $false
	}

	$normalized = $Address.ToLowerInvariant()
	if ($normalized -eq '::1' -or $normalized -eq '::') {
		return $true
	}

	if ($normalized.StartsWith('fe80:')) {
		return $true
	}

	if ($normalized.StartsWith('fc') -or $normalized.StartsWith('fd')) {
		return $true
	}

	return $false
}

function Get-AddressExposure {
	param([string]$Address)

	if ([string]::IsNullOrWhiteSpace($Address)) {
		return 'Unknown'
	}

	if ($Address -eq '0.0.0.0' -or $Address -eq '::') {
		return 'Unspecified'
	}

	if ($Address -eq '127.0.0.1' -or $Address.StartsWith('127.') -or $Address -eq '::1') {
		return 'Loopback'
	}

	if (Test-PrivateIpv4Address -Address $Address -or Test-PrivateIpv6Address -Address $Address) {
		return 'Private'
	}

	return 'Public'
}

function Get-ExposureNote {
	param(
		[string]$Exposure,
		[string]$Protocol,
		[string]$State
	)

	if ($Exposure -eq 'Loopback') {
		return 'BoundToLoopbackOnly'
	}

	if ($Exposure -eq 'Unspecified') {
		if ($Protocol -eq 'TCP' -and $State -eq 'Listen') {
			return 'ListeningOnAllInterfaces'
		}

		return 'BoundOnAllInterfaces'
	}

	if ($Exposure -eq 'Private') {
		return 'PrivateNetworkExposure'
	}

	if ($Exposure -eq 'Public') {
		return 'PubliclyReachableWhereRouted'
	}

	return 'ExposureUnknown'
}

function Get-ProcessName {
	param([int]$ProcessId)

	if ($ProcessId -le 0) {
		return ''
	}

	try {
		return (Get-Process -Id $ProcessId -ErrorAction Stop).ProcessName
	}
	catch {
		return ''
	}
}

$records = @()

if ($IncludeTcp) {
	try {
		foreach ($socket in @(Get-NetTCPConnection -ErrorAction Stop)) {
			$exposure = Get-AddressExposure -Address ([string]$socket.LocalAddress)
			$remoteExposure = Get-AddressExposure -Address ([string]$socket.RemoteAddress)
			$state = [string]$socket.State
			$records += [PSCustomObject]@{
				Protocol        = 'TCP'
				SocketRole      = if ($state -eq 'Listen') { 'Listener' } else { 'Active' }
				TransportState  = $state
				Exposure        = $exposure
				ExposureNote    = Get-ExposureNote -Exposure $exposure -Protocol 'TCP' -State $state
				RemoteExposure  = $remoteExposure
				LocalAddress    = [string]$socket.LocalAddress
				LocalPort       = [int]$socket.LocalPort
				RemoteAddress   = [string]$socket.RemoteAddress
				RemotePort      = [int]$socket.RemotePort
				OwningProcessId = [int]$socket.OwningProcess
				ProcessName     = Get-ProcessName -ProcessId ([int]$socket.OwningProcess)
				IsLoopback      = $exposure -eq 'Loopback'
				IsUnspecified   = $exposure -eq 'Unspecified'
				IsPrivate       = $exposure -eq 'Private'
				IsPublic        = $exposure -eq 'Public'
				IsListener      = $state -eq 'Listen'
				AddressFamily   = [string]$socket.AddressFamily
			}
		}
	}
	catch {
		Write-Warning "Unable to collect TCP sockets: $($_.Exception.Message)"
	}
}

if ($IncludeUdp) {
	try {
		foreach ($socket in @(Get-NetUDPEndpoint -ErrorAction Stop)) {
			$exposure = Get-AddressExposure -Address ([string]$socket.LocalAddress)
			$records += [PSCustomObject]@{
				Protocol        = 'UDP'
				SocketRole      = 'DatagramEndpoint'
				TransportState  = 'Bound'
				Exposure        = $exposure
				ExposureNote    = Get-ExposureNote -Exposure $exposure -Protocol 'UDP' -State 'Bound'
				RemoteExposure  = ''
				LocalAddress    = [string]$socket.LocalAddress
				LocalPort       = [int]$socket.LocalPort
				RemoteAddress   = ''
				RemotePort      = 0
				OwningProcessId = [int]$socket.OwningProcess
				ProcessName     = Get-ProcessName -ProcessId ([int]$socket.OwningProcess)
				IsLoopback      = $exposure -eq 'Loopback'
				IsUnspecified   = $exposure -eq 'Unspecified'
				IsPrivate       = $exposure -eq 'Private'
				IsPublic        = $exposure -eq 'Public'
				IsListener      = $false
				AddressFamily   = [string]$socket.AddressFamily
			}
		}
	}
	catch {
		Write-Warning "Unable to collect UDP endpoints: $($_.Exception.Message)"
	}
}

$summary = [PSCustomObject]@{
	ComputerName       = $env:COMPUTERNAME
	TotalSockets       = [int]$records.Count
	TCPListeners       = [int](@($records | Where-Object { $_.Protocol -eq 'TCP' -and $_.IsListener }).Count)
	TCPActive          = [int](@($records | Where-Object { $_.Protocol -eq 'TCP' -and -not $_.IsListener }).Count)
	UDPBindings        = [int](@($records | Where-Object Protocol -EQ 'UDP').Count)
	LoopbackSockets    = [int](@($records | Where-Object Exposure -EQ 'Loopback').Count)
	PrivateSockets     = [int](@($records | Where-Object Exposure -EQ 'Private').Count)
	PublicSockets      = [int](@($records | Where-Object Exposure -EQ 'Public').Count)
	UnspecifiedSockets = [int](@($records | Where-Object Exposure -EQ 'Unspecified').Count)
}

$result = [PSCustomObject]@{
	schemaVersion = '1.0'
	tool          = 'snapshot-socket-exposure'
	generatedAt   = Get-UtcStamp
	computerName  = $env:COMPUTERNAME
	summary       = $summary
	findings      = $records
}

$result | ConvertTo-Json -Depth 6 | Set-Content -Path $OutputJson -Encoding utf8
$records | Export-Csv -Path $OutputCsv -NoTypeInformation

Write-Host "Socket exposure snapshot exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$records |
	Sort-Object Protocol, Exposure, LocalPort |
	Select-Object Protocol, SocketRole, Exposure, LocalAddress, LocalPort, RemoteAddress, RemotePort, ProcessName |
	Format-Table -AutoSize
