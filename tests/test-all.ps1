<#
.SYNOPSIS
    Run the complete classified Superpower Shell test suite.
.DESCRIPTION
    Runs every deterministic test by default. Environment-dependent tests are
    opt-in, and standalone-package acceptance runs when a package or pinned
    runtime archive is supplied. Every child runs in an isolated pwsh process.
.PARAMETER IncludeEnvironment
    Include tests requiring live network, inventory providers, or package managers.
.PARAMETER StandalonePackagePath
    Existing standalone tools ZIP to validate with the package acceptance suite.
.PARAMETER PowerShellArchivePath
    Official pinned PowerShell archive used to build and validate a local package.
.PARAMETER OutputJson
    Optional path for the machine-readable suite result.
#>
[CmdletBinding()]
param(
    [switch]$IncludeEnvironment,
    [string]$StandalonePackagePath,
    [string]$PowerShellArchivePath,
    [string]$OutputJson
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$manifest = Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'test-suite.psd1')
$pwshPath = (Get-Command pwsh).Source
$selected = [Collections.Generic.List[object]]::new()
foreach ($entry in @($manifest.Deterministic)) { $selected.Add([pscustomobject]@{ Tier = 'Deterministic'; Entry = $entry; Arguments = @() }) }
if ($IncludeEnvironment) {
    foreach ($entry in @($manifest.Environment)) { $selected.Add([pscustomobject]@{ Tier = 'Environment'; Entry = $entry; Arguments = @() }) }
}

if (-not [string]::IsNullOrWhiteSpace($StandalonePackagePath) -or -not [string]::IsNullOrWhiteSpace($PowerShellArchivePath)) {
    $packageArguments = @()
    if (-not [string]::IsNullOrWhiteSpace($StandalonePackagePath)) {
        $packageArguments += @('-PackagePath', [IO.Path]::GetFullPath($StandalonePackagePath))
    }
    if (-not [string]::IsNullOrWhiteSpace($PowerShellArchivePath)) {
        $packageArguments += @('-PowerShellArchivePath', [IO.Path]::GetFullPath($PowerShellArchivePath))
    }
    foreach ($entry in @($manifest.Package)) { $selected.Add([pscustomobject]@{ Tier = 'Package'; Entry = $entry; Arguments = $packageArguments }) }
}

$results = [Collections.Generic.List[object]]::new()
$suiteStarted = Get-Date
Write-Host "Running $($selected.Count) classified SPS test(s)..." -ForegroundColor Cyan

foreach ($selection in $selected) {
    $entry = $selection.Entry
    $testPath = Join-Path $PSScriptRoot $entry.Path
    Write-Host "-> [$($selection.Tier)] $($entry.Name)" -ForegroundColor Yellow
    $started = Get-Date
    $result = Invoke-SpsTestProcess -FilePath $pwshPath -WorkingDirectory $repositoryRoot -TimeoutSeconds ([int]$entry.TimeoutSeconds) -ArgumentList (@(
            '-NoLogo', '-NoProfile', '-File', $testPath
        ) + @($selection.Arguments))
    $duration = [math]::Round(((Get-Date) - $started).TotalSeconds, 3)
    $status = if ($result.ExitCode -eq 0) { 'Passed' } elseif ($result.TimedOut) { 'TimedOut' } else { 'Failed' }
    $results.Add([pscustomobject]@{
            Name = [string]$entry.Name
            Path = [string]$entry.Path
            Tier = [string]$selection.Tier
            Status = $status
            ExitCode = $result.ExitCode
            DurationSeconds = $duration
            Output = $result.CombinedOutput.Trim()
        })
    if ($status -eq 'Passed') {
        Write-Host "PASS: $($entry.Name) ($duration s)" -ForegroundColor Green
    }
    else {
        Write-Host "$status`: $($entry.Name) ($duration s)" -ForegroundColor Red
        if (-not [string]::IsNullOrWhiteSpace($result.CombinedOutput)) {
            Write-Host $result.CombinedOutput -ForegroundColor DarkGray
        }
    }
}

$summary = [pscustomobject]@{
    SchemaVersion = 1
    GeneratedAt = (Get-Date).ToUniversalTime().ToString('o')
    DurationSeconds = [math]::Round(((Get-Date) - $suiteStarted).TotalSeconds, 3)
    SelectedTests = $results.Count
    Passed = @($results | Where-Object Status -EQ 'Passed').Count
    Failed = @($results | Where-Object Status -EQ 'Failed').Count
    TimedOut = @($results | Where-Object Status -EQ 'TimedOut').Count
    EnvironmentIncluded = [bool]$IncludeEnvironment
    PackageIncluded = @($results | Where-Object Tier -EQ 'Package').Count -gt 0
    Results = @($results)
}

if (-not [string]::IsNullOrWhiteSpace($OutputJson)) {
    $outputPath = [IO.Path]::GetFullPath($OutputJson)
    $outputDirectory = Split-Path -Parent $outputPath
    if (-not (Test-Path -LiteralPath $outputDirectory -PathType Container)) {
        [void](New-Item -ItemType Directory -Path $outputDirectory -Force)
    }
    $summary | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $outputPath -Encoding utf8
}

Write-Host "Complete suite: $($summary.Passed) passed, $($summary.Failed) failed, $($summary.TimedOut) timed out in $($summary.DurationSeconds) seconds." -ForegroundColor $(if ($summary.Failed -or $summary.TimedOut) { 'Red' } else { 'Green' })
if ($summary.Failed -or $summary.TimedOut) { exit 1 }
exit 0
