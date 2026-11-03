<#
.SYNOPSIS
    Reusable console presentation utilities for Superpower Shell tools.
.DESCRIPTION
    Provides branded banners, readable status messages, section headings, and
    a lightweight animated loader without requiring third-party dependencies.
#>
Set-StrictMode -Version Latest

# Console Output Preferences
$script:SpsAnimationEnabled = $true
$script:SpsColorEnabled = $true
$script:SpsProgressId = 0

function Initialize-SpsConsolePreference {
	<#
	.SYNOPSIS
		Configures the console rendering preferences.
	.DESCRIPTION
		Enables or disables animated output and colorized text for subsequent console writes.
	.PARAMETER AnimationEnabled
		Sets whether spinner animation is allowed.
	.PARAMETER ColorEnabled
		Sets whether console text uses color output.
	#>
	[CmdletBinding()]
	param(
		[bool]$AnimationEnabled = $true,
		[bool]$ColorEnabled = $true
	)

	$script:SpsAnimationEnabled = $AnimationEnabled
	$script:SpsColorEnabled = $ColorEnabled
}

function Test-SpsInteractiveConsole {
	<#
	.SYNOPSIS
		Determines whether the current console can render interactive output.
	.DESCRIPTION
		Returns false when animations are disabled, when the session is running in CI, or when output is redirected.
	#>
	[CmdletBinding()]
	param()

	if (-not $script:SpsAnimationEnabled -or $env:CI) {
		return $false
	}

	try {
		return -not [Console]::IsOutputRedirected
	}
	catch {
		return $false
	}
}

function Write-SpsText {
	<#
	.SYNOPSIS
		Writes a line of text with optional color formatting.
	.DESCRIPTION
		Uses the configured color settings and respects the NO_COLOR environment variable.
	.PARAMETER Text
		The text to display.
	.PARAMETER Color
		The console color to apply.
	.PARAMETER NoNewline
		Suppresses the trailing newline when specified.
	#>
	[CmdletBinding()]
	param(
		[AllowEmptyString()][Parameter(Mandatory)][string]$Text,
		[ConsoleColor]$Color = [ConsoleColor]::Gray,
		[switch]$NoNewline
	)

	if ($script:SpsColorEnabled -and -not $env:NO_COLOR) {
		Write-Host $Text -ForegroundColor $Color -NoNewline:$NoNewline
		return
	}

	Write-Host $Text -NoNewline:$NoNewline
}

function Write-SpsBanner {
	<#
	.SYNOPSIS
		Writes the branded Superpower Shell banner.
	.DESCRIPTION
		Outputs the canonical branding from the environment override, installed
		toolkit configuration, or source checkout in a compact or expanded layout.
	.PARAMETER Compact
		Uses the core branding lines without the extra descriptive text.
	#>
	[CmdletBinding()]
	param([switch]$Compact)

	# Installed modules live outside the payload. Follow the same root precedence
	# as command discovery while retaining direct console-module use in a checkout.
	$roots = [Collections.Generic.List[string]]::new()
	if ($env:SPS_TOOLKIT_ROOT) {
		$roots.Add($env:SPS_TOOLKIT_ROOT)
	}
	$configPath = Join-Path $PSScriptRoot 'sps.config.psd1'
	if (Test-Path -LiteralPath $configPath -PathType Leaf) {
		$configuration = Import-PowerShellDataFile -LiteralPath $configPath
		if ($configuration.ToolkitRoot) {
			$roots.Add([string]$configuration.ToolkitRoot)
		}
	}
	$roots.Add([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..')))
	$brandingPath = $null
	foreach ($root in $roots) {
		$candidate = Join-Path ([IO.Path]::GetFullPath($root)) 'script-style/branding.ps1'
		if (Test-Path -LiteralPath $candidate -PathType Leaf) {
			$brandingPath = $candidate
			break
		}
	}
	if (-not $brandingPath) {
		throw 'Shared terminal branding is missing. Reinstall SPS or set SPS_TOOLKIT_ROOT to a complete toolkit payload.'
	}
	. $brandingPath
	$brandingLines = Get-SpsBannerLines -Aligned

	foreach ($line in $brandingLines) {
		if ([string]::IsNullOrWhiteSpace($line)) {
			Write-Host ''
			continue
		}

		$color = if ($line -match 'S U P E R P O W E R') { [ConsoleColor]::Cyan } else { [ConsoleColor]::Gray }
		Write-SpsText -Text $line -Color $color
	}

	if (-not $Compact) {
		Write-SpsText -Text '  Windows automation, diagnostics, and security operations' -Color DarkGray
	}
}

function Write-SpsSection {
	<#
	.SYNOPSIS
		Writes a titled section header.
	.DESCRIPTION
		Displays the supplied title in uppercase with a divider line beneath it.
	.PARAMETER Title
		The section title to render.
	#>
	[CmdletBinding()]
	param([Parameter(Mandatory)][string]$Title)

	Write-Host ''
	Write-SpsText -Text $Title.ToUpperInvariant() -Color Blue
	Write-SpsText -Text ('-' * [Math]::Min(48, [Math]::Max(8, $Title.Length))) -Color DarkGray
}

# Status And Progress Helpers
function Write-SpsStatus {
	<#
	.SYNOPSIS
		Writes a styled status line.
	.DESCRIPTION
		Formats a message with a level-specific symbol and color.
	.PARAMETER Message
		The status message to display.
	.PARAMETER Level
		The severity level that controls the icon and color.
	#>
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)][string]$Message,
		[ValidateSet('Info', 'Success', 'Warning', 'Error', 'Muted')]
		[string]$Level = 'Info'
	)

	$style = switch ($Level) {
		'Success' { @{ Symbol = '[OK]'; Color = [ConsoleColor]::Green } }
		'Warning' { @{ Symbol = '[!]'; Color = [ConsoleColor]::Yellow } }
		'Error' { @{ Symbol = '[X]'; Color = [ConsoleColor]::Red } }
		'Muted' { @{ Symbol = '[-]'; Color = [ConsoleColor]::DarkGray } }
		default { @{ Symbol = '[i]'; Color = [ConsoleColor]::Blue } }
	}

	Write-SpsText -Text ('{0} ' -f $style.Symbol) -Color $style.Color -NoNewline
	Write-SpsText -Text $Message -Color Gray
}

function Start-SpsProgress {
	<#
	.SYNOPSIS
		Starts a task-backed PowerShell progress record.
	.DESCRIPTION
		Creates mutable progress state and renders it through PowerShell's standard progress stream.
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Starts an in-memory console progress record only.')]
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)][string]$Activity,
		[string]$Status = 'Starting',
		[ValidateRange(0, [double]::MaxValue)][double]$TotalProgress = 100,
		[int]$Id = -1,
		[int]$ParentId = -1
	)

	if ($Id -lt 0) {
		$script:SpsProgressId++
		$Id = $script:SpsProgressId
	}

	$progress = [pscustomobject]@{
		PSTypeName      = 'Sps.ProgressTask'
		Id              = $Id
		ParentId        = $ParentId
		Activity        = $Activity
		Status          = $Status
		CurrentProgress = 0.0
		TotalProgress   = $TotalProgress
		PercentComplete = $(if ($TotalProgress -gt 0) { 0 } else { -1 })
		State           = 'Running'
		StartedAt       = [DateTimeOffset]::Now
		CompletedAt     = $null
		Interactive     = [bool](Test-SpsInteractiveConsole)
	}

	if ($progress.Interactive) {
		$params = @{
			Id              = $progress.Id
			Activity        = $progress.Activity
			Status          = $progress.Status
			PercentComplete = $progress.PercentComplete
		}
		if ($progress.ParentId -ge 0) { $params.ParentId = $progress.ParentId }
		Write-Progress @params
	}

	return $progress
}

function Update-SpsProgress {
	<#
	.SYNOPSIS
		Reports task progress and refreshes its CLI progress record.
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates an in-memory console progress record only.')]
	[CmdletBinding()]
	param(
		[Parameter(Mandatory, ValueFromPipeline)][object]$Progress,
		[Parameter(Mandatory)][ValidateRange(0, [double]::MaxValue)][double]$CurrentProgress,
		[string]$Status,
		[ValidateRange(0, [double]::MaxValue)][double]$TotalProgress
	)

	process {
		if ($Progress.PSObject.TypeNames -notcontains 'Sps.ProgressTask') {
			throw 'Progress must be a task returned by Start-SpsProgress.'
		}
		if ($Progress.State -ne 'Running') {
			throw "Progress task '$($Progress.Activity)' is already $($Progress.State.ToLowerInvariant())."
		}

		if ($PSBoundParameters.ContainsKey('TotalProgress')) { $Progress.TotalProgress = $TotalProgress }
		if ($PSBoundParameters.ContainsKey('Status')) { $Progress.Status = $Status }

		$Progress.CurrentProgress = if ($Progress.TotalProgress -gt 0) {
			[Math]::Min($CurrentProgress, $Progress.TotalProgress)
		}
		else { $CurrentProgress }
		$Progress.PercentComplete = if ($Progress.TotalProgress -gt 0) {
			[int][Math]::Round(($Progress.CurrentProgress / $Progress.TotalProgress) * 100)
		}
		else { -1 }

		if ($Progress.Interactive) {
			$params = @{
				Id               = $Progress.Id
				Activity         = $Progress.Activity
				Status           = $Progress.Status
				PercentComplete  = $Progress.PercentComplete
				CurrentOperation = $(if ($Progress.TotalProgress -gt 0) {
						'{0:g} of {1:g}' -f $Progress.CurrentProgress, $Progress.TotalProgress
					}
					else { $Progress.Status })
			}
			if ($Progress.ParentId -ge 0) { $params.ParentId = $Progress.ParentId }
			Write-Progress @params
		}
	}
}

function Complete-SpsProgress {
	<#
	.SYNOPSIS
		Completes or fails a task-backed progress record.
	#>
	[CmdletBinding()]
	param(
		[Parameter(Mandatory, ValueFromPipeline)][object]$Progress,
		[switch]$Failed,
		[string]$ErrorMessage
	)

	process {
		if ($Progress.PSObject.TypeNames -notcontains 'Sps.ProgressTask') {
			throw 'Progress must be a task returned by Start-SpsProgress.'
		}
		if ($Progress.State -ne 'Running') { return }

		if (-not $Failed -and $Progress.TotalProgress -gt 0) {
			$Progress.CurrentProgress = $Progress.TotalProgress
			$Progress.PercentComplete = 100
		}
		$Progress.State = if ($Failed) { 'Failed' } else { 'Completed' }
		$Progress.CompletedAt = [DateTimeOffset]::Now

		if ($Progress.Interactive) {
			$params = @{ Id = $Progress.Id; Activity = $Progress.Activity; Completed = $true }
			if ($Progress.ParentId -ge 0) { $params.ParentId = $Progress.ParentId }
			Write-Progress @params
		}

		if ($Failed) {
			$message = if ($ErrorMessage) { "$($Progress.Activity): $ErrorMessage" } else { $Progress.Activity }
			Write-SpsStatus -Level Error -Message $message
		}
		else {
			Write-SpsStatus -Level Success -Message $Progress.Activity
		}
	}
}

function Invoke-SpsProgressBar {
	<#
	.SYNOPSIS
		Runs an action with task-owned progress reporting.
	.DESCRIPTION
		Starts a standard PowerShell progress record and passes its state object as
		the first argument to Action. The action calls Update-SpsProgress as work
		completes. It runs in the current session state, retaining access to module
		functions, variables, and normal PowerShell output.
	.EXAMPLE
		Invoke-SpsProgressBar -Message 'Processing files' -TotalProgress $files.Count -Action {
			param($progress)
			for ($index = 0; $index -lt $files.Count; $index++) {
				Update-SpsProgress -Progress $progress -CurrentProgress ($index + 1) -Status $files[$index].Name
			}
		}
	#>
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)][string]$Message,
		[Parameter(Mandatory)][scriptblock]$Action,
		[int]$MinimumDurationMilliseconds = 0,
		[double]$CurrentProgress = 0,
		[ValidateRange(0, [double]::MaxValue)][double]$TotalProgress = 100,
		[scriptblock]$ProgressValueScript
	)

	# Compatibility parameters from the former timer-driven helper remain accepted.
	# The progress lifetime now matches the task instead of being delayed artificially.
	[void]$MinimumDurationMilliseconds

	$progress = Start-SpsProgress -Activity $Message -TotalProgress $TotalProgress
	if ($CurrentProgress -gt 0) {
		Update-SpsProgress -Progress $progress -CurrentProgress $CurrentProgress -Status 'Running'
	}
	if ($null -ne $ProgressValueScript) {
		Update-SpsProgress -Progress $progress -CurrentProgress ([double](& $ProgressValueScript)) -Status 'Running'
	}

	try {
		$actionOutput = @(& $Action $progress)
		if ($null -ne $ProgressValueScript) {
			Update-SpsProgress -Progress $progress -CurrentProgress ([double](& $ProgressValueScript)) -Status 'Finalizing'
		}
		Complete-SpsProgress -Progress $progress

		if ($actionOutput.Count -eq 1) { return $actionOutput[0] }
		if ($actionOutput.Count -gt 1) { return $actionOutput }
	}
	catch {
		Complete-SpsProgress -Progress $progress -Failed -ErrorMessage $_.Exception.Message
		throw
	}
}

function Invoke-SpsSpinner {
	<#
	.SYNOPSIS
		Runs an action with an indeterminate standard PowerShell progress record.
	#>
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)][string]$Message,
		[Parameter(Mandatory)][scriptblock]$Action,
		[int]$MinimumDurationMilliseconds = 0
	)

	Invoke-SpsProgressBar -Message $Message -Action $Action -TotalProgress 0 -MinimumDurationMilliseconds $MinimumDurationMilliseconds
}

# Exported functions for module consumers
Export-ModuleMember -Function @(
	'Complete-SpsProgress',
	'Initialize-SpsConsolePreference',
	'Invoke-SpsProgressBar',
	'Invoke-SpsSpinner',
	'Start-SpsProgress',
	'Test-SpsInteractiveConsole',
	'Update-SpsProgress',
	'Write-SpsBanner',
	'Write-SpsSection',
	'Write-SpsStatus',
	'Write-SpsText'
)
