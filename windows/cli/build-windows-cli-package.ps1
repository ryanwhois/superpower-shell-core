<#
.SYNOPSIS
    Build the standalone Windows SPS CLI package.
.DESCRIPTION
    Stages the Windows PowerShell toolkit, shared runtime, installation scripts,
    and release documentation into a versioned ZIP with a SHA-256 checksum.
#>
[CmdletBinding()]
param(
    [Parameter()]
    [ValidatePattern('^\d+\.\d+\.\d+$')]
    [string]$Version,

    [Parameter()]
    [string]$OutputDirectory
)

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
. $toolRuntimePath
Initialize-SpsTool -ScriptPath $PSCommandPath

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path

if ([string]::IsNullOrWhiteSpace($Version)) {
    $Version = (Get-Content -LiteralPath (Join-Path $repositoryRoot 'VERSION') -Raw).Trim()
}
$moduleManifest = Import-PowerShellDataFile (Join-Path $repositoryRoot 'windows/cli/SuperpowerShell/SuperpowerShell.psd1')
if ([string]$moduleManifest.ModuleVersion -ne $Version) {
    throw "Package version ($Version) does not match the module version ($($moduleManifest.ModuleVersion))."
}
if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
    $OutputDirectory = Join-Path $repositoryRoot 'output/build-windows-cli-package'
}

$outputRoot = [IO.Path]::GetFullPath($OutputDirectory)
New-Item -ItemType Directory -Path $outputRoot -Force | Out-Null
$stagingRoot = Join-Path $outputRoot "cli-staging-$([Guid]::NewGuid().ToString('N'))"
$artifactName = "superpower-shell-cli-$Version-windows-x64.zip"
$artifactPath = Join-Path $outputRoot $artifactName

try {
    New-Item -ItemType Directory -Path $stagingRoot -Force | Out-Null
    # Installed release payloads never inherit a developer's private extension opt-in.
    Set-Content -LiteralPath (Join-Path $stagingRoot '.sps-core-distribution') -Value 'Core distribution: private extensions disabled.' -Encoding utf8
    $windowsDestination = Join-Path $stagingRoot 'windows'
    New-Item -ItemType Directory -Path $windowsDestination -Force | Out-Null
    Get-ChildItem -LiteralPath (Join-Path $repositoryRoot 'windows') -Force |
        Where-Object { $_.Name -notin @('ui', 'purple', '_restricted_red') } |
        Copy-Item -Destination $windowsDestination -Recurse -Force
    Remove-Item -LiteralPath (Join-Path $windowsDestination 'cli/build-windows-cli-package.ps1') -Force
    Remove-Item -LiteralPath (Join-Path $windowsDestination 'cli/build-windows-standalone-tools.ps1') -Force
    Remove-Item -LiteralPath (Join-Path $windowsDestination 'cli/standalone-launcher') -Recurse -Force
    Copy-Item -LiteralPath (Join-Path $repositoryRoot 'script-style') -Destination $stagingRoot -Recurse -Force
    # Ship authored guides only; local website caches and prior builds are not release input.
    $documentationDestination = Join-Path $stagingRoot 'docs'
    New-Item -ItemType Directory -Path $documentationDestination -Force | Out-Null
    Get-ChildItem -LiteralPath (Join-Path $repositoryRoot 'docs') -File -Filter '*.md' |
        Copy-Item -Destination $documentationDestination -Force
    foreach ($fileName in @('VERSION', 'README.md', 'INSTALLATION.md', 'CHANGELOG.md', 'LICENSE', 'THIRD-PARTY-NOTICES.md')) {
        Copy-Item -LiteralPath (Join-Path $repositoryRoot $fileName) -Destination $stagingRoot -Force
    }
    if (Test-Path -LiteralPath $artifactPath) {
        Remove-Item -LiteralPath $artifactPath -Force
    }
    Compress-Archive -Path (Join-Path $stagingRoot '*') -DestinationPath $artifactPath -CompressionLevel Optimal
    $hash = (Get-FileHash -LiteralPath $artifactPath -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  $artifactName" | Set-Content -LiteralPath "$artifactPath.sha256" -Encoding ascii
}
finally {
    if (Test-Path -LiteralPath $stagingRoot) {
        Remove-Item -LiteralPath $stagingRoot -Recurse -Force
    }
}

Write-Information "CLI package created: $artifactPath" -InformationAction Continue
Write-Information "Checksum created: $artifactPath.sha256" -InformationAction Continue
