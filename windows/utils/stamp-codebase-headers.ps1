<#
.SYNOPSIS
    Remove obsolete per-file branding from repository scripts.
.DESCRIPTION
    Uses script-style/Add-BrandingToFiles.ps1 to remove duplicated legacy
    branding while preserving help, shebangs, and script-specific documentation.
.PARAMETER RootPath
    Repository root or folder to scan.
.PARAMETER ToolName
    Retained for command-line compatibility. Terminal branding is centralized.
.PARAMETER Extensions
    File extensions to stamp.
.PARAMETER PassThru
    Return a summary object describing the files processed.
.EXAMPLE
    pwsh ./windows/utils/stamp-codebase-headers.ps1 -PassThru
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
	[string]$RootPath = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)),
	[string]$ToolName = 'stamp-codebase-headers',
	[string[]]$Extensions = @('.ps1', '.psm1', '.psd1', '.sh'),
	[switch]$PassThru
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
Initialize-SpsTool -ScriptPath $PSCommandPath

Write-Information "Removing obsolete per-file branding under $RootPath" -InformationAction Continue
& $SpsBrandingScript `
	-Root $RootPath `
	-IncludeExtensions $Extensions `
	-Recurse `
	-Force `
	-PassThru:$PassThru `
	-WhatIf:$WhatIfPreference
