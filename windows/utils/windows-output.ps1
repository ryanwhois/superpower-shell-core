<#
.SYNOPSIS
    Shared Windows console formatting and header-stamping helpers.
.DESCRIPTION
    Provides a consistent output surface for Windows scripts. The helper
    centralizes banners, section headers, key-value lines, progress updates,
    timestamped log entries, and repo header generation so scripts can present
    output in a uniform style and the codebase can be stamped with consistent
    build metadata.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
Initialize-SpsTool -ScriptPath $PSCommandPath

class WindowsConsoleFormatter {
	<#
    .SYNOPSIS
        Returns the current local timestamp in a standard format.
    .OUTPUTS
        [string] A formatted timestamp string 'yyyy-MM-dd HH:mm:ss'.
    #>
	static [string] GetTimestamp() {
		return [DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss')
	}

	<#
    .SYNOPSIS
        Writes a formatted banner with an accent color title and optional subtitle lines.
    .PARAMETER Title
        The main banner title text.
    .PARAMETER SubtitleLines
        Array of subtitle lines to display in dark gray below the title.
    .PARAMETER AccentColor
        The console color for the title. Defaults to Blue.
    #>
	static [void] WriteBanner(
		[string]$Title,
		[string[]]$SubtitleLines
	) {
		# PowerShell class methods do not apply default values when arguments
		# are omitted from static invocation, so keep a 2-argument overload.
		[WindowsConsoleFormatter]::WriteBanner($Title, $SubtitleLines, [System.ConsoleColor]::Blue)
	}

	<#
    .SYNOPSIS
        Writes a formatted banner with an accent color title and optional subtitle lines.
    .PARAMETER Title
        The main banner title text.
    .PARAMETER SubtitleLines
        Array of subtitle lines to display in dark gray below the title.
    .PARAMETER AccentColor
        The console color for the title. Defaults to Blue.
    #>
	static [void] WriteBanner(
		[string]$Title,
		[string[]]$SubtitleLines,
		[System.ConsoleColor]$AccentColor = [System.ConsoleColor]::Blue
	) {
		Write-Host ''
		Write-Host $Title -ForegroundColor $AccentColor

		foreach ($line in @($SubtitleLines)) {
			if (-not [string]::IsNullOrWhiteSpace($line)) {
				Write-Host $line -ForegroundColor Gray
			}
		}
	}

	<#
    .SYNOPSIS
        Writes a section header with a blank line before it.
    .PARAMETER Title
        The section header text.
    .PARAMETER Color
        The console color for the section header. Defaults to Blue.
    #>
	static [void] WriteSection(
		[string]$Title,
		[System.ConsoleColor]$Color = [System.ConsoleColor]::Blue
	) {
		Write-Host ''
		Write-Host $Title -ForegroundColor $Color
	}

	<#
    .SYNOPSIS
        Writes a line of text with optional formatting.
    .PARAMETER Message
        The text message to write.
    .PARAMETER Color
        The console color for the message. Defaults to Gray.
    .PARAMETER NoNewline
        If specified, does not append a newline after the message.
    #>
	static [void] WriteLine(
		[string]$Message,
		[System.ConsoleColor]$Color = [System.ConsoleColor]::White,
		[switch]$NoNewline
	) {
		if ($NoNewline) {
			Write-Host $Message -ForegroundColor $Color -NoNewline
			return
		}

		Write-Host $Message -ForegroundColor $Color
	}

	<#
    .SYNOPSIS
        Writes a key-value pair with separate colors for label and value.
    .PARAMETER Label
        The key label text.
    .PARAMETER Value
        The value to display. Displays '<null>' if null.
    .PARAMETER LabelColor
        The console color for the label. Defaults to Gray.
    .PARAMETER ValueColor
        The console color for the value. Defaults to White.
    #>
	static [void] WriteKeyValue([string]$Label, [object]$Value) {
		[WindowsConsoleFormatter]::WriteKeyValue($Label, $Value, [ConsoleColor]::Gray, [ConsoleColor]::White)
	}

	static [void] WriteKeyValue(
		[string]$Label,
		[object]$Value,
		[System.ConsoleColor]$LabelColor = [System.ConsoleColor]::Gray,
		[System.ConsoleColor]$ValueColor = [System.ConsoleColor]::White
	) {
		$renderedValue = if ($null -eq $Value) { '<null>' } else { [string]$Value }
		Write-Host ('{0,-18} ' -f ($Label + ':')) -NoNewline -ForegroundColor $LabelColor
		Write-Host $renderedValue -ForegroundColor $ValueColor
	}

	<#
    .SYNOPSIS
        Writes an indented bullet point message.
    .PARAMETER Message
        The bullet point text.
    .PARAMETER Color
        The console color for the bullet. Defaults to Gray.
    #>
	static [void] WriteBullet(
		[string]$Message,
		[System.ConsoleColor]$Color = [System.ConsoleColor]::Gray
	) {
		Write-Host ('  - ' + $Message) -ForegroundColor $Color
	}

	<#
    .SYNOPSIS
        Writes a progress indicator to the console.
    .PARAMETER Activity
        The activity description.
    .PARAMETER Status
        The current status message.
    .PARAMETER PercentComplete
        The completion percentage (0-100).
    .PARAMETER Id
        The progress bar ID. Defaults to 1.
    #>
	static [void] WriteProgress(
		[string]$Activity,
		[string]$Status,
		[int]$PercentComplete,
		[int]$Id = 1
	) {
		Write-Progress -Id $Id -Activity $Activity -Status $Status -PercentComplete $PercentComplete
	}

	<#
    .SYNOPSIS
        Completes a progress indicator by ID.
    .PARAMETER Id
        The progress bar ID to complete. Defaults to 1.
    #>
	static [void] CompleteProgress([int]$Id = 1) {
		Write-Progress -Id $Id -Activity '' -Completed
	}

	<#
    .SYNOPSIS
        Writes a timestamped log entry to console and optionally to a file.
    .PARAMETER Message
        The log message text.
    .PARAMETER LogFile
        Optional file path to append the log entry to. If null or empty, only writes to console.
    #>
	static [void] WriteLog(
		[string]$Message,
		[string]$LogFile
	) {
		$entry = '[{0}] {1}' -f ([WindowsConsoleFormatter]::GetTimestamp()), $Message
		Write-Host $entry

		if (-not [string]::IsNullOrWhiteSpace($LogFile)) {
			$entry | Out-File -FilePath $LogFile -Append -Encoding utf8
		}
	}
}


<#
.SYNOPSIS
    Writes a timestamped log message to console and optionally to a log file.
.DESCRIPTION
    A wrapper around WindowsConsoleFormatter::WriteLog that provides a convenient function-based interface
    for timestamped logging.
.PARAMETER Message
    The message text to log.
.PARAMETER LogFile
    Optional file path to append the log entry to. If not specified, only writes to console.
#>
function Write-Log {
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)] [string]$Message,
		[string]$LogFile
	)

	[WindowsConsoleFormatter]::WriteLog($Message, $LogFile)
}
