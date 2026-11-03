<#
.SYNOPSIS
    Collect authorized HTTP response fingerprints for a target host.
.DESCRIPTION
    Runs a bounded HTTP request to collect status code, headers, latency, and
    title hints for authorized targets.
.PARAMETER Target
    Authorized host or FQDN to probe.
.PARAMETER Scheme
    Request scheme (http or https).
.PARAMETER Path
    Request path to probe.
.PARAMETER MaxTimeSeconds
    Timeout budget in seconds.
.PARAMETER FollowRedirects
    Follow HTTP redirects when set.
.PARAMETER OutputJson
    Path to export JSON output.
.PARAMETER OutputCsv
    Path to export CSV output.
.EXAMPLE
    pwsh ./windows/recon/authorized-http-fingerprint.ps1 -Target demo.lab.internal -Scheme https -Path /health
#>
param(
	[Parameter(Mandatory)]
	[string]$Target,

	[ValidateSet('http', 'https')]
	[string]$Scheme = 'https',

	[string]$Path = '/',

	[ValidateRange(1, 30)]
	[int]$MaxTimeSeconds = 5,

	[switch]$FollowRedirects,

	[string]$OutputJson = $null,
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'authorized-http-fingerprint/authorized-http-fingerprint.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'authorized-http-fingerprint/authorized-http-fingerprint.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

<#
.SYNOPSIS
    Extracts a page title from HTML content when present.
#>
function Get-HtmlTitle {
	param([string]$Content)

	if ([string]::IsNullOrWhiteSpace($Content)) {
		return ''
	}

	$match = [regex]::Match($Content, '<title[^>]*>(?<title>.*?)</title>', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
	if ($match.Success) {
		return ($match.Groups['title'].Value -replace '\s+', ' ').Trim()
	}

	return ''
}

$uri = '{0}://{1}{2}' -f $Scheme, $Target, $Path
$start = Get-Date

try {
	$response = Invoke-WebRequest -Uri $uri -Method Get -TimeoutSec $MaxTimeSeconds -MaximumRedirection ($(if ($FollowRedirects) { 5 } else { 0 })) -ErrorAction Stop
	$latencyMs = [math]::Round(((Get-Date) - $start).TotalMilliseconds, 2)

	$result = [PSCustomObject]@{
		Target         = $Target
		Uri            = $uri
		StatusCode     = [int]$response.StatusCode
		Status         = 'OK'
		ServerHeader   = [string]$response.Headers['Server']
		ContentType    = [string]$response.Headers['Content-Type']
		Title          = Get-HtmlTitle -Content $response.Content
		LatencyMs      = $latencyMs
		Recommendation = 'Review banner disclosure and security headers.'
	}
}
catch {
	$latencyMs = [math]::Round(((Get-Date) - $start).TotalMilliseconds, 2)
	$result = [PSCustomObject]@{
		Target         = $Target
		Uri            = $uri
		StatusCode     = 0
		Status         = 'ERROR'
		ServerHeader   = ''
		ContentType    = ''
		Title          = ''
		LatencyMs      = $latencyMs
		Recommendation = "Request failed: $($_.Exception.Message)"
	}
}

$report = [ordered]@{
	SchemaVersion = '1.0'
	Tool          = 'authorized-http-fingerprint'
	GeneratedAt   = [DateTime]::UtcNow.ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Result        = $result
}

@($result) | Export-Csv -Path $OutputCsv -NoTypeInformation
$report | ConvertTo-Json -Depth 6 | Set-Content -Path $OutputJson -Encoding utf8
Write-Host "Authorized HTTP fingerprint exported to $OutputJson and $OutputCsv" -ForegroundColor Green
