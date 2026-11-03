<#
.SYNOPSIS
    Automated test suite for network scripts.
.DESCRIPTION
    Runs a series of network diagnostics and checks for expected results.
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'Network environment checks'

$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$temporaryRoot = New-SpsTestDirectory -Prefix 'sps network test'
$pwshPath = (Get-Command pwsh).Source
try {
	$dnsCsv = Join-Path $temporaryRoot 'dns.csv'
	$dnsResult = Invoke-SpsTestProcess -FilePath $pwshPath -WorkingDirectory $repositoryRoot -TimeoutSeconds 60 -ArgumentList @(
		'-NoLogo', '-NoProfile', '-File', (Join-Path $repositoryRoot 'windows/network/test-dns.ps1'),
		'-Hosts', 'microsoft.com', '-OutputCsv', $dnsCsv
	)
	Assert-SpsEqual -Actual $dnsResult.ExitCode -Expected 0 -Message "DNS tool must complete: $($dnsResult.CombinedOutput)"
	Assert-SpsTest -Condition (Test-Path -LiteralPath $dnsCsv -PathType Leaf) -Message 'DNS tool must create its requested CSV'
	if (Test-Path -LiteralPath $dnsCsv -PathType Leaf) {
		$dnsRows = @(Import-Csv -LiteralPath $dnsCsv)
		Assert-SpsTest -Condition ($dnsRows.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace([string]$dnsRows[0].Host)) -Message 'DNS output must identify the queried hostname'
	}

	$traceCsv = Join-Path $temporaryRoot 'trace.csv'
	$traceResult = Invoke-SpsTestProcess -FilePath $pwshPath -WorkingDirectory $repositoryRoot -TimeoutSeconds 120 -ArgumentList @(
		'-NoLogo', '-NoProfile', '-File', (Join-Path $repositoryRoot 'windows/network/trace-multi-hop.ps1'),
		'-Hosts', 'microsoft.com', '-OutputCsv', $traceCsv
	)
	Assert-SpsEqual -Actual $traceResult.ExitCode -Expected 0 -Message "Trace tool must complete: $($traceResult.CombinedOutput)"
	Assert-SpsTest -Condition (Test-Path -LiteralPath $traceCsv -PathType Leaf) -Message 'Trace tool must create its requested CSV'
	if (Test-Path -LiteralPath $traceCsv -PathType Leaf) {
		$traceRows = @(Import-Csv -LiteralPath $traceCsv)
		Assert-SpsTest -Condition ($traceRows.Count -gt 0 -and 'Host' -in $traceRows[0].PSObject.Properties.Name -and 'HopCount' -in $traceRows[0].PSObject.Properties.Name) -Message 'Trace output must expose host and hop-count columns'
	}
}
finally {
	if (Test-Path -LiteralPath $temporaryRoot -PathType Container) { [IO.Directory]::Delete($temporaryRoot, $true) }
}

if (-not (Complete-SpsTestSuite)) { exit 1 }
exit 0
