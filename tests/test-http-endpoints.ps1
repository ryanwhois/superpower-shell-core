<#
.SYNOPSIS
    Automated test for HTTP endpoint script.
.DESCRIPTION
    Runs the HTTP endpoint test script and checks for expected output and status codes.
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'HTTP endpoint environment checks'

$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$temporaryRoot = New-SpsTestDirectory -Prefix 'sps http test'
try {
	$outputCsv = Join-Path $temporaryRoot 'http.csv'
	$result = Invoke-SpsTestProcess -FilePath (Get-Command pwsh).Source -WorkingDirectory $repositoryRoot -TimeoutSeconds 90 -ArgumentList @(
		'-NoLogo', '-NoProfile', '-File', (Join-Path $repositoryRoot 'windows/network/test-http-endpoints.ps1'),
		'-Urls', 'https://www.microsoft.com', '-OutputCsv', $outputCsv
	)
	Assert-SpsEqual -Actual $result.ExitCode -Expected 0 -Message "HTTP endpoint tool must complete: $($result.CombinedOutput)"
	Assert-SpsTest -Condition (Test-Path -LiteralPath $outputCsv -PathType Leaf) -Message 'HTTP endpoint tool must create its requested CSV'
	if (Test-Path -LiteralPath $outputCsv -PathType Leaf) {
		$rows = @(Import-Csv -LiteralPath $outputCsv)
		Assert-SpsEqual -Actual $rows.Count -Expected 1 -Message 'HTTP endpoint tool must emit one row for one URL'
		Assert-SpsEqual -Actual $rows[0].Url -Expected 'https://www.microsoft.com' -Message 'HTTP output must preserve the requested URL'
		Assert-SpsTest -Condition ($rows[0].StatusCode -match '^(?:Error|[1-5]\d\d)$') -Message 'HTTP output must expose a numeric status or the documented Error state'
		Assert-SpsTest -Condition ([double]$rows[0].LatencyMs -ge 0) -Message 'HTTP output must include nonnegative latency even when the endpoint fails'
	}
}
finally {
	if (Test-Path -LiteralPath $temporaryRoot -PathType Container) { [IO.Directory]::Delete($temporaryRoot, $true) }
}

if (-not (Complete-SpsTestSuite)) { exit 1 }
exit 0
