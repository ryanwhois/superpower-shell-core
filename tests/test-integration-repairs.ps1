<#
.SYNOPSIS
    Verify installer and workflow repairs with inert extracted functions.
.DESCRIPTION
    No operational command is executed. Temporary source and target fixtures
    exercise staging, platform selection, missing artifacts and child failures.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'Integration repair fixtures'
$root = Split-Path -Parent $PSScriptRoot
$scratch = New-SpsTestDirectory -Prefix 'sps-integration'
function Get-FunctionText([string]$File, [string[]]$Names) {
    $ast = [Management.Automation.Language.Parser]::ParseFile($File, [ref]$null, [ref]$null)
    return ($ast.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] }, $true) | Where-Object Name -In $Names | ForEach-Object { $_.Extent.Text }) -join "`n"
}
. ([scriptblock]::Create((Get-FunctionText (Join-Path $root 'windows/cli/install-toolkit.ps1') @('Resolve-Platform','Copy-FeaturePayload'))))
Assert-SpsEqual (Resolve-Platform 'Auto') $(if ($IsWindows) { 'Windows' } else { 'Linux' }) 'Auto resolves the current platform'
Assert-SpsEqual (Resolve-Platform 'Linux') 'Linux' 'Explicit platform is preserved'
function Write-InstallLog { param($Message,$Level,$Color) }
$source = Join-Path $scratch 'source/windows'; $destination = Join-Path $scratch 'installed'
New-Item -ItemType Directory -Path "$source/system", "$source/purple", "$source/_restricted_red", "$source/ui", "$scratch/source/script-style", $destination -Force | Out-Null
foreach ($category in @('system','purple','_restricted_red','ui')) { Set-Content -LiteralPath "$source/$category/sentinel.ps1" -Value '# Inert source fixture.' }
Set-Content -LiteralPath "$scratch/source/script-style/tool-runtime.ps1" -Value '# Inert runtime fixture.'
Copy-FeaturePayload -Feature ([pscustomobject]@{Id='windows-toolkit';Name='Fixture';Source=$source;TargetSubdir='windows'}) -DestinationRoot $destination
Assert-SpsTest (Test-Path "$destination/script-style/tool-runtime.ps1") 'Toolkit-only install includes shared runtime'
Assert-SpsTest (Test-Path "$destination/.sps-core-distribution") 'Installed distribution disables source extensions'
foreach ($category in @('purple','_restricted_red','ui')) { Assert-SpsTest (-not (Test-Path "$destination/windows/$category")) "Staging omits $category" }
. ([scriptblock]::Create((Get-FunctionText (Join-Path $root 'windows/tasks/run-windows-security-suite.ps1') @('Add-ResultRecord','Invoke-ToolStep'))))
$fixture = Join-Path $source 'system/sentinel.ps1'
foreach ($case in @('throw','exit','missing','success')) {
    $script:Results = @(); $artifact = Join-Path $scratch "$case.json"
    $action = switch ($case) { 'throw' { { throw 'Injected failure' } }; 'exit' { { $global:LASTEXITCODE = 17 } }; 'missing' { {} }; 'success' { { Set-Content -LiteralPath $artifact -Value '{}' } } }
    $global:LASTEXITCODE = 99
    Invoke-ToolStep -Script 'fixture' -Path $fixture -Action $action -OutputJson $artifact -Message 'Caller message'
    Assert-SpsEqual $Results[0].Status $(if ($case -eq 'success') { 'OK' } else { 'ERROR' }) "Workflow records $case accurately"
}
$script:Results = @()
Invoke-ToolStep -Script 'missing' -Path '' -Action { throw 'Must not execute' }
Assert-SpsEqual $Results[0].Status 'ERROR' 'Missing dependency is recorded as a failed step'
$profileFixture = Join-Path $scratch 'fixture-profile.ps1'
$profileWriter = Join-Path $scratch 'write-profile.ps1'
$profileReader = Join-Path $scratch 'read-profile.ps1'
@'
param($Helper, $TemporaryProfile)
$PROFILE = $TemporaryProfile
& $Helper -PersistProfile
'@ | Set-Content -LiteralPath $profileWriter
@'
param($TemporaryProfile)
. $TemporaryProfile
if (-not (Get-Alias wss -ErrorAction SilentlyContinue)) { exit 9 }
'@ | Set-Content -LiteralPath $profileReader
$pwsh = (Get-Command pwsh | Select-Object -First 1).Source
& $pwsh -NoProfile -File $profileWriter (Join-Path $root 'windows/utils/register-windows-command-aliases.ps1') $profileFixture | Out-Null
Assert-SpsEqual $LASTEXITCODE 0 'Alias helper writes an isolated profile fixture'
& $pwsh -NoProfile -File $profileReader $profileFixture | Out-Null
Assert-SpsEqual $LASTEXITCODE 0 'Persisted aliases register in a fresh shell without invoking targets'
if (-not (Complete-SpsTestSuite)) { exit 1 }
exit 0
