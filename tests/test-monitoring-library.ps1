<#
.SYNOPSIS
    Run the reusable WinUI monitoring-library test project from the test root.
.DESCRIPTION
    Provides a repository-level entrypoint for sink isolation, remote-state, file
    flushing, and sensitive-value redaction tests implemented with MSTest.
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'WinUI monitoring library checks'

$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$projectPath = Join-Path $repositoryRoot 'windows/ui/winui3/SuperpowerShell.Monitoring.Tests/SuperpowerShell.Monitoring.Tests.csproj'
$dotnet = Get-Command dotnet -ErrorAction SilentlyContinue
Assert-SpsTest -Condition ($null -ne $dotnet) -Message 'The .NET SDK is required for monitoring-library tests'
Assert-SpsTest -Condition (Test-Path -LiteralPath $projectPath -PathType Leaf) -Message 'The monitoring test project must exist'

if ($dotnet -and (Test-Path -LiteralPath $projectPath -PathType Leaf)) {
    $result = Invoke-SpsTestProcess -FilePath $dotnet.Source -WorkingDirectory $repositoryRoot -TimeoutSeconds 300 -ArgumentList @(
        'test', $projectPath, '--configuration', 'Release', '--nologo'
    )
    Assert-SpsTest -Condition (-not $result.TimedOut) -Message 'Monitoring tests must finish within five minutes'
    Assert-SpsEqual -Actual $result.ExitCode -Expected 0 -Message "Monitoring tests must pass: $($result.CombinedOutput)"
    Assert-SpsTest -Condition ($result.CombinedOutput -match '(?i)Passed') -Message 'Monitoring test output must report passed tests'
}

if (-not (Complete-SpsTestSuite)) { exit 1 }
exit 0
