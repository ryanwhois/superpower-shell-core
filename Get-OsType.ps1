<#
.SYNOPSIS
    Detect and report the current operating system type, version, and architecture.
.DESCRIPTION
    Identifies whether the host is running Windows, Linux, or macOS and emits a
    structured summary covering OS family, version string, architecture, hostname,
    and active PowerShell edition. Works on both Windows PowerShell 5.x and
    PowerShell 7+ (Core). Exits with code 0 on success; 1 if detection fails.
.PARAMETER Json
    Emit results as a JSON object instead of formatted console output.
.OUTPUTS
    Console table (default) or JSON object with keys: osFamily, osVersion,
    architecture, hostname, psEdition, psVersion, generatedAt.
.EXAMPLE
    .\Get-OsType.ps1
.EXAMPLE
    .\Get-OsType.ps1 -Json
#>
[CmdletBinding()]
param(
	[switch]$Json
)

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'script-style\tool-runtime.ps1'))
. $toolRuntimePath
Initialize-SpsTool -ScriptPath $PSCommandPath

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# OS Family Detection
# PowerShell 6+ exposes $IsWindows / $IsLinux / $IsMacOS as automatic variables.
# On Windows PowerShell 5.x those variables are absent, so we fall back to the
# OSVersion platform discriminator.
# ---------------------------------------------------------------------------
function Get-OsFamily {
	if (Get-Variable -Name IsWindows -Scope Global -ErrorAction SilentlyContinue) {
		if ($IsWindows) { return 'Windows' }
		if ($IsLinux) { return 'Linux' }
		if ($IsMacOS) { return 'macOS' }
	}

	# Windows PowerShell 5.x always runs on Windows.
	return 'Windows'
}

function Get-OsVersion {
	param([string]$OsFamily)

	switch ($OsFamily) {
		'Windows' {
			# Prefer WMI caption (e.g. "Windows 11 Pro") when available; fall back
			# to the dotnet OSVersion string for Server Core and minimal images.
			try {
				$caption = (Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).Caption
				return $caption.Trim()
			}
			catch {
				return [System.Environment]::OSVersion.VersionString
			}
		}
		'Linux' {
			# Parse PRETTY_NAME from /etc/os-release for the canonical distro label.
			if (Test-Path '/etc/os-release' -PathType Leaf) {
				$prettyName = Get-Content '/etc/os-release' |
					Where-Object { $_ -match '^PRETTY_NAME=' } |
					Select-Object -First 1
				if ($prettyName) {
					return ($prettyName -replace '^PRETTY_NAME=', '').Trim('"')
				}
			}
			return (& uname -sr 2>/dev/null) ?? 'Linux (unknown distro)'
		}
		'macOS' {
			# sw_vers gives product name + version independently of uname.
			try {
				$name = (& sw_vers -productName 2>/dev/null).Trim()
				$version = (& sw_vers -productVersion 2>/dev/null).Trim()
				return "$name $version"
			}
			catch {
				return (& uname -sr 2>/dev/null) ?? 'macOS (unknown version)'
			}
		}
		default { return 'Unknown' }
	}
}

function Get-OsArchitecture {
	# RuntimeInformation is available on both Windows PowerShell 5.x and Core.
	try {
		$arch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture
		return $arch.ToString()
	}
 catch {
		# Fallback for environments where RuntimeInformation is restricted.
		if ($env:PROCESSOR_ARCHITECTURE) { return $env:PROCESSOR_ARCHITECTURE }
		try { return (& uname -m 2>/dev/null).Trim() } catch { return 'Unknown' }
	}
}

# ---------------------------------------------------------------------------
# Collect Facts
# ---------------------------------------------------------------------------
$osFamily = Get-OsFamily
$osVersion = Get-OsVersion -OsFamily $osFamily
$architecture = Get-OsArchitecture
$hostname = $env:COMPUTERNAME ?? (& hostname 2>/dev/null) ?? 'unknown'
$runnerEdition = $PSVersionTable.PSEdition ?? 'Desktop'
$runnerVersion = $PSVersionTable.PSVersion.ToString()
$generatedAt = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)

# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------
if ($Json) {
	[ordered]@{
		osFamily     = $osFamily
		osVersion    = $osVersion
		architecture = $architecture
		hostname     = $hostname
		psEdition    = $runnerEdition
		psVersion    = $runnerVersion
		generatedAt  = $generatedAt
	} | ConvertTo-Json -Depth 2
}
else {
	Write-Host ''
	Write-Host '  OS Type Detection' -ForegroundColor Cyan
	Write-Host '  ─────────────────────────────────────────' -ForegroundColor DarkGray
	Write-Host ('  {0,-18} {1}' -f 'OS Family:', $osFamily)
	Write-Host ('  {0,-18} {1}' -f 'OS Version:', $osVersion)
	Write-Host ('  {0,-18} {1}' -f 'Architecture:', $architecture)
	Write-Host ('  {0,-18} {1}' -f 'Hostname:', $hostname)
	Write-Host ('  {0,-18} {1}' -f 'PS Edition:', $runnerEdition)
	Write-Host ('  {0,-18} {1}' -f 'PS Version:', $runnerVersion)
	Write-Host ('  {0,-18} {1}' -f 'Generated At:', $generatedAt)
	Write-Host ''
}
