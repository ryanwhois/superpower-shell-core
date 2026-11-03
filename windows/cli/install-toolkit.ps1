<#
.SYNOPSIS
    Cross-platform installer with interactive menu, logging, and packaging hooks.
.DESCRIPTION
    Provides a CLI-first installer that can stage Windows and Linux toolset payloads,
    show a menu (up/down, space to toggle, enter to accept), enforce a disclaimer,
    and emit an install log. When run on Windows it can also prepare a payload for
    the focused SPS installer and optionally stage Linux content for WSL.

    Run interactively for the menu, or provide -Features/-NonInteractive for
    automation. The installer keeps work inside the specified InstallRoot so it
    can be packaged safely by the Windows ZIP or the Linux package builder.
.PARAMETER Platform
    Selects which feature slice to target. Allowed values: Auto, Windows, Linux.
    Auto picks Windows when running on Windows, otherwise Linux.
.PARAMETER InstallRoot
    Root directory where the toolkit is staged. Defaults to C:\Superpower Shell\Admin Toolkit
    on Windows and ~/.local/share/superpower-shell/admin-toolkit on Linux. The path is created
    when needed.
.PARAMETER LogPath
    Path to the install log file. Defaults to output/install-toolkit/install-<timestamp>.log.
.PARAMETER Features
    One or more feature identifiers to install non-interactively. When omitted the
    interactive menu is shown (unless -NonInteractive is also set).
.PARAMETER NonInteractive
    Skips the interactive menu and uses provided -Features or defaults for the
    detected platform.
.PARAMETER AcceptDisclaimer
    Confirms the responsible use disclaimer without prompting. Required when
    -NonInteractive is used.
.PARAMETER PlanOnly
    Performs a dry run without copying files; writes the planned actions to the log.
.PARAMETER WslInstallRoot
    Optional path where Linux payloads should be duplicated for a WSL distribution
    when running on Windows.
.PARAMETER Force
    Allows overwriting existing install roots and alias files.
.EXAMPLE
    # Interactive Menu on Windows
    pwsh ./windows/cli/install-toolkit.ps1
.EXAMPLE
    # Non-interactive Linux Install with Logging
    pwsh ./windows/cli/install-toolkit.ps1 -Platform Linux -Features linux-toolkit,linux-aliases `
        -InstallRoot /opt/superpower-shell/admin-toolkit -LogPath ./output/install-toolkit/linux-install.log -AcceptDisclaimer -NonInteractive
#>
[CmdletBinding()]
param(
	[ValidateSet('Auto', 'Windows', 'Linux')]
	[string]$Platform = 'Auto',
	[string]$InstallRoot,
	[string]$LogPath,
	[string[]]$Features,
	[switch]$NonInteractive,
	[switch]$AcceptDisclaimer,
	[switch]$PlanOnly,
	[string]$WslInstallRoot,
	[switch]$Force
)

$toolRuntimePath = ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1')))
. $toolRuntimePath
Initialize-SpsTool -ScriptPath $PSCommandPath



Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
$script:ToolkitDisplayName = 'Superpower Shell'
$script:WindowsDefaultInstallRoot = 'C:\Superpower Shell\Admin Toolkit'
$script:LinuxDefaultInstallRoot = Join-Path $HOME '.local/share/superpower-shell/admin-toolkit'

# Creates the log destination before any install work starts so every prompt,
# selection, and copy step leaves an auditable trace.
function Initialize-InstallLog {
	param([string]$RequestedLogPath)

	$logDirectory = if ($RequestedLogPath) {
		Split-Path -Parent $RequestedLogPath
	}
	else {
		Join-Path $SpsOutputRoot 'install-toolkit'
	}

	if (-not (Test-Path -LiteralPath $logDirectory)) {
		New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null
	}

	$resolvedLogPath = if ($RequestedLogPath) {
		$RequestedLogPath
	}
	else {
		$timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
		Join-Path $logDirectory "install-$timestamp.log"
	}

	if (-not (Test-Path -LiteralPath $resolvedLogPath)) {
		New-Item -ItemType File -Path $resolvedLogPath -Force | Out-Null
	}

	return (Resolve-Path -LiteralPath $resolvedLogPath).Path
}

# Writes a timestamped line to both the console and the install log. Console
# color is optional so the same function works in CI and terminals
# action hosts that may not expose a rich console.
function Write-InstallLog {
	param(
		[string]$Message,
		[ValidateSet('INFO', 'WARN', 'ERROR')]
		[string]$Level = 'INFO',
		[ConsoleColor]$Color = [ConsoleColor]::Gray
	)

	$timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
	$line = '[{0}] [{1}] {2}' -f $timestamp, $Level, $Message

	if ($script:LogPath) {
		Add-Content -Path $script:LogPath -Value $line
	}

	$hostSupportsColor = $Host.UI.RawUI -and $Host.UI.RawUI.ForegroundColor
	if ($hostSupportsColor) {
		$original = $Host.UI.RawUI.ForegroundColor
		$Host.UI.RawUI.ForegroundColor = $Color
		Write-Host $line
		$Host.UI.RawUI.ForegroundColor = $original
	}
	else {
		Write-Host $line
	}
}

# Mirrors the console progress bar to the log-friendly status stream. This gives
# the standalone CLI installer
# comparable visual feedback during feature installation.
function Write-InstallProgress {
	param(
		[string]$Activity,
		[string]$Status,
		[int]$Current,
		[int]$Total
	)

	$percentComplete = if ($Total -gt 0) {
		[math]::Min(100, [math]::Max(0, [int](($Current / $Total) * 100)))
	}
	else {
		0
	}

	Write-Progress -Activity $Activity -Status $Status -PercentComplete $percentComplete
}

# Centralizes default install roots so the CLI installer and docs
# can consistently refer to Superpower Shell\Admin Toolkit.
function Get-DefaultInstallRoot {
	param([string]$TargetPlatform)

	if ($TargetPlatform -eq 'Windows') {
		return $script:WindowsDefaultInstallRoot
	}

	return $script:LinuxDefaultInstallRoot
}

# Describes installable feature slices. Each item carries the source path,
# target subdirectory, default selection behavior, and implementation action
# consumed by Invoke-FeatureInstall.
function Get-FeatureCatalog {
	param([string]$TargetPlatform)

	$catalog = @(
		[pscustomobject]@{
			Id           = 'windows-toolkit'
			Name         = 'Windows security toolkit'
			Platform     = 'Windows'
			Description  = 'Core Windows scripts including security suite, sysclean, firewall, and tasks.'
			Action       = 'CopyDirectory'
			Source       = Join-Path $repoRoot 'windows'
			TargetSubdir = 'windows'
			Default      = $TargetPlatform -eq 'Windows'
		}
		[pscustomobject]@{
			Id           = 'windows-cli'
			Name         = 'Superpower Shell CLI'
			Platform     = 'Windows'
			Description  = 'Installs the branded sps command and makes every Windows script discoverable from PowerShell.'
			Action       = 'InstallWindowsCli'
			Source       = Join-Path $repoRoot 'windows\cli\install-sps.ps1'
			TargetSubdir = 'windows\cli'
			Default      = $TargetPlatform -eq 'Windows'
		}
		[pscustomobject]@{
			Id           = 'windows-aliases'
			Name         = 'Windows aliases and wrappers'
			Platform     = 'Windows'
			Description  = 'Registers Windows command aliases and stages the alias helper.'
			Action       = 'RegisterWindowsAliases'
			Source       = Join-Path $repoRoot 'windows\utils\register-windows-command-aliases.ps1'
			TargetSubdir = 'windows\utils'
			Default      = $TargetPlatform -eq 'Windows'
		}
		[pscustomobject]@{
			Id           = 'linux-toolkit'
			Name         = 'Linux security toolkit'
			Platform     = 'Linux'
			Description  = 'Linux scripts and security suite assets; can be staged for WSL when running on Windows.'
			Action       = 'CopyDirectory'
			Source       = Join-Path $repoRoot 'linux'
			TargetSubdir = 'linux'
			Default      = $TargetPlatform -eq 'Linux'
		}
		[pscustomobject]@{
			Id           = 'linux-aliases'
			Name         = 'Linux launcher aliases'
			Platform     = 'Linux'
			Description  = 'Creates a shell alias file pointing at the installed Linux toolkit.'
			Action       = 'CreateLinuxAliasFile'
			Source       = Join-Path $repoRoot 'linux'
			TargetSubdir = 'linux'
			Default      = $TargetPlatform -eq 'Linux'
		}
		[pscustomobject]@{
			Id           = 'docs-bundle'
			Name         = 'Offline docs bundle'
			Platform     = 'Any'
			Description  = 'Copies repository docs for offline reference.'
			Action       = 'CopyDirectory'
			Source       = Join-Path $repoRoot 'docs'
			TargetSubdir = 'docs'
			Default      = $false
		}
		[pscustomobject]@{
			Id           = 'wsl-payload'
			Name         = 'WSL payload drop'
			Platform     = 'Windows'
			Description  = 'Duplicates the Linux toolkit into a WSL or alternate path.'
			Action       = 'CopyToWsl'
			Source       = Join-Path $repoRoot 'linux'
			TargetSubdir = 'linux'
			Default      = $false
		}
	)

	if ($TargetPlatform -eq 'Windows') {
		return $catalog
	}

	return $catalog | Where-Object { $_.Platform -in @('Any', 'Linux') }
}

# Resolves the single canonical disclaimer from either a repository checkout or
# the root of a packaged distribution.
function Get-CanonicalDisclaimerPath {
	$candidates = @(
		(Join-Path $PSScriptRoot '../../docs/disclaimer.md'),
		(Join-Path $PSScriptRoot 'docs/disclaimer.md')
	)

	foreach ($candidate in $candidates) {
		$fullPath = [IO.Path]::GetFullPath($candidate)
		if (Test-Path -LiteralPath $fullPath -PathType Leaf) {
			return $fullPath
		}
	}

	throw 'The canonical disclaimer was not found at docs/disclaimer.md. Use a complete repository checkout or packaged distribution.'
}

function ConvertFrom-DisclaimerMarkdownLine {
	param([Parameter(Mandatory)][string]$Line)

	$displayLine = [regex]::Replace($Line, '^#{1,6}\s+', '')
	$displayLine = [regex]::Replace($displayLine, '\[([^\]]+)\]\(([^)]+)\)', '$1 ($2)')
	return $displayLine.Replace('**', '').Replace('`', '')
}

# Presents the canonical responsible-use disclaimer. Non-interactive callers
# must pass -AcceptDisclaimer explicitly; interactive users must type ACCEPT
# after reading the complete notice.
function Show-Disclaimer {
	param([switch]$AutoAccept)

	$disclaimerPath = Get-CanonicalDisclaimerPath
	$disclaimer = Get-Content -LiteralPath $disclaimerPath

	foreach ($line in $disclaimer | Where-Object { $_.Trim() }) {
		$displayLine = ConvertFrom-DisclaimerMarkdownLine -Line $line
		Write-InstallLog -Message $displayLine -Level 'INFO' -Color ([ConsoleColor]::Cyan)
	}

	if ($AutoAccept) {
		return
	}

	$response = Read-Host 'Type ACCEPT to confirm authorized and responsible use'
	if ($response -notin @('ACCEPT', 'accept')) {
		throw 'Installer aborted because the disclaimer was not accepted.'
	}
}

# Lightweight keyboard feature selector for interactive CLI installs. It is
# intentionally separate from the release-package staging layout.
function Invoke-FeatureMenu {
	param([object[]]$AvailableFeatures)

	$index = 0
	$selected = @{}

	:featureMenu while ($true) {
		Clear-Host
		Write-Host 'Toolkit Installer Menu' -ForegroundColor Cyan
		Write-Host 'Use Up/Down to navigate, Space to toggle, Enter to continue.' -ForegroundColor Gray
		Write-Host ''

		for ($i = 0; $i -lt $AvailableFeatures.Count; $i++) {
			$feature = $AvailableFeatures[$i]
			$isSelected = $selected.ContainsKey($feature.Id) -and $selected[$feature.Id]
			$cursor = if ($i -eq $index) { '>' } else { ' ' }
			$checkbox = if ($isSelected) { '[x]' } else { '[ ]' }
			Write-Host (' {0} {1} {2} - {3}' -f $cursor, $checkbox, $feature.Name, $feature.Description)
		}

		$key = [System.Console]::ReadKey($true)
		switch ($key.Key) {
			'UpArrow' { if ($index -gt 0) { $index-- } else { $index = $AvailableFeatures.Count - 1 } }
			'DownArrow' { if ($index -lt ($AvailableFeatures.Count - 1)) { $index++ } else { $index = 0 } }
			'Spacebar' {
				$current = $AvailableFeatures[$index]
				$selected[$current.Id] = -not ($selected[$current.Id])
			}
			'Enter' { break featureMenu }
		}
	}

	$chosen = $AvailableFeatures | Where-Object { $selected.ContainsKey($_.Id) -and $selected[$_.Id] }
	if (-not $chosen) {
		$chosen = $AvailableFeatures | Where-Object { $_.Default }
		Write-InstallLog -Message 'No features selected. Using defaults for this platform.' -Level 'WARN' -Color ([ConsoleColor]::Yellow)
	}

	return $chosen
}

# Creates or reuses the target root. Reuse requires -Force during real installs
# so accidental writes into an existing toolkit tree are deliberate; dry runs
# only validate and report the planned path.
function Initialize-InstallRoot {
	param(
		[string]$PathToUse,
		[switch]$AllowOverwrite,
		[switch]$DryRun
	)

	if (Test-Path -LiteralPath $PathToUse) {
		if (-not $AllowOverwrite -and -not $DryRun) {
			throw "Install root $PathToUse already exists. Use -Force to reuse."
		}
	}
	elseif (-not $DryRun) {
		New-Item -ItemType Directory -Path $PathToUse -Force | Out-Null
	}
}

# Copies a directory-backed feature into the selected install root.
function Copy-FeaturePayload {
	param(
		[pscustomobject]$Feature,
		[string]$DestinationRoot,
		[switch]$DryRun
	)

	$targetPath = Join-Path $DestinationRoot $Feature.TargetSubdir
	Write-InstallLog -Message "Preparing $($Feature.Name) -> $targetPath" -Level 'INFO' -Color ([ConsoleColor]::DarkCyan)

	if ($DryRun) {
		return
	}

	if (-not (Test-Path -LiteralPath $Feature.Source)) {
		throw "Source path for $($Feature.Id) was not found: $($Feature.Source)"
	}

	if (-not (Test-Path -LiteralPath $targetPath)) {
		New-Item -ItemType Directory -Path $targetPath -Force | Out-Null
	}

	# Reject stale private payloads rather than silently merging into them.
	if ($Feature.Id -in @('windows-toolkit', 'linux-toolkit')) {
		foreach ($excluded in @('purple', '_restricted_red')) {
			if (Test-Path -LiteralPath (Join-Path $targetPath $excluded)) { throw "Use a fresh core installation root; excluded category already exists: $excluded" }
		}
	}
	Get-ChildItem -LiteralPath $Feature.Source -Force | Where-Object {
		$Feature.Id -notin @('windows-toolkit', 'linux-toolkit') -or $_.Name -notin @('purple', '_restricted_red', 'ui')
	} | ForEach-Object {
		Copy-Item -LiteralPath $_.FullName -Destination $targetPath -Recurse -Force
	}
	if ($Feature.Id -eq 'windows-toolkit') {
		$runtimeSource = Join-Path (Split-Path -Parent $Feature.Source) 'script-style'
		Copy-Item -LiteralPath $runtimeSource -Destination $DestinationRoot -Recurse -Force
	}
	if ($Feature.Id -in @('windows-toolkit', 'linux-toolkit')) {
		Set-Content -LiteralPath (Join-Path $DestinationRoot '.sps-core-distribution') -Value 'Core-only distribution; source extensions are disabled.' -Encoding utf8
	}
}

# Installs the SPS module against the staged toolkit root. The dedicated CLI
# installer also handles standalone source installs and portable module roots.
function Install-WindowsCli {
	param(
		[pscustomobject]$Feature,
		[string]$DestinationRoot,
		[switch]$DryRun
	)

	Write-InstallLog -Message "Installing the sps PowerShell command for toolkit root $DestinationRoot" -Level 'INFO' -Color ([ConsoleColor]::DarkCyan)
	if ($DryRun) {
		return
	}

	if (-not (Test-Path -LiteralPath $Feature.Source -PathType Leaf)) {
		throw "SPS installer was not found: $($Feature.Source)"
	}

	$alreadyStaged =
	(Test-Path -LiteralPath (Join-Path $DestinationRoot 'windows') -PathType Container) -and
	(Test-Path -LiteralPath (Join-Path $DestinationRoot 'script-style/tool-runtime.ps1') -PathType Leaf)

	$installArguments = @{
		SourceRoot  = $repoRoot
		ToolkitRoot = $DestinationRoot
		Scope       = 'CurrentUser'
	}
	if ($alreadyStaged) {
		$installArguments.SkipToolkitCopy = $true
	}
	if ($Force) {
		$installArguments.Force = $true
	}

	& $Feature.Source @installArguments
}

# Stages the PowerShell alias helper and invokes it so common Windows commands
# are available after install.
function Install-WindowsAliases {
	param(
		[pscustomobject]$Feature,
		[string]$DestinationRoot,
		[switch]$DryRun
	)

	$aliasScript = Join-Path $repoRoot 'windows\utils\register-windows-command-aliases.ps1'
	$targetDir = Join-Path $DestinationRoot 'windows\utils'
	Write-InstallLog -Message "Registering Windows command aliases and staging helper in $targetDir" -Level 'INFO' -Color ([ConsoleColor]::DarkCyan)

	if ($DryRun) {
		return
	}

	if (-not (Test-Path -LiteralPath $aliasScript)) {
		throw 'Alias registration script was not found.'
	}

	if (-not (Test-Path -LiteralPath $targetDir)) {
		New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
	}

	Copy-Item -LiteralPath $aliasScript -Destination $targetDir -Force

	$targetRuntime = Join-Path $DestinationRoot 'script-style'
	if (-not (Test-Path -LiteralPath $targetRuntime -PathType Container)) {
		New-Item -ItemType Directory -Path $targetRuntime -Force | Out-Null
	}
	Get-ChildItem -LiteralPath (Join-Path $repoRoot 'script-style') -Force | ForEach-Object {
		Copy-Item -LiteralPath $_.FullName -Destination $targetRuntime -Recurse -Force
	}

	$installedAliasScript = Join-Path $targetDir 'register-windows-command-aliases.ps1'
	& $installedAliasScript -PersistProfile -Force | Out-Null
}

# Generates a sourceable Bash alias helper inside the Linux payload.
function Write-LinuxAliasFile {
	param(
		[pscustomobject]$Feature,
		[string]$DestinationRoot,
		[switch]$DryRun
	)

	$aliasDir = Join-Path $DestinationRoot 'linux'
	$aliasFile = Join-Path $aliasDir 'register-linux-command-aliases.sh'
	Write-InstallLog -Message "Creating Linux alias helper $aliasFile" -Level 'INFO' -Color ([ConsoleColor]::DarkCyan)

	if ($DryRun) {
		return
	}

	if (-not (Test-Path -LiteralPath $aliasDir)) {
		New-Item -ItemType Directory -Path $aliasDir -Force | Out-Null
	}

	$aliasContent = @(
		'#!/usr/bin/env bash',
		'# Generated by install-toolkit.ps1',
		'TOOLKIT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"',
		'alias lstk="$TOOLKIT_ROOT/tasks/run-linux-security-suite.sh --output-dir ${TOOLKIT_ROOT}/output/run-linux-security-suite"',
		'alias ltriage="$TOOLKIT_ROOT/tasks/run-linux-quick-triage.sh --output-dir ${TOOLKIT_ROOT}/output/run-linux-quick-triage"',
		'alias lreport="$TOOLKIT_ROOT/tasks/generate-linux-security-report.sh --input-dir ${TOOLKIT_ROOT}/output/run-linux-security-suite"'
	)

	Set-Content -Path $aliasFile -Value $aliasContent -Force
	try {
		& chmod +x $aliasFile 2>$null
	}
	catch {
		Write-InstallLog -Message 'Alias helper was created but chmod failed (non-blocking).' -Level 'WARN' -Color ([ConsoleColor]::Yellow)
	}
}

# Copies the Linux payload into an explicitly supplied WSL or alternate Linux
# filesystem path. The destination is opt-in because WSL layouts vary.
function Copy-ToWsl {
	param(
		[pscustomobject]$Feature,
		[string]$DestinationRoot,
		[string]$WslPath,
		[switch]$DryRun
	)

	if (-not $WslPath) {
		Write-InstallLog -Message 'WSL destination was not provided. Skipping wsl-payload feature.' -Level 'WARN' -Color ([ConsoleColor]::Yellow)
		return
	}

	Write-InstallLog -Message "Copying Linux payload to WSL path $WslPath" -Level 'INFO' -Color ([ConsoleColor]::DarkCyan)

	if ($DryRun) {
		return
	}

	if (-not (Test-Path -LiteralPath $Feature.Source)) {
		throw "Linux payload path not found: $($Feature.Source)"
	}

	if (-not (Test-Path -LiteralPath $WslPath)) {
		New-Item -ItemType Directory -Path $WslPath -Force | Out-Null
	}

	Copy-Item -LiteralPath $Feature.Source -Destination $WslPath -Recurse -Force
}

# Dispatches a catalog action to the concrete install implementation.
function Invoke-FeatureInstall {
	param(
		[pscustomobject]$Feature,
		[string]$DestinationRoot,
		[switch]$DryRun
	)

	switch ($Feature.Action) {
		'CopyDirectory' { Copy-FeaturePayload -Feature $Feature -DestinationRoot $DestinationRoot -DryRun:$DryRun }
		'InstallWindowsCli' { Install-WindowsCli -Feature $Feature -DestinationRoot $DestinationRoot -DryRun:$DryRun }
		'RegisterWindowsAliases' { Install-WindowsAliases -Feature $Feature -DestinationRoot $DestinationRoot -DryRun:$DryRun }
		'CreateLinuxAliasFile' { Write-LinuxAliasFile -Feature $Feature -DestinationRoot $DestinationRoot -DryRun:$DryRun }
		'CopyToWsl' { Copy-ToWsl -Feature $Feature -DestinationRoot $DestinationRoot -WslPath $WslInstallRoot -DryRun:$DryRun }
		default { throw "Unknown action for feature $($Feature.Id): $($Feature.Action)" }
	}
}

# Resolves Auto mode late so tests and package builders can override Platform
# without depending on the current host OS.
function Resolve-Platform {
	param([string]$RequestedPlatform)

	if ($RequestedPlatform -eq 'Auto') {
		if ($IsWindows) { return 'Windows' }
		return 'Linux'
	}

	return $RequestedPlatform
}

$effectivePlatform = Resolve-Platform -RequestedPlatform $Platform
$script:LogPath = Initialize-InstallLog -RequestedLogPath $LogPath

Write-InstallLog -Message "Starting $script:ToolkitDisplayName installer for platform: $effectivePlatform" -Level 'INFO' -Color ([ConsoleColor]::Green)

if ($NonInteractive -and -not $AcceptDisclaimer) {
	throw 'Use -AcceptDisclaimer when running non-interactively.'
}

Show-Disclaimer -AutoAccept:$AcceptDisclaimer

$availableFeatures = Get-FeatureCatalog -TargetPlatform $effectivePlatform

$normalizedFeatureIds = @()
if ($Features -and $Features.Count -gt 0) {
	foreach ($featureId in $Features) {
		$normalizedFeatureIds += ($featureId -split ',') | ForEach-Object { $_.Trim() } | Where-Object { $_ }
	}
}

$selectedFeatures = if ($normalizedFeatureIds.Count -gt 0) {
	$lookups = @{}
	foreach ($item in $availableFeatures) { $lookups[$item.Id] = $item }

	$resolved = foreach ($featureId in $normalizedFeatureIds) {
		if (-not $lookups.ContainsKey($featureId)) {
			throw "Unknown feature id: $featureId. Available: $($availableFeatures.Id -join ', ')"
		}
		$lookups[$featureId]
	}

	$resolved
}
elseif ($NonInteractive) {
	$availableFeatures | Where-Object { $_.Default }
}
else {
	Invoke-FeatureMenu -AvailableFeatures $availableFeatures
}

$installRootToUse = if ($InstallRoot) { $InstallRoot } else { Get-DefaultInstallRoot -TargetPlatform $effectivePlatform }
Initialize-InstallRoot -PathToUse $installRootToUse -AllowOverwrite:$Force -DryRun:$PlanOnly
Write-InstallLog -Message "Install root: $installRootToUse" -Level 'INFO' -Color ([ConsoleColor]::Green)
Write-InstallLog -Message ('Selected features: {0}' -f (($selectedFeatures.Id -join ', '))) -Level 'INFO' -Color ([ConsoleColor]::Gray)

$installFailures = @()
$featureIndex = 0
$featureTotal = @($selectedFeatures).Count
foreach ($feature in $selectedFeatures) {
	$featureIndex++
	Write-InstallProgress -Activity "Installing $script:ToolkitDisplayName" -Status "Installing $($feature.Name)" -Current ($featureIndex - 1) -Total $featureTotal
	try {
		Invoke-FeatureInstall -Feature $feature -DestinationRoot $installRootToUse -DryRun:$PlanOnly
		Write-InstallLog -Message "Completed $($feature.Id)" -Level 'INFO' -Color ([ConsoleColor]::Green)
	}
	catch {
		$installFailures += $feature.Id
		Write-InstallLog -Message "Failed $($feature.Id): $($_.Exception.Message)" -Level 'ERROR' -Color ([ConsoleColor]::Red)
	}
}

Write-InstallProgress -Activity "Installing $script:ToolkitDisplayName" -Status 'Finalizing installation' -Current $featureTotal -Total $featureTotal
Write-Progress -Activity "Installing $script:ToolkitDisplayName" -Completed

if ($installFailures.Count -gt 0) {
	throw ('Installer finished with failures: {0}' -f ($installFailures -join ', '))
}

Write-InstallLog -Message 'Installer finished successfully.' -Level 'INFO' -Color ([ConsoleColor]::Green)
if ($PlanOnly) {
	Write-InstallLog -Message 'No changes were made because -PlanOnly was specified.' -Level 'WARN' -Color ([ConsoleColor]::Yellow)
}
