<#
.SYNOPSIS
    Validate source and packaged execution contracts in the shared tool runtime.
.DESCRIPTION
    Uses an isolated synthetic package to exercise output containment, catalog
    resolution, integrity validation, immutable branding, and failure behavior.
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'Shared tool runtime contract checks'

$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$sourceRuntime = Join-Path $repositoryRoot 'script-style/tool-runtime.ps1'
$sourceBranding = Join-Path $repositoryRoot 'script-style/branding.ps1'
$temporaryRoot = New-SpsTestDirectory -Prefix 'sps runtime contracts'
$packageRoot = Join-Path $temporaryRoot 'Package With Spaces'
$outputRoot = Join-Path $temporaryRoot 'Output With Spaces'
$runtimeDirectory = Join-Path $packageRoot 'script-style'
$toolDirectory = Join-Path $packageRoot 'windows/test'
$runtimeCopy = Join-Path $runtimeDirectory 'tool-runtime.ps1'
$brandingCopy = Join-Path $runtimeDirectory 'branding.ps1'
$firstScript = Join-Path $toolDirectory 'first-tool.ps1'
$secondScript = Join-Path $toolDirectory 'second-tool.ps1'
$firstExe = Join-Path $toolDirectory 'first-tool.exe'
$secondExe = Join-Path $toolDirectory 'second-tool.exe'
$manifestPath = Join-Path $packageRoot 'standalone-tools-manifest.json'
$oldPackagedRoot = [Environment]::GetEnvironmentVariable('SPS_PACKAGED_ROOT', 'Process')
$oldOutputRoot = [Environment]::GetEnvironmentVariable('SPS_OUTPUT_ROOT', 'Process')

try {
    [void](New-Item -ItemType Directory -Path $runtimeDirectory, $toolDirectory, $outputRoot -Force)
    Copy-Item -LiteralPath $sourceRuntime -Destination $runtimeCopy
    Copy-Item -LiteralPath $sourceBranding -Destination $brandingCopy
    Set-Content -LiteralPath $firstScript -Encoding utf8 -Value "'first'"
    Set-Content -LiteralPath $secondScript -Encoding utf8 -Value "'second'"
    [IO.File]::WriteAllBytes($firstExe, [byte[]](1, 2, 3))
    [IO.File]::WriteAllBytes($secondExe, [byte[]](4, 5, 6))

    $manifest = [ordered]@{
        schemaVersion = 1
        product = 'Superpower Shell Standalone Tools'
        version = '9.9.9-test'
        toolCount = 2
        supportFiles = @(
            [ordered]@{
                path = 'script-style/tool-runtime.ps1'
                sha256 = (Get-FileHash -LiteralPath $runtimeCopy -Algorithm SHA256).Hash.ToLowerInvariant()
            },
            [ordered]@{
                path = 'script-style/branding.ps1'
                sha256 = (Get-FileHash -LiteralPath $brandingCopy -Algorithm SHA256).Hash.ToLowerInvariant()
            }
        )
        tools = @(
            [ordered]@{
                name = 'first-tool'; category = 'test'; version = '9.9.9-test'
                scriptPath = 'windows/test/first-tool.ps1'; exePath = 'windows/test/first-tool.exe'
                sourceSha256 = (Get-FileHash -LiteralPath $firstScript -Algorithm SHA256).Hash.ToLowerInvariant()
            },
            [ordered]@{
                name = 'second-tool'; category = 'test'; version = '9.9.9-test'
                scriptPath = 'windows/test/second-tool.ps1'; exePath = 'windows/test/second-tool.exe'
                sourceSha256 = (Get-FileHash -LiteralPath $secondScript -Algorithm SHA256).Hash.ToLowerInvariant()
            }
        )
    }
    $manifest | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $manifestPath -Encoding utf8

    [Environment]::SetEnvironmentVariable('SPS_PACKAGED_ROOT', $packageRoot, 'Process')
    [Environment]::SetEnvironmentVariable('SPS_OUTPUT_ROOT', $outputRoot, 'Process')
    . $runtimeCopy

    Assert-SpsTest -Condition $SpsPackagedMode -Message 'A valid SPS_PACKAGED_ROOT must enable packaged mode'
    Assert-SpsEqual -Actual (Resolve-SpsToolOutputPath -RelativePath 'first-tool/report.json') -Expected (Join-Path $outputRoot 'first-tool/report.json') -Message 'Packaged relative outputs must resolve beneath SPS_OUTPUT_ROOT'
    $explicitPath = Join-Path $temporaryRoot 'Explicit/report.json'
    Assert-SpsEqual -Actual (Resolve-SpsToolOutputPath -RelativePath $explicitPath) -Expected $explicitPath -Message 'Absolute caller output paths must retain precedence'
    Assert-SpsThrow -Action { Resolve-SpsToolOutputPath -RelativePath '../escape.json' | Out-Null } -Message 'Relative output traversal must be rejected' -MessagePattern '*escapes*'

    $catalog = @(Get-SpsPackagedToolCatalog)
    Assert-SpsEqual -Actual $catalog.Count -Expected 2 -Message 'A complete package catalog must load'
    Assert-SpsEqual -Actual (Resolve-SpsToolCommand -Name 'first-tool' -Category 'test') -Expected $firstExe -Message 'Packaged command resolution must return its sibling EXE'
    Assert-SpsThrow -Action { Resolve-SpsToolCommand -Name 'missing-tool' | Out-Null } -Message 'Unknown packaged commands must fail clearly' -MessagePattern '*could not be resolved uniquely*'

    Assert-SpsPackageFile -Path $runtimeCopy
    $outputFile = Resolve-SpsToolOutputPath -RelativePath 'first-tool/nested/result.json'
    Initialize-SpsTool -ScriptPath $firstScript -OutputPath $outputFile
    Assert-SpsTest -Condition (Test-Path -LiteralPath (Split-Path -Parent $outputFile) -PathType Container) -Message 'Packaged initialization must create requested output directories'
    Assert-SpsThrow -Action { Initialize-SpsTool -ScriptPath (Join-Path $temporaryRoot 'outside.ps1') } -Message 'Packaged initialization must reject scripts outside the package' -MessagePattern '*outside SPS_PACKAGED_ROOT*'

    $firstBytes = [IO.File]::ReadAllBytes($firstScript)
    try {
        Add-Content -LiteralPath $firstScript -Value '# tampered'
        Assert-SpsThrow -Action { Assert-SpsPackageFile -Path $firstScript } -Message 'Manifest-backed script tampering must fail' -MessagePattern '*SHA-256*'
    }
    finally { [IO.File]::WriteAllBytes($firstScript, $firstBytes) }

    $originalVersion = $SpsPackageManifest.tools[1].version
    try {
        $SpsPackageManifest.tools[1].version = '0.0.0-mixed'
        Assert-SpsThrow -Action { Get-SpsPackagedToolCatalog | Out-Null } -Message 'Mixed-version packages must fail' -MessagePattern '*mixed-version*'
    }
    finally { $SpsPackageManifest.tools[1].version = $originalVersion }

    $originalCount = $SpsPackageManifest.toolCount
    try {
        $SpsPackageManifest.toolCount = 3
        Assert-SpsThrow -Action { Get-SpsPackagedToolCatalog | Out-Null } -Message 'Incomplete package manifests must fail' -MessagePattern '*incomplete*'
    }
    finally { $SpsPackageManifest.toolCount = $originalCount }

    $missingExe = "$secondExe.missing"
    Move-Item -LiteralPath $secondExe -Destination $missingExe
    try {
        Assert-SpsThrow -Action { Get-SpsPackagedToolCatalog | Out-Null } -Message 'Missing sibling command files must fail' -MessagePattern '*missing the command file*'
    }
    finally { Move-Item -LiteralPath $missingExe -Destination $secondExe }

    $probePath = Join-Path $temporaryRoot 'invalid-output-root-probe.ps1'
    Set-Content -LiteralPath $probePath -Encoding utf8 -Value '. $env:SPS_RUNTIME_PROBE'
    $invalidRootResult = Invoke-SpsTestProcess -FilePath (Get-Command pwsh).Source -ArgumentList @('-NoLogo', '-NoProfile', '-File', $probePath) -Environment @{
        SPS_PACKAGED_ROOT = $packageRoot
        SPS_OUTPUT_ROOT = 'relative-output'
        SPS_RUNTIME_PROBE = $runtimeCopy
    }
    Assert-SpsTest -Condition ($invalidRootResult.ExitCode -ne 0 -and $invalidRootResult.CombinedOutput -match 'SPS_OUTPUT_ROOT must be an absolute path') -Message 'Packaged mode must reject a relative SPS_OUTPUT_ROOT'

    [Environment]::SetEnvironmentVariable('SPS_PACKAGED_ROOT', $null, 'Process')
    [Environment]::SetEnvironmentVariable('SPS_OUTPUT_ROOT', $null, 'Process')
    . $sourceRuntime
    $sourceOutput = Resolve-SpsToolOutputPath -RelativePath 'runtime-contracts/source.json'
    Assert-SpsTest -Condition (-not $SpsPackagedMode -and $sourceOutput.StartsWith((Join-Path $repositoryRoot 'output'), [StringComparison]::OrdinalIgnoreCase)) -Message 'Source mode must retain repository-rooted output defaults'
    Assert-SpsEqual -Actual (Split-Path -Leaf (Resolve-SpsToolCommand -Name 'get-system-info' -Category 'system')) -Expected 'get-system-info.ps1' -Message 'Source command resolution must return the matching PowerShell script'
}
finally {
    [Environment]::SetEnvironmentVariable('SPS_PACKAGED_ROOT', $oldPackagedRoot, 'Process')
    [Environment]::SetEnvironmentVariable('SPS_OUTPUT_ROOT', $oldOutputRoot, 'Process')
    if (Test-Path -LiteralPath $temporaryRoot -PathType Container) {
        [IO.Directory]::Delete($temporaryRoot, $true)
    }
}

if (-not (Complete-SpsTestSuite)) { exit 1 }
exit 0
