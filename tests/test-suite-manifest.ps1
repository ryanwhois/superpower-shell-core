<#
.SYNOPSIS
    Ensure every repository test has an explicit execution and safety tier.
.DESCRIPTION
    Prevents test scripts from being added without classification as deterministic,
    environment-dependent, package-dependent, sample, or orchestrator behavior.
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'Test suite manifest checks'

$manifestPath = Join-Path $PSScriptRoot 'test-suite.psd1'
$manifest = Import-PowerShellDataFile -LiteralPath $manifestPath
Assert-SpsEqual -Actual $manifest.SchemaVersion -Expected 1 -Message 'The test suite manifest schema must be supported'

$sections = @('Deterministic', 'Environment', 'Package', 'Samples', 'Orchestrators')
$entries = @($sections | ForEach-Object { @($manifest[$_]) })
$manifestPaths = @($entries | ForEach-Object Path)
$duplicatePaths = @($manifestPaths | Group-Object | Where-Object Count -GT 1)
Assert-SpsEqual -Actual $duplicatePaths.Count -Expected 0 -Message "Each test must be classified once: $(@($duplicatePaths | ForEach-Object Name) -join ', ')"

$diskPaths = @(
    Get-ChildItem -LiteralPath $PSScriptRoot -File -Filter '*.ps1' |
        Where-Object { $_.Name -eq 'sample-test.ps1' -or $_.Name -like 'test-*.ps1' } |
            ForEach-Object Name |
                Sort-Object
)
Assert-SpsEqual -Actual (($manifestPaths | Sort-Object) -join '|') -Expected ($diskPaths -join '|') -Message 'Every test script on disk must be classified in test-suite.psd1'

foreach ($entry in $entries) {
    Assert-SpsTest -Condition (-not [string]::IsNullOrWhiteSpace([string]$entry.Name)) -Message "A test entry for '$($entry.Path)' is missing its display name"
    Assert-SpsTest -Condition (Test-Path -LiteralPath (Join-Path $PSScriptRoot $entry.Path) -PathType Leaf) -Message "Classified test is missing: $($entry.Path)"
}

foreach ($entry in @($manifest.Deterministic) + @($manifest.Environment) + @($manifest.Package)) {
    Assert-SpsTest -Condition ([int]$entry.TimeoutSeconds -gt 0) -Message "$($entry.Path) must declare a positive timeout"
}
foreach ($entry in @($manifest.Environment) + @($manifest.Package)) {
    Assert-SpsTest -Condition (-not [string]::IsNullOrWhiteSpace([string]$entry.Requires)) -Message "$($entry.Path) must document its external prerequisite"
}

if (-not (Complete-SpsTestSuite)) { exit 1 }
exit 0
