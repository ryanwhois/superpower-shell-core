<#
.SYNOPSIS
    Perform a traceroute to multiple hosts and summarize hop statistics.
.DESCRIPTION
    Runs traceroute (Test-NetConnection -TraceRoute) for each host, collects hop counts, and outputs summary statistics.
.PARAMETER Hosts
    List of hosts to trace.
.PARAMETER OutputCsv
    Path to export hop statistics.
#>
param(
	[string[]]$Hosts = @('google.com', 'cloudflare.com'),
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'trace-multi-hop/trace-multi-hop-results.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

$results = @()
foreach ($targetHost in $Hosts) {
	Write-Host "Tracing $targetHost ..."
	$trace = Test-NetConnection -ComputerName $targetHost -TraceRoute
	$hops = @($trace.TraceRoute | Where-Object {
		$hopText = [string]$_
		-not [string]::IsNullOrWhiteSpace($hopText) -and $hopText -ne '0.0.0.0' -and $hopText -ne '::'
	})
	$hopCount = $hops.Count
	$timedHops = @($hops | Where-Object {
		$responseTimeProperty = $_.PSObject.Properties['ResponseTime']
		$responseTimeProperty -and $null -ne $responseTimeProperty.Value
	})

	$maxRtt = if ($timedHops.Count -gt 0) { ($timedHops | Measure-Object -Property ResponseTime -Maximum).Maximum } else { $null }
	$minRtt = if ($timedHops.Count -gt 0) { ($timedHops | Measure-Object -Property ResponseTime -Minimum).Minimum } else { $null }
	$avgRtt = if ($timedHops.Count -gt 0) { ($timedHops | Measure-Object -Property ResponseTime -Average).Average } else { $null }

	$results += [PSCustomObject]@{
		Host     = $targetHost
		HopCount = $hopCount
		MinRttMs = if ($null -ne $minRtt) { [math]::Round($minRtt, 2) } else { $null }
		MaxRttMs = if ($null -ne $maxRtt) { [math]::Round($maxRtt, 2) } else { $null }
		AvgRttMs = if ($null -ne $avgRtt) { [math]::Round($avgRtt, 2) } else { $null }
	}
}
$results | Format-Table -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
