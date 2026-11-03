<#
.SYNOPSIS
    Automated test for system audit scripts.
.DESCRIPTION
    Runs system info and software audit scripts, checks for expected output files, and validates content.
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'System audit environment checks'

$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$temporaryRoot = New-SpsTestDirectory -Prefix 'sps system audit test'
try {
	$systemCsv = Join-Path $temporaryRoot 'system.csv'
	$softwareCsv = Join-Path $temporaryRoot 'software.csv'
	$systemResult = Invoke-SpsTestProcess -FilePath (Get-Command pwsh).Source -WorkingDirectory $repositoryRoot -TimeoutSeconds 120 -ArgumentList @(
		'-NoLogo', '-NoProfile', '-File', (Join-Path $repositoryRoot 'windows/system/get-system-info.ps1'), '-OutputCsv', $systemCsv
	)
	$softwareResult = Invoke-SpsTestProcess -FilePath (Get-Command pwsh).Source -WorkingDirectory $repositoryRoot -TimeoutSeconds 180 -ArgumentList @(
		'-NoLogo', '-NoProfile', '-File', (Join-Path $repositoryRoot 'windows/system/audit-installed-software.ps1'), '-OutputCsv', $softwareCsv
	)
	Assert-SpsEqual -Actual $systemResult.ExitCode -Expected 0 -Message "System information tool must complete: $($systemResult.CombinedOutput)"
	Assert-SpsEqual -Actual $softwareResult.ExitCode -Expected 0 -Message "Software inventory tool must complete: $($softwareResult.CombinedOutput)"
	Assert-SpsTest -Condition (Test-Path -LiteralPath $systemCsv -PathType Leaf) -Message 'System information CSV must exist'
	Assert-SpsTest -Condition (Test-Path -LiteralPath $softwareCsv -PathType Leaf) -Message 'Software inventory CSV must exist'
	if ((Test-Path -LiteralPath $systemCsv) -and (Test-Path -LiteralPath $softwareCsv)) {
		$systemRows = @(Import-Csv -LiteralPath $systemCsv)
		$softwareRows = @(Import-Csv -LiteralPath $softwareCsv)
		Assert-SpsTest -Condition ($systemRows.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace([string]$systemRows[0].ComputerName)) -Message 'System information must include ComputerName'
		Assert-SpsTest -Condition ($softwareRows.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace([string]$softwareRows[0].Name)) -Message 'Software inventory must include named applications'
	}
}
finally {
	if (Test-Path -LiteralPath $temporaryRoot -PathType Container) { [IO.Directory]::Delete($temporaryRoot, $true) }
}

if (-not (Complete-SpsTestSuite)) { exit 1 }
exit 0
