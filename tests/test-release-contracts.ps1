<#
.SYNOPSIS
    Validate Windows artifact, manifest, provenance, and signing contracts.
.DESCRIPTION
    Exercises the standalone builder's non-mutating plan and statically verifies
    the native launcher and release workflow boundaries without signing secrets.
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'Release and packaging contract checks'

$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$version = (Get-Content -LiteralPath (Join-Path $repositoryRoot 'VERSION') -Raw).Trim()
$moduleManifestPath = Join-Path $repositoryRoot 'windows/cli/SuperpowerShell/SuperpowerShell.psd1'
$moduleManifest = Import-PowerShellDataFile -LiteralPath $moduleManifestPath
$builderPath = Join-Path $repositoryRoot 'windows/cli/build-windows-standalone-tools.ps1'
$workflowPath = Join-Path $repositoryRoot '.github/workflows/build-main-windows.yml'
$launcherPath = Join-Path $repositoryRoot 'windows/cli/standalone-launcher/standalone-launcher.cpp'
$launcherProjectPath = Join-Path $repositoryRoot 'windows/cli/standalone-launcher/standalone-launcher.vcxproj'
$launcherManifestPath = Join-Path $repositoryRoot 'windows/cli/standalone-launcher/standalone-launcher.manifest'
$temporaryRoot = New-SpsTestDirectory -Prefix 'sps release contracts'

try {
    Assert-SpsEqual -Actual ([string]$moduleManifest.ModuleVersion) -Expected $version -Message 'VERSION and the SPS module version must match'
    $identity = ([xml](Get-Content "$repositoryRoot/windows/ui/winui3/SuperpowerShell.UI/Package.appxmanifest" -Raw)).Package.Identity
    Assert-SpsEqual -Actual $identity.Version -Expected "$version.0" -Message 'MSIX must match VERSION'
    $plannedOutput = Join-Path $temporaryRoot 'not-created/release'
    $plan = & $builderPath -Version $version -OutputDirectory $plannedOutput -PlanOnly
    Assert-SpsEqual -Actual $plan.Version -Expected $version -Message 'PlanOnly must report the requested version'
    Assert-SpsEqual -Actual $plan.Architecture -Expected 'windows-x64' -Message 'The initial standalone architecture must remain Windows x64'
    Assert-SpsEqual -Actual $plan.ToolCount -Expected 121 -Message 'PlanOnly must use the complete SPS catalog'
    Assert-SpsEqual -Actual $plan.RuntimeVersion -Expected '7.6.5' -Message 'PlanOnly must report the pinned portable runtime'
    Assert-SpsEqual -Actual $plan.RuntimeArchiveSha256 -Expected '32eb8f6cdce08f86e987d625a2733e54ac3e289ae7e1621b14c0b5bcec2434ea' -Message 'The portable runtime archive hash must stay pinned'
    Assert-SpsEqual -Actual $plan.RuntimeArchiveUrl -Expected 'https://github.com/PowerShell/PowerShell/releases/download/v7.6.5/PowerShell-7.6.5-win-x64.zip' -Message 'The portable runtime archive URL must stay version-pinned'
    Assert-SpsEqual -Actual (Split-Path -Leaf $plan.ArtifactPath) -Expected "superpower-shell-tools-$version-windows-x64.zip" -Message 'Standalone artifact naming must be stable'
    Assert-SpsTest -Condition (-not (Test-Path -LiteralPath $plannedOutput)) -Message 'PlanOnly must not create output directories or artifacts'
    Assert-SpsThrow -Action { & $builderPath -Version '0.0.0-test-mismatch' -OutputDirectory $plannedOutput -PlanOnly | Out-Null } -Message 'The builder must reject module/package version drift' -MessagePattern '*does not match*'

    $builderTokens = $null
    $builderErrors = $null
    $builderAst = [Management.Automation.Language.Parser]::ParseFile($builderPath, [ref]$builderTokens, [ref]$builderErrors)
    Assert-SpsEqual -Actual @($builderErrors).Count -Expected 0 -Message 'The standalone builder must parse'
    $builderParameters = @($builderAst.ParamBlock.Parameters.Name.VariablePath.UserPath)
    $expectedParameters = @('Version', 'OutputDirectory', 'PowerShellArchivePath', 'SigningCertificateThumbprint', 'RequireSignature', 'PlanOnly')
    Assert-SpsEqual -Actual (($builderParameters | Sort-Object) -join '|') -Expected (($expectedParameters | Sort-Object) -join '|') -Message 'The standalone builder public parameter surface changed'

    $builderContent = Get-Content -LiteralPath $builderPath -Raw
    foreach ($requiredText in @(
            'New-FileCatalog',
            'standalone-tools-manifest.json',
            'standalone-tools.cat',
            'New-DeterministicZip',
            'Get-AuthenticodeSignature',
            '/tr $timestampUrl /td SHA256',
            'releaseReady',
            'supportFiles'
        )) {
        Assert-SpsTest -Condition ($builderContent.Contains($requiredText, [StringComparison]::OrdinalIgnoreCase)) -Message "The standalone builder must retain '$requiredText'"
    }

    $workflowContent = Get-Content -LiteralPath $workflowPath -Raw
    foreach ($requiredText in @(
            'SPS_CODE_SIGNING_PFX_BASE64',
            'SPS_CODE_SIGNING_PFX_PASSWORD',
            '-RequireSignature',
            'test-standalone-tools.ps1',
            'schemaVersion = 2',
            "elseif (`$_.Name -like 'superpower-shell-tools-*')",
            "status = 'valid-timestamped'",
            'if: always()',
            'Remove ephemeral signing material'
        )) {
        Assert-SpsTest -Condition ($workflowContent.Contains($requiredText, [StringComparison]::OrdinalIgnoreCase)) -Message "The Windows release workflow must retain '$requiredText'"
    }
    Assert-SpsTest -Condition ($workflowContent -match '(?s)Import release code-signing certificate.+Build signed standalone tools package.+Validate standalone tools package.+Remove ephemeral signing material') -Message 'Signing import, build, validation, and cleanup must remain ordered'

    $launcherContent = Get-Content -LiteralPath $launcherPath -Raw
    foreach ($requiredText in @(
            '--sps-launcher-diagnostics',
            'standalone-tools-manifest.json',
            'runtime\\pwsh\\pwsh.exe',
            'SPS_PACKAGED_ROOT',
            'SPS_TOOL_NAME',
            'SPS_OUTPUT_ROOT',
            'CreateProcessW',
            'GetExitCodeProcess',
            'RequireCatalogMember',
            'VerifyTrustedSignature'
        )) {
        Assert-SpsTest -Condition ($launcherContent.Contains($requiredText, [StringComparison]::OrdinalIgnoreCase)) -Message "The launcher must retain '$requiredText'"
    }

    $projectContent = Get-Content -LiteralPath $launcherProjectPath -Raw
    Assert-SpsTest -Condition ($projectContent -match '<Platform>x64</Platform>') -Message 'The launcher project must target x64'
    Assert-SpsTest -Condition ($projectContent -match '<RuntimeLibrary>MultiThreaded</RuntimeLibrary>') -Message 'The launcher must use the static MSVC runtime'
    Assert-SpsTest -Condition ($projectContent -match '<TreatWarningAsError>true</TreatWarningAsError>') -Message 'The launcher must treat compiler warnings as errors'
    Assert-SpsTest -Condition ((Get-Content -LiteralPath $launcherManifestPath -Raw) -match 'requestedExecutionLevel level="asInvoker"') -Message 'The launcher must run as the current user'

    $cliBuilder = Get-Content -LiteralPath (Join-Path $repositoryRoot 'windows/cli/build-windows-cli-package.ps1') -Raw
    $uiBuilder = Get-Content -LiteralPath (Join-Path $repositoryRoot 'windows/ui/winui3/build-winui3.ps1') -Raw
    Assert-SpsTest -Condition ($cliBuilder -match 'build-windows-standalone-tools|standalone-launcher') -Message 'The CLI builder must explicitly exclude standalone build material'
    Assert-SpsTest -Condition ($uiBuilder -match 'build-windows-standalone-tools|standalone-launcher') -Message 'The WinUI builder must explicitly exclude standalone build material'

    $trackedExecutables = @(git -C $repositoryRoot ls-files '*.exe')
    Assert-SpsEqual -Actual $trackedExecutables.Count -Expected 0 -Message 'Generated executables must not be tracked'
    foreach ($requiredPath in @('THIRD-PARTY-NOTICES.md', 'docs/standalone-tools.md', 'LICENSE', 'VERSION')) {
        Assert-SpsTest -Condition (Test-Path -LiteralPath (Join-Path $repositoryRoot $requiredPath) -PathType Leaf) -Message "Required standalone distribution source material is missing: $requiredPath"
    }
}
finally {
    if (Test-Path -LiteralPath $temporaryRoot -PathType Container) {
        [IO.Directory]::Delete($temporaryRoot, $true)
    }
}

if (-not (Complete-SpsTestSuite)) { exit 1 }
exit 0
