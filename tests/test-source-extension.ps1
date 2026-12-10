<#
.SYNOPSIS
    Verify explicit source extensions and public-distribution isolation with inert fixtures.
.DESCRIPTION
    Creates separate temporary core and extension roots. Only harmless scripts that
    write a supplied value are executed; discovery, collision handling, runtime
    resolution, cache invalidation, and package boundaries never run security tools.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'Source extension boundaries'
$repositoryRoot = Split-Path -Parent $PSScriptRoot
$temporaryRoot = New-SpsTestDirectory -Prefix 'sps-extension'
$coreRoot = Join-Path $temporaryRoot 'core'
$extensionRoot = Join-Path $temporaryRoot 'companion'
$environmentNames = @('SPS_TOOLKIT_ROOT', 'SPS_EXTENSION_ROOT', 'SPS_DISABLE_UPDATE_CHECK', 'SPS_PACKAGED_ROOT', 'SPS_EXTENSION_RESULT', 'SPS_EXTENSION_DISCOVERY_MARKER')
$savedEnvironment = @{}
foreach ($name in $environmentNames) { $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name) }
try {
    $coreRuntime = Join-Path $coreRoot 'script-style'
    $coreWindows = Join-Path $coreRoot 'windows/test'
    $extensionWindows = Join-Path $extensionRoot 'windows/private-fixture'
    New-Item -ItemType Directory -Path $coreRuntime, $coreWindows, $extensionWindows, (Join-Path $coreRoot 'windows/purple') -Force | Out-Null
    foreach ($file in @('tool-runtime.ps1', 'extension-runtime.ps1', 'branding.ps1')) { Copy-Item -LiteralPath (Join-Path $repositoryRoot "script-style/$file") -Destination $coreRuntime }
    Set-Content -LiteralPath (Join-Path $coreWindows 'core-probe.ps1') -Value "param(); 'core fixture'" -Encoding utf8
    Set-Content -LiteralPath (Join-Path $coreRoot 'windows/purple/hidden-probe.ps1') -Value "throw 'A private core remnant must never execute.'" -Encoding utf8
    Set-Content -LiteralPath (Join-Path $extensionRoot 'sps-extension.psd1') -Value "@{ SchemaVersion = 1; Id = 'fixture-extension' }" -Encoding utf8
    Set-Content -LiteralPath (Join-Path $extensionWindows 'extension-probe.ps1') -Value @'
<#
.SYNOPSIS
    Write a literal fixture value.
#>
param([string]$Value = $(Set-Content -LiteralPath $env:SPS_EXTENSION_DISCOVERY_MARKER -Value 'default executed'))
Set-Content -LiteralPath $env:SPS_EXTENSION_RESULT -Value $Value -NoNewline
'@ -Encoding utf8
    $env:SPS_TOOLKIT_ROOT = $coreRoot
    $env:SPS_EXTENSION_ROOT = $null
    $env:SPS_PACKAGED_ROOT = $null
    $env:SPS_DISABLE_UPDATE_CHECK = '1'
    $env:SPS_EXTENSION_RESULT = Join-Path $temporaryRoot 'result.txt'
    $env:SPS_EXTENSION_DISCOVERY_MARKER = Join-Path $temporaryRoot 'must-not-exist.txt'
    $moduleManifest = Join-Path $repositoryRoot 'windows/cli/SuperpowerShell/SuperpowerShell.psd1'
    Import-Module $moduleManifest -Force
    $catalog = @(sps list --json | ConvertFrom-Json)
    Assert-SpsEqual -Actual $catalog.Count -Expected 1 -Message 'Core-only discovery must exclude private remnants and unselected companions'
    Assert-SpsEqual -Actual $catalog[0].Source -Expected 'core' -Message 'Core command provenance must be explicit'

    $env:SPS_EXTENSION_ROOT = $extensionRoot
    $catalog = @(sps list --json | ConvertFrom-Json)
    Assert-SpsEqual -Actual $catalog.Count -Expected 2 -Message 'Changing the explicit extension root must invalidate the discovery cache'
    $extensionCommand = $catalog | Where-Object Name -EQ 'extension-probe'
    Assert-SpsEqual -Actual $extensionCommand.Source -Expected 'fixture-extension' -Message 'Extension identity must survive catalog serialization'
    Assert-SpsEqual -Actual $extensionCommand.SourceRoot -Expected $extensionRoot -Message 'Source-root provenance must retain the separate companion path'
    Assert-SpsTest -Condition (-not (Test-Path -LiteralPath $env:SPS_EXTENSION_DISCOVERY_MARKER)) -Message 'Extension discovery must not evaluate defaults'
    sps extension-probe -Value '--no-color' --no-animation --no-color
    Assert-SpsEqual -Actual (Get-Content -LiteralPath $env:SPS_EXTENSION_RESULT -Raw) -Expected '--no-color' -Message 'An explicitly selected inert extension command must execute with literal values'
    Assert-SpsTest -Condition (-not (Test-Path -LiteralPath $env:SPS_EXTENSION_DISCOVERY_MARKER)) -Message 'Supplying a value must keep the fixture default inert'

    # Reuse the same CLI module instance, with no explicit catalog refresh.
    $marker = Join-Path $coreRoot '.sps-core-distribution'
    Set-Content -LiteralPath $marker -Value 'core only'
    Assert-SpsEqual -Actual (@(sps list --json | ConvertFrom-Json).Count) -Expected 1 -Message 'A new distribution marker must immediately hide cached extensions'
    Remove-Item -LiteralPath $marker
    Assert-SpsEqual -Actual (@(sps list --json | ConvertFrom-Json).Count) -Expected 2 -Message 'Removing the marker restores source discovery'
    $env:SPS_PACKAGED_ROOT = $coreRoot
    Assert-SpsEqual -Actual (@(sps list --json | ConvertFrom-Json).Count) -Expected 1 -Message 'Packaged execution must immediately hide cached extensions'
    $env:SPS_PACKAGED_ROOT = $null
    Assert-SpsEqual -Actual (@(sps list --json | ConvertFrom-Json).Count) -Expected 2 -Message 'Leaving packaged mode restores opted-in source extensions'
    $otherCore = Join-Path $temporaryRoot 'alternate-core'
    Copy-Item -LiteralPath $coreRoot -Destination $otherCore -Recurse
    Rename-Item -LiteralPath (Join-Path $otherCore 'windows/test/core-probe.ps1') -NewName 'alternate-probe.ps1'
    $env:SPS_TOOLKIT_ROOT = $otherCore
    $alternate = @(sps list --json | ConvertFrom-Json)
    Assert-SpsTest ($alternate.Name -contains 'alternate-probe' -and $alternate.Name -notcontains 'core-probe') 'Changing toolkit root switches cached core commands in the same process'
    $env:SPS_TOOLKIT_ROOT = $coreRoot
    Assert-SpsTest (@(sps list --json | ConvertFrom-Json).Name -contains 'core-probe') 'Returning to an earlier core selects its catalog'
    . (Join-Path $coreRuntime 'tool-runtime.ps1')
    Assert-SpsEqual -Actual (Resolve-SpsToolCommand -Name 'core-probe') -Expected (Join-Path $coreWindows 'core-probe.ps1') -Message 'Source runtime must resolve core dependencies'
    Assert-SpsEqual -Actual (Resolve-SpsToolCommand -Name 'extension-probe') -Expected (Join-Path $extensionWindows 'extension-probe.ps1') -Message 'Source runtime must resolve an opted-in companion dependency'
    Assert-SpsThrow -Action { Resolve-SpsToolCommand -Name 'hidden-probe' } -Message 'Core runtime must not resolve private remnants inside the core'

    $env:SPS_EXTENSION_ROOT = $null
    Assert-SpsEqual -Actual (@(sps list --json | ConvertFrom-Json).Count) -Expected 1 -Message 'Removing opt-in must remove extension commands from cached discovery'
    Assert-SpsThrow -Action { Resolve-SpsToolCommand -Name 'extension-probe' } -Message 'Removing opt-in must disable companion runtime resolution'

    $env:SPS_EXTENSION_ROOT = $extensionRoot
    Copy-Item -LiteralPath (Join-Path $coreWindows 'core-probe.ps1') -Destination $extensionWindows
    Import-Module $moduleManifest -Force
    Assert-SpsThrow -Action { sps list --json | Out-Null } -Message 'Duplicate core and companion names must fail instead of shadowing core commands' -MessagePattern '*unique*'
    $env:SPS_EXTENSION_ROOT = $coreRoot
    Import-Module $moduleManifest -Force
    Assert-SpsThrow -Action { sps list --json | Out-Null } -Message 'Extensions inside the core must be rejected' -MessagePattern '*outside the core*'
    $env:SPS_EXTENSION_ROOT = $extensionRoot
    Set-Content -LiteralPath (Join-Path $extensionRoot 'sps-extension.psd1') -Value "@{ SchemaVersion = 1; Id = 'core' }" -Encoding utf8
    Import-Module $moduleManifest -Force
    Assert-SpsThrow -Action { sps list --json | Out-Null } -Message 'An extension must not impersonate the core source identity' -MessagePattern '*reserved*'

    # A core distribution disables extensions even if their environment setting is
    # invalid. Release behavior must not depend on a developer's process settings.
    Set-Content -LiteralPath (Join-Path $coreRoot '.sps-core-distribution') -Value 'core only' -Encoding utf8
    Import-Module $moduleManifest -Force
    Assert-SpsEqual -Actual (@(sps list --json | ConvertFrom-Json).Count) -Expected 1 -Message 'Public distributions must ignore source extensions'
    Assert-SpsThrow -Action { Resolve-SpsToolCommand -Name 'extension-probe' } -Message 'Public runtime resolution must ignore source extensions'

    $env:SPS_EXTENSION_ROOT = $extensionRoot
    $builder = Join-Path $repositoryRoot 'windows/cli/build-windows-standalone-tools.ps1'
    $plan = & $builder -PlanOnly
    Assert-SpsEqual -Actual $plan.ToolCount -Expected 121 -Message 'Standalone plans must remain core-only with an extension configured'
}
finally {
    Remove-Module SuperpowerShell -Force -ErrorAction SilentlyContinue
    foreach ($name in $environmentNames) { [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name]) }
    $cleanupPath = [IO.Path]::GetFullPath($temporaryRoot)
    $cleanupPrefix = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar + 'sps-extension '
    if (-not $cleanupPath.StartsWith($cleanupPrefix, [StringComparison]::OrdinalIgnoreCase)) { throw 'Unexpected extension fixture cleanup path.' }
    Remove-Item -LiteralPath $cleanupPath -Recurse -Force
}
if (-not (Complete-SpsTestSuite)) { exit 1 }
exit 0
