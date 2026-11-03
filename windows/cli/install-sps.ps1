<#
.SYNOPSIS
    Install the Superpower Shell CLI for PowerShell.
.DESCRIPTION
    Deploys the Windows toolkit and shared runtime, installs the SuperpowerShell
    module into a standard PowerShell module path, and verifies the sps command.
.PARAMETER Scope
    Installs for the current user by default, or for all users when elevated.
.PARAMETER ToolkitRoot
    Destination for the Windows scripts and shared runtime.
.PARAMETER ModuleRoot
    Optional module root override, primarily for portable installs and tests.
.PARAMETER SourceRoot
    Repository or extracted package root containing windows and script-style.
.PARAMETER SkipToolkitCopy
    Registers the module against an already-staged ToolkitRoot.
.PARAMETER PlanOnly
    Shows the installation plan without writing files.
.PARAMETER Force
    Replaces an existing module version and merges toolkit payload updates.
.EXAMPLE
    pwsh ./windows/cli/install-sps.ps1
.EXAMPLE
    pwsh ./windows/cli/install-sps.ps1 -Scope CurrentUser -Force
#>
[CmdletBinding()]
param(
	[ValidateSet('CurrentUser', 'AllUsers')]
	[string]$Scope = 'CurrentUser',
	[string]$ToolkitRoot,
	[string]$ModuleRoot,
	[string]$SourceRoot,
	[switch]$SkipToolkitCopy,
	[switch]$PlanOnly,
	[switch]$Force
)

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
. $toolRuntimePath
Initialize-SpsTool -ScriptPath $PSCommandPath

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$sourceRootToUse = if ($SourceRoot) {
	[IO.Path]::GetFullPath($SourceRoot)
}
else {
	[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
}

$consoleModule = Join-Path $sourceRootToUse 'windows/cli/SuperpowerShell/SuperpowerShellConsole.psm1'
if (-not (Test-Path -LiteralPath $consoleModule -PathType Leaf)) {
	throw "SPS console utilities were not found at $consoleModule"
}
Import-Module $consoleModule -Force -Scope Local

if (-not $IsWindows) {
	throw 'The SPS CLI installer currently targets Windows with PowerShell 7 or newer.'
}
if ($PSVersionTable.PSVersion.Major -lt 7) {
	throw 'SPS requires PowerShell 7 or newer.'
}

function Get-SpsInstallModuleRoot {
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)][string]$InstallScope,
		[string]$RequestedRoot
	)

	if ($RequestedRoot) {
		return [IO.Path]::GetFullPath($RequestedRoot)
	}

	if ($InstallScope -eq 'AllUsers') {
		return Join-Path $env:ProgramFiles 'PowerShell/Modules'
	}

	return Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'PowerShell/Modules'
}

function Copy-SpsDirectoryContent {
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)][string]$Source,
		[Parameter(Mandatory)][string]$Destination,
		[string[]]$ExcludeName = @()
	)

	if (-not (Test-Path -LiteralPath $Source -PathType Container)) {
		throw "Required SPS source directory was not found: $Source"
	}
	if (-not (Test-Path -LiteralPath $Destination -PathType Container)) {
		New-Item -ItemType Directory -Path $Destination -Force | Out-Null
	}

	Get-ChildItem -LiteralPath $Source -Force | Where-Object Name -NotIn $ExcludeName | ForEach-Object {
		Copy-Item -LiteralPath $_.FullName -Destination $Destination -Recurse -Force
	}
}

$toolkitRootToUse = if ($ToolkitRoot) {
	[IO.Path]::GetFullPath($ToolkitRoot)
}
elseif ($Scope -eq 'AllUsers') {
	Join-Path $env:ProgramFiles 'Superpower Shell/Superpower Shell'
}
else {
	Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Superpower Shell/Superpower Shell'
}

$sourceModuleRoot = Join-Path $sourceRootToUse 'windows/cli/SuperpowerShell'
$sourceManifest = Join-Path $sourceModuleRoot 'SuperpowerShell.psd1'
if (-not (Test-Path -LiteralPath $sourceManifest -PathType Leaf)) {
	throw "SPS module manifest was not found at $sourceManifest"
}
$manifestData = Import-PowerShellDataFile -LiteralPath $sourceManifest
$moduleVersion = [string]$manifestData.ModuleVersion
$moduleBase = Get-SpsInstallModuleRoot -InstallScope $Scope -RequestedRoot $ModuleRoot
$targetModuleRoot = Join-Path $moduleBase "SuperpowerShell/$moduleVersion"
$targetManifest = Join-Path $targetModuleRoot 'SuperpowerShell.psd1'

Write-SpsBanner
Write-SpsSection -Title 'Installation Plan'
Write-SpsStatus -Level Info -Message "Scope: $Scope"
Write-SpsStatus -Level Info -Message "Toolkit: $toolkitRootToUse"
Write-SpsStatus -Level Info -Message "Module: $targetModuleRoot"

if ($PlanOnly) {
	Write-SpsStatus -Level Warning -Message 'Plan only; no files were changed.'
	return
}

if ((Test-Path -LiteralPath $targetModuleRoot) -and -not $Force) {
	throw "SPS $moduleVersion is already installed at $targetModuleRoot. Use -Force to replace it."
}

if (-not $SkipToolkitCopy) {
	Invoke-SpsSpinner -Message 'Deploying Windows toolkit' -Action {
		Copy-SpsDirectoryContent -Source (Join-Path $sourceRootToUse 'windows') -Destination (Join-Path $toolkitRootToUse 'windows') -ExcludeName @('ui', 'purple', '_restricted_red')
		Copy-SpsDirectoryContent -Source (Join-Path $sourceRootToUse 'script-style') -Destination (Join-Path $toolkitRootToUse 'script-style')
		$distributionMarker = Join-Path $sourceRootToUse '.sps-core-distribution'
		if (Test-Path -LiteralPath $distributionMarker -PathType Leaf) { Copy-Item -LiteralPath $distributionMarker -Destination $toolkitRootToUse -Force }
	} | Out-Null
}
else {
	$requiredRuntime = Join-Path $toolkitRootToUse 'script-style/tool-runtime.ps1'
	$requiredWindowsRoot = Join-Path $toolkitRootToUse 'windows'
	if (
		-not (Test-Path -LiteralPath $requiredRuntime -PathType Leaf) -or
		-not (Test-Path -LiteralPath $requiredWindowsRoot -PathType Container)
	) {
		throw 'SkipToolkitCopy requires a staged ToolkitRoot containing windows and script-style/tool-runtime.ps1.'
	}
}

Invoke-SpsSpinner -Message 'Registering PowerShell module' -Action {
	if (Test-Path -LiteralPath $targetModuleRoot) {
		Remove-Item -LiteralPath $targetModuleRoot -Recurse -Force
	}
	New-Item -ItemType Directory -Path $targetModuleRoot -Force | Out-Null
	Copy-SpsDirectoryContent -Source $sourceModuleRoot -Destination $targetModuleRoot

	$escapedToolkitRoot = $toolkitRootToUse.Replace("'", "''")
	$managedToolkit = (-not $SkipToolkitCopy).ToString().ToLowerInvariant()
	$configuration = @"
@{
    ToolkitRoot = '$escapedToolkitRoot'
    ManagedToolkit = `$$managedToolkit
    InstallScope = '$Scope'
}
"@
	Set-Content -LiteralPath (Join-Path $targetModuleRoot 'sps.config.psd1') -Value $configuration -Encoding utf8
} | Out-Null

Import-Module $targetManifest -Force
$installedCommand = Get-Command sps -ErrorAction Stop
Write-SpsStatus -Level Success -Message "Installed SPS $moduleVersion successfully."
Write-SpsStatus -Level Success -Message "Command ready: $($installedCommand.Name)"
Write-SpsStatus -Level Muted -Message "Run 'sps doctor' to verify the installation."
Write-SpsStatus -Level Muted -Message "Run 'sps uninstall' to remove it."
