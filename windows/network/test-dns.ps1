<#
.SYNOPSIS
    Test DNS resolution for a list of hostnames.
.DESCRIPTION
    Resolves each hostname and outputs the result to the console and CSV.
.PARAMETER Hosts
    List of hostnames to resolve.
.PARAMETER OutputCsv
    Path to export results.
#>
param(
	[string[]]$Hosts = @('google.com', 'about.whoisryan.chatgpt.site'),
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'test-dns/dns-test-results.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

$results = $Hosts | ForEach-Object {
	try {
		$res = Resolve-DnsName -Name $_ -ErrorAction Stop
		[PSCustomObject]@{ Host = $_; Status = 'Resolved'; Addresses = ($res | Where-Object IPAddress | Select-Object -ExpandProperty IPAddress -Unique) -join ',' }
	}
	catch {
		[PSCustomObject]@{ Host = $_; Status = 'Failed'; Addresses = '' }
	}
}
$results | Format-Table -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
