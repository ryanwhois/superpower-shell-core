<#
.SYNOPSIS
    Automated test for bandwidth monitoring script.
.DESCRIPTION
    Runs the bandwidth monitor and checks for output file and plausible data.
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'Bandwidth monitor environment checks'

$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$temporaryRoot = New-SpsTestDirectory -Prefix 'sps bandwidth test'
try {
	$outputCsv = Join-Path $temporaryRoot 'bandwidth.csv'
	$result = Invoke-SpsTestProcess -FilePath (Get-Command pwsh).Source -WorkingDirectory $repositoryRoot -TimeoutSeconds 30 -ArgumentList @(
		'-NoLogo', '-NoProfile', '-File', (Join-Path $repositoryRoot 'windows/network/monitor-bandwidth-usage.ps1'),
		'-IntervalSeconds', '1', '-DurationSeconds', '3', '-OutputCsv', $outputCsv
	)
	Assert-SpsEqual -Actual $result.ExitCode -Expected 0 -Message "Bandwidth monitor must complete: $($result.CombinedOutput)"
	Assert-SpsTest -Condition (Test-Path -LiteralPath $outputCsv -PathType Leaf) -Message 'Bandwidth monitor must create its requested CSV'
	if (Test-Path -LiteralPath $outputCsv -PathType Leaf) {
		$rows = @(Import-Csv -LiteralPath $outputCsv)
		Assert-SpsTest -Condition ($rows.Count -gt 0) -Message 'Bandwidth monitor must emit at least one sample'
		$missingColumns = @('Adapter', 'Rx_Mbps', 'Tx_Mbps') | Where-Object { $_ -notin $rows[0].PSObject.Properties.Name }
		Assert-SpsEqual -Actual @($missingColumns).Count -Expected 0 -Message 'Bandwidth output must expose adapter and throughput columns'
	}
}
finally {
	if (Test-Path -LiteralPath $temporaryRoot -PathType Container) { [IO.Directory]::Delete($temporaryRoot, $true) }
}

if (-not (Complete-SpsTestSuite)) { exit 1 }
exit 0
