<#
.SYNOPSIS
    Scan a host or bounded IPv4 CIDR range for open TCP ports.
.DESCRIPTION
    Scans a list of TCP ports against a single host or a bounded IPv4 CIDR
    subnet, outputs the results to the console, and exports them to CSV.
.PARAMETER Target
    Hostname, IPv4 address, or IPv4 CIDR subnet to scan.
.PARAMETER Ports
    Array of TCP ports to scan.
.PARAMETER OutputCsv
    Path to export results.
.PARAMETER TimeoutMs
    Connection timeout, in milliseconds, for each port probe.
.PARAMETER MaxHosts
    Maximum number of hosts expanded from a CIDR target.
.EXAMPLE
    .\windows\network\scan-open-ports.ps1 -Target 127.0.0.1 -Ports @(80,443)
.EXAMPLE
    .\windows\network\scan-open-ports.ps1 -Target 192.168.1.0/30 -Ports @(22,80) -MaxHosts 8
#>
param(
	[string]$Target = '127.0.0.1',

	[ValidateRange(1, 65535)]
	[int[]]$Ports = @(22, 80, 443, 3389),

	[string]$OutputCsv = $null,

	[ValidateRange(100, 10000)]
	[int]$TimeoutMs = 500,

	[ValidateRange(1, 4096)]
	[int]$MaxHosts = 256
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'scan-open-ports/port-scan-results.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

function ConvertTo-UInt32IpAddress {
	param(
		[Parameter(Mandatory)]
		[System.Net.IPAddress]$IpAddress
	)

	$bytes = $IpAddress.GetAddressBytes()
	[Array]::Reverse($bytes)
	return [BitConverter]::ToUInt32($bytes, 0)
}

function ConvertFrom-UInt32IpAddress {
	param(
		[Parameter(Mandatory)]
		[uint32]$Value
	)

	$bytes = [BitConverter]::GetBytes($Value)
	[Array]::Reverse($bytes)
	return ([System.Net.IPAddress]::new($bytes)).ToString()
}

function Resolve-ScanTargets {
	param(
		[Parameter(Mandatory)]
		[string]$InputTarget,

		[Parameter(Mandatory)]
		[int]$MaxExpandedHosts
	)

	if ($InputTarget -notmatch '^(?<ip>(?:\d{1,3}\.){3}\d{1,3})/(?<prefix>\d{1,2})$') {
		return @($InputTarget)
	}

	$baseIpText = $Matches.ip
	$prefixLength = [int]$Matches.prefix

	if ($prefixLength -lt 0 -or $prefixLength -gt 32) {
		throw "Invalid CIDR prefix length: $prefixLength"
	}

	$baseIp = [System.Net.IPAddress]::Parse($baseIpText)
	if ($baseIp.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) {
		throw "Only IPv4 CIDR targets are supported: $InputTarget"
	}

	$hostCount = [math]::Pow(2, 32 - $prefixLength)
	if ($hostCount -gt $MaxExpandedHosts) {
		throw "CIDR target $InputTarget expands to $hostCount hosts, which exceeds MaxHosts=$MaxExpandedHosts"
	}

	$baseValue = ConvertTo-UInt32IpAddress -IpAddress $baseIp
	$hostCountInt = [uint32]$hostCount
	$mask = if ($prefixLength -eq 0) { [uint32]0 } else { ([uint32]::MaxValue -shl (32 - $prefixLength)) }
	$networkValue = $baseValue -band $mask

	$targets = @()
	for ($offset = [uint32]0; $offset -lt $hostCountInt; $offset++) {
		$targets += ConvertFrom-UInt32IpAddress -Value ($networkValue + $offset)
	}

	return $targets
}

<#
.SYNOPSIS
    Test if a TCP port is open on a host.
.DESCRIPTION
    Attempts to connect to the specified host and port and returns $true if
    open, otherwise $false.
.PARAMETER HostName
    Hostname or IP address to test.
.PARAMETER Port
    TCP port number to test.
.PARAMETER TimeoutMilliseconds
    Maximum time to wait for the TCP connect attempt.
.OUTPUTS
    Boolean indicating if the port is open.
#>
function Test-Port {
	param(
		[Parameter(Mandatory)]
		[string]$HostName,

		[Parameter(Mandatory)]
		[ValidateRange(1, 65535)]
		[int]$Port,

		[ValidateRange(100, 10000)]
		[int]$TimeoutMilliseconds = 500
	)

	$tcp = $null
	$waitHandle = $null

	try {
		$tcp = [System.Net.Sockets.TcpClient]::new()
		$asyncResult = $tcp.BeginConnect($HostName, $Port, $null, $null)
		$waitHandle = $asyncResult.AsyncWaitHandle

		if (-not $waitHandle.WaitOne($TimeoutMilliseconds)) {
			return $false
		}

		$tcp.EndConnect($asyncResult)
		return $tcp.Connected
	}
	catch {
		return $false
	}
	finally {
		if ($waitHandle) {
			$waitHandle.Dispose()
		}

		if ($tcp) {
			$tcp.Dispose()
		}
	}
}

$scanTargets = Resolve-ScanTargets -InputTarget $Target -MaxExpandedHosts $MaxHosts
$results = @()

foreach ($scanTarget in $scanTargets) {
	foreach ($port in $Ports) {
		$isOpen = Test-Port -HostName $scanTarget -Port $port -TimeoutMilliseconds $TimeoutMs
		$status = if ($isOpen) { 'Open' } else { 'Closed' }

		if ($isOpen) {
			Write-Host "Port $port open on $scanTarget" -ForegroundColor Green
		}

		$results += [PSCustomObject]@{
			Target = $scanTarget
			Port   = $port
			Status = $status
		}
	}
}

$results | Format-Table -AutoSize
$results | Export-Csv -LiteralPath $OutputCsv -NoTypeInformation
