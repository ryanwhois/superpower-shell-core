<#
.SYNOPSIS
    Find broken shortcut (.lnk) files under a given path.
.DESCRIPTION
    Scans for .lnk files whose targets do not exist, exports to CSV.
.PARAMETER RootPath
    Root directory to scan.
.PARAMETER OutputCsv
    Path to export results.
#>
param(
	[string]$RootPath = "$env:USERPROFILE\Desktop",
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'find-broken-shortcuts/broken-shortcuts.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

# Find all .lnk (shortcut) files recursively
$lnks = Get-ChildItem -Path $RootPath -Recurse -Filter '*.lnk' -ErrorAction SilentlyContinue

# Create Windows Script Host Shell COM object to read shortcut properties
$shell = New-Object -ComObject WScript.Shell
$results = @()

# Check each shortcut to see if its target still exists
foreach ($lnk in $lnks) {
	# Read the Target Path from the Shortcut
	$target = $shell.CreateShortcut($lnk.FullName).TargetPath
	# Test If the Target File or Directory Exists
	if (-not (Test-Path $target)) {
		$results += [PSCustomObject]@{ Shortcut = $lnk.FullName; Target = $target }
	}
}
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
$results | Format-Table -AutoSize Shortcut, Target
