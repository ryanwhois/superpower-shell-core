<#
.SYNOPSIS
    Automated test suite for cloud inventory scripts.
.DESCRIPTION
    Runs a series of cloud inventory and audit scripts, checks for expected output files.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
Initialize-SpsTool -ScriptPath $PSCommandPath

$outputDirectory = Resolve-SpsToolOutputPath -RelativePath 'cloud-inventory-suite'
$azureOutput = Join-Path $outputDirectory 'test-azure-resource-inventory.csv'
$awsOutput = Join-Path $outputDirectory 'test-aws-s3-bucket-audit.csv'
$gcpOutput = Join-Path $outputDirectory 'test-gcp-vm-list.csv'
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($azureOutput, $awsOutput, $gcpOutput)

$azureCommand = Resolve-SpsToolCommand -Name 'azure-resource-inventory' -Category 'cloud'
$awsCommand = Resolve-SpsToolCommand -Name 'aws-s3-bucket-audit' -Category 'cloud'
$gcpCommand = Resolve-SpsToolCommand -Name 'gcp-list-vms' -Category 'cloud'

& $azureCommand -SubscriptionId '00000000-0000-0000-0000-000000000000' -OutputCsv $azureOutput
if ($SpsPackagedMode -and $LASTEXITCODE -ne 0) { throw "azure-resource-inventory exited with code $LASTEXITCODE." }
& $awsCommand -OutputCsv $awsOutput
if ($SpsPackagedMode -and $LASTEXITCODE -ne 0) { throw "aws-s3-bucket-audit exited with code $LASTEXITCODE." }
& $gcpCommand -Project 'my-gcp-project' -OutputCsv $gcpOutput
if ($SpsPackagedMode -and $LASTEXITCODE -ne 0) { throw "gcp-list-vms exited with code $LASTEXITCODE." }
if ((Test-Path $azureOutput) -and (Test-Path $awsOutput) -and (Test-Path $gcpOutput)) {
	Write-Host 'Cloud inventory suite passed.'
}
else {
	throw 'Cloud inventory suite failed because one or more expected output files were not created.'
}
