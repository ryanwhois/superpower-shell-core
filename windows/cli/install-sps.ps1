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
    Replaces unmodified files owned by an existing installation of this module version.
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
if (-not $ToolkitRoot) {
    $toolkitRootToUse = Join-Path $toolkitRootToUse $moduleVersion
}
$toolkitRootToUse = [IO.Path]::TrimEndingDirectorySeparator($toolkitRootToUse)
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

Import-Module (Join-Path $PSScriptRoot 'SuperpowerShell/InstallOwnership.psm1') -Scope Local -Force
Invoke-SpsInstallTransaction {
    param($transaction)

    if ((Test-Path -LiteralPath $targetModuleRoot) -and -not $Force) {
        throw "SPS $moduleVersion is already installed at $targetModuleRoot. Use -Force to replace it."
    }
    if ($SkipToolkitCopy) {
        if (-not (Test-Path -LiteralPath (Join-Path $toolkitRootToUse 'script-style/tool-runtime.ps1') -PathType Leaf) -or
            -not (Test-Path -LiteralPath (Join-Path $toolkitRootToUse 'windows') -PathType Container)) {
            throw 'SkipToolkitCopy requires a staged ToolkitRoot containing windows and script-style/tool-runtime.ps1.'
        }
    }
    foreach ($pair in @(
        @{ First = $sourceRootToUse; Second = $targetModuleRoot }
        @{ First = $targetModuleRoot; Second = $toolkitRootToUse }
    ) + $(if (-not $SkipToolkitCopy) { @{ First = $sourceRootToUse; Second = $toolkitRootToUse } })) {
        if (!$pair) { continue }
        $first = [IO.Path]::GetRelativePath($pair.First, $pair.Second)
        $second = [IO.Path]::GetRelativePath($pair.Second, $pair.First)
        foreach ($relative in @($first, $second)) {
            if (![IO.Path]::IsPathRooted($relative) -and $relative -ne '..' -and !$relative.StartsWith('..\')) {
                throw 'Source, deployed toolkit and versioned module destinations must be separate trees.'
            }
        }
    }
    $priorConfigPath = Join-Path $targetModuleRoot 'sps.config.psd1'
    if (Test-Path -LiteralPath $priorConfigPath) {
        if (!(Test-Path -LiteralPath (Join-Path $targetModuleRoot '.sps-install-receipt.json'))) {
            throw 'This legacy module has no ownership receipt. Preserve it and select a fresh ModuleRoot and ToolkitRoot.'
        }
        $priorConfig = Import-PowerShellDataFile -LiteralPath $priorConfigPath
        if ($priorConfig.ToolkitRoot -ne $toolkitRootToUse -or [bool]$priorConfig.ManagedToolkit -eq [bool]$SkipToolkitCopy) {
            throw 'Changing toolkit ownership or location requires a separate installation or an uninstall first.'
        }
    }

    $moduleStage = Join-Path $transaction.Scratch 'module'
    Copy-SpsDirectoryContent -Source $sourceModuleRoot -Destination $moduleStage
    $escapedToolkitRoot = $toolkitRootToUse.Replace("'", "''")
    $managedToolkit = (-not $SkipToolkitCopy).ToString().ToLowerInvariant()
    $configuration = "@{`n    ToolkitRoot = '$escapedToolkitRoot'`n    ManagedToolkit = `$$managedToolkit`n    InstallScope = '$Scope'`n}"
    Set-Content -LiteralPath (Join-Path $moduleStage 'sps.config.psd1') -Value $configuration -Encoding utf8

    if (-not $SkipToolkitCopy) {
        $toolkitStage = Join-Path $transaction.Scratch 'toolkit'
        Copy-SpsDirectoryContent -Source (Join-Path $sourceRootToUse 'windows') -Destination (Join-Path $toolkitStage 'windows') -ExcludeName @('ui', 'purple', '_restricted_red')
        Copy-SpsDirectoryContent -Source (Join-Path $sourceRootToUse 'script-style') -Destination (Join-Path $toolkitStage 'script-style')
        $marker = Join-Path $sourceRootToUse '.sps-core-distribution'
        if (Test-Path -LiteralPath $marker -PathType Leaf) { Copy-Item -LiteralPath $marker -Destination $toolkitStage }
        Install-SpsOwnedPayload $transaction $toolkitRootToUse $targetModuleRoot $toolkitStage
    }
    Install-SpsOwnedPayload $transaction $targetModuleRoot $targetModuleRoot $moduleStage
    $installed = Import-Module $targetManifest -Force -PassThru -Scope Local
    if (!$installed.ExportedCommands.ContainsKey('sps')) { throw 'Installed module did not export sps.' }
}

Import-Module $targetManifest -Force
Write-SpsStatus -Level Success -Message "Installed SPS $moduleVersion successfully."
Write-SpsStatus -Level Muted -Message "Run 'sps doctor' to verify the installation."
Write-SpsStatus -Level Muted -Message "Run 'sps uninstall' to remove it."
