<#
.SYNOPSIS
    Audit DNS client configuration and resolver posture.
.DESCRIPTION
    Collects DNS client interfaces, resolver addresses, suffix search settings, and a basic
    posture summary. The script is read-only and exports JSON plus CSV for triage.
.PARAMETER OutputJson
    Path to the JSON report.
.PARAMETER OutputCsv
    Path to the CSV report.
.EXAMPLE
    .\windows\network\audit-dns-client.ps1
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'audit-dns-client/windows-dns-client-audit.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'audit-dns-client/windows-dns-client-audit.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

function Get-UtcStamp {
	return [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
}

function Get-PropertyValue {
	param(
		[Parameter(Mandatory)]$Object,
		[Parameter(Mandatory)][string]$Name,
		$DefaultValue = $null
	)

	if ($null -eq $Object) {
		return $DefaultValue
	}

	$prop = $Object.PSObject.Properties[$Name]
	if ($null -eq $prop -or $null -eq $prop.Value) {
		return $DefaultValue
	}

	return $prop.Value
}

function ConvertTo-TextList {
	param([object]$Value)

	if ($null -eq $Value) {
		return @()
	}

	if ($Value -is [array]) {
		return @($Value | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
	}

	$text = [string]$Value
	if ([string]::IsNullOrWhiteSpace($text)) {
		return @()
	}

	return @($text -split '[,;]' | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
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

function Get-AddressScope {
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

function Get-ServerList {
	param($Entry)

	$values = ConvertTo-TextList (Get-PropertyValue -Object $Entry -Name 'ServerAddresses')
	return @($values | Select-Object -Unique)
}

function Get-ResolverPosture {
	param([string[]]$ServerAddresses)

	$servers = @($ServerAddresses | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
	if ($servers.Count -eq 0) {
		return 'NoResolvers'
	}

	$scopes = @($servers | ForEach-Object { Get-AddressScope -Address $_ } | Select-Object -Unique)
	if ($scopes.Count -eq 1) {
		switch ($scopes[0]) {
			'Loopback' { return 'LoopbackOnly' }
			'Private' { return 'PrivateOnly' }
			'Public' { return 'PublicOnly' }
			'Unspecified' { return 'UnspecifiedOnly' }
			default { return 'SingleScope' }
		}
	}

	if ($scopes -contains 'Public') {
		return 'MixedWithPublic'
	}

	if ($scopes -contains 'Loopback') {
		return 'MixedWithLoopback'
	}

	return 'MixedPrivate'
}

function Get-ResolverRisk {
	param(
		[string]$ResolverPosture,
		[string[]]$ServerAddresses,
		[bool]$RegisterThisConnectionsAddress,
		[bool]$UseSuffixWhenRegistering,
		[string[]]$SuffixSearchList
	)

	if ($ResolverPosture -eq 'NoResolvers') {
		return 'ReviewMissingResolvers'
	}

	if ($ResolverPosture -in @('PublicOnly', 'MixedWithPublic')) {
		return 'ReviewPublicResolvers'
	}

	if (@($ServerAddresses | Where-Object { $_ -eq '0.0.0.0' -or $_ -eq '::' }).Count -gt 0) {
		return 'ReviewUnspecifiedResolver'
	}

	if (-not $RegisterThisConnectionsAddress -and -not $UseSuffixWhenRegistering -and $SuffixSearchList.Count -eq 0) {
		return 'ReviewSuffixConfiguration'
	}

	return 'Okay'
}

$dnsClients = @()
try {
	$dnsClients = @(Get-DnsClient -ErrorAction Stop)
}
catch {
	Write-Warning "Unable to query DNS client interfaces: $($_.Exception.Message)"
}

$serverSettings = @()
try {
	$serverSettings = @(Get-DnsClientServerAddress -ErrorAction Stop)
}
catch {
	Write-Warning "Unable to query DNS server addresses: $($_.Exception.Message)"
}

$globalSetting = $null
try {
	$globalSetting = Get-DnsClientGlobalSetting -ErrorAction Stop
}
catch {
	Write-Warning "Unable to query DNS client global settings: $($_.Exception.Message)"
}

$suffixSearchList = ConvertTo-TextList (Get-PropertyValue -Object $globalSetting -Name 'SuffixSearchList')
$records = @()

foreach ($client in $dnsClients) {
	$interfaceIndex = [int](Get-PropertyValue -Object $client -Name 'InterfaceIndex' -DefaultValue 0)
	$matchingServerObjects = @($serverSettings | Where-Object { [int](Get-PropertyValue -Object $_ -Name 'InterfaceIndex' -DefaultValue -1) -eq $interfaceIndex })
	$serverList = @()
	foreach ($serverObject in $matchingServerObjects) {
		$serverList += Get-ServerList -Entry $serverObject
	}
	$serverList = @($serverList | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
	$resolverPosture = Get-ResolverPosture -ServerAddresses $serverList
	$registerAddress = [bool](Get-PropertyValue -Object $client -Name 'RegisterThisConnectionsAddress' -DefaultValue $false)
	$suffixWhenRegistering = [bool](Get-PropertyValue -Object $client -Name 'UseSuffixWhenRegistering' -DefaultValue $false)

	$records += [PSCustomObject]@{
		InterfaceAlias                 = [string](Get-PropertyValue -Object $client -Name 'InterfaceAlias')
		InterfaceIndex                 = $interfaceIndex
		InterfaceDescription           = [string](Get-PropertyValue -Object $client -Name 'InterfaceDescription')
		ConnectionSpecificSuffix       = [string](Get-PropertyValue -Object $client -Name 'ConnectionSpecificSuffix')
		RegisterThisConnectionsAddress = $registerAddress
		UseSuffixWhenRegistering       = $suffixWhenRegistering
		DhcpEnabled                    = [bool](Get-PropertyValue -Object $client -Name 'Dhcp' -DefaultValue $false)
		ServerCount                    = [int]$serverList.Count
		ServerAddresses                = [string]([string]::Join('; ', $serverList))
		ResolverScopes                 = [string]([string]::Join('; ', @($serverList | ForEach-Object { Get-AddressScope -Address $_ } | Select-Object -Unique)))
		ResolverPosture                = $resolverPosture
		ResolverRisk                   = Get-ResolverRisk -ResolverPosture $resolverPosture -ServerAddresses $serverList -RegisterThisConnectionsAddress $registerAddress -UseSuffixWhenRegistering $suffixWhenRegistering -SuffixSearchList $suffixSearchList
		SuffixSearchListCount          = [int]$suffixSearchList.Count
		SuffixSearchList               = [string]([string]::Join('; ', $suffixSearchList))
		DnsGlobalUseDevolution         = [string](Get-PropertyValue -Object $globalSetting -Name 'UseDevolution' -DefaultValue '')
		DnsGlobalDevolutionLevel       = [string](Get-PropertyValue -Object $globalSetting -Name 'DevolutionLevel' -DefaultValue '')
	}
}

if ($records.Count -eq 0 -and $serverSettings.Count -gt 0) {
	foreach ($setting in $serverSettings) {
		$serverList = Get-ServerList -Entry $setting
		$records += [PSCustomObject]@{
			InterfaceAlias                 = [string](Get-PropertyValue -Object $setting -Name 'InterfaceAlias')
			InterfaceIndex                 = [int](Get-PropertyValue -Object $setting -Name 'InterfaceIndex' -DefaultValue 0)
			InterfaceDescription           = ''
			ConnectionSpecificSuffix       = ''
			RegisterThisConnectionsAddress = $false
			UseSuffixWhenRegistering       = $false
			DhcpEnabled                    = $false
			ServerCount                    = [int]$serverList.Count
			ServerAddresses                = [string]([string]::Join('; ', $serverList))
			ResolverScopes                 = [string]([string]::Join('; ', @($serverList | ForEach-Object { Get-AddressScope -Address $_ } | Select-Object -Unique)))
			ResolverPosture                = Get-ResolverPosture -ServerAddresses $serverList
			ResolverRisk                   = Get-ResolverRisk -ResolverPosture (Get-ResolverPosture -ServerAddresses $serverList) -ServerAddresses $serverList -RegisterThisConnectionsAddress $false -UseSuffixWhenRegistering $false -SuffixSearchList $suffixSearchList
			SuffixSearchListCount          = [int]$suffixSearchList.Count
			SuffixSearchList               = [string]([string]::Join('; ', $suffixSearchList))
			DnsGlobalUseDevolution         = [string](Get-PropertyValue -Object $globalSetting -Name 'UseDevolution' -DefaultValue '')
			DnsGlobalDevolutionLevel       = [string](Get-PropertyValue -Object $globalSetting -Name 'DevolutionLevel' -DefaultValue '')
		}
	}
}

$summary = [PSCustomObject]@{
	ComputerName        = $env:COMPUTERNAME
	InterfaceCount      = [int]$records.Count
	NoResolversCount    = [int](@($records | Where-Object ResolverPosture -EQ 'NoResolvers').Count)
	PublicResolverCount = [int](@($records | Where-Object { $_.ResolverPosture -in @('PublicOnly', 'MixedWithPublic') }).Count)
	LoopbackCount       = [int](@($records | Where-Object ResolverPosture -EQ 'LoopbackOnly').Count)
	PrivateCount        = [int](@($records | Where-Object { $_.ResolverPosture -in @('PrivateOnly', 'MixedPrivate') }).Count)
	SuffixCount         = [int]$suffixSearchList.Count
}

$result = [PSCustomObject]@{
	schemaVersion = '1.0'
	tool          = 'audit-dns-client'
	generatedAt   = Get-UtcStamp
	computerName  = $env:COMPUTERNAME
	summary       = $summary
	findings      = $records
}

$result | ConvertTo-Json -Depth 6 | Set-Content -Path $OutputJson -Encoding utf8
$records | Export-Csv -Path $OutputCsv -NoTypeInformation

Write-Host "DNS client audit exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$records |
	Sort-Object ResolverRisk, InterfaceAlias |
	Select-Object InterfaceAlias, InterfaceIndex, ResolverPosture, ResolverRisk, ServerCount, ServerAddresses |
	Format-Table -AutoSize
