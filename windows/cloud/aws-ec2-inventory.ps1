<#
.SYNOPSIS
    Inventory AWS EC2 instances and their properties.
.DESCRIPTION
    Uses AWS CLI to list EC2 instances, exports details to CSV.
.PARAMETER OutputCsv
    Path to export results.
#>
param(
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'aws-ec2-inventory/aws-ec2-inventory.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

$instances = aws ec2 describe-instances | ConvertFrom-Json
$results = @()
foreach ($r in $instances.Reservations) {
	foreach ($i in $r.Instances) {
		$results += [PSCustomObject]@{
			InstanceId = $i.InstanceId
			State      = $i.State.Name
			Type       = $i.InstanceType
			PublicIp   = $i.PublicIpAddress
			PrivateIp  = $i.PrivateIpAddress
			LaunchTime = $i.LaunchTime
		}
	}
}
$results | Format-Table -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
