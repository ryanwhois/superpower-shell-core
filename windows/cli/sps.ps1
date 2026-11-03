<#
.SYNOPSIS
    Launch the Superpower Shell CLI from a script or native command shim.
.DESCRIPTION
    Loads the bundled PowerShell module and forwards all arguments to sps.
#>
$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
. $toolRuntimePath
# Machine-readable commands must keep branding off stdout while still initializing
# the shared runtime. Write-Host uses the Information stream in PowerShell 7.
if ($args -contains '--json') {
	Initialize-SpsTool -ScriptPath $PSCommandPath 6>$null
}
else {
	Initialize-SpsTool -ScriptPath $PSCommandPath
}

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$modulePath = Join-Path $PSScriptRoot 'SuperpowerShell/SuperpowerShell.psd1'
Import-Module $modulePath -Force
$global:LASTEXITCODE = 0
sps @args
# A script invoked through the module can return an explicit nonzero exit without
# throwing. Propagate it across this process boundary instead of reporting success.
exit $global:LASTEXITCODE
