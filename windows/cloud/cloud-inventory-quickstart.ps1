<#
.SYNOPSIS
    Quickstart: Run all cloud inventory scripts for a fast overview.
.DESCRIPTION
    Runs all inventory scripts in the cloud folder and summarizes results.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
Initialize-SpsTool -ScriptPath $PSCommandPath

$commandNames = if ($SpsPackagedMode) {
	@(Get-SpsPackagedToolCatalog | Where-Object {
		$_.category -ieq 'cloud' -and $_.name -notmatch '(?:suite|quickstart)$'
	} | Sort-Object name | ForEach-Object name)
}
else {
	@(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.ps1' -File | Where-Object {
		$_.BaseName -notmatch '(?:suite|quickstart)$'
	} | Sort-Object BaseName | ForEach-Object BaseName)
}

foreach ($commandName in $commandNames) {
	$commandPath = Resolve-SpsToolCommand -Name $commandName -Category 'cloud'
	Write-Host "Running $commandName ..."
	& $commandPath
	if ($SpsPackagedMode -and $LASTEXITCODE -ne 0) {
		throw "Packaged child command '$commandName' exited with code $LASTEXITCODE."
	}
}
Write-Host 'Cloud inventory quickstart complete.'
