<#
.SYNOPSIS
    Run an authorized multi-signal surface map for one or more targets.
.DESCRIPTION
    Collects DNS resolution, HTTP/TLS metadata, and optional bounded port-scan
    checks for explicitly authorized targets.
.PARAMETER Target
    One or more authorized targets.
.PARAMETER TargetsFile
    Optional file containing targets, one per line.
.PARAMETER EnablePortScan
    Enable bounded TCP checks for top ports.
.PARAMETER TopPorts
    Number of top ports to test when port scanning is enabled.
.PARAMETER TimeoutSeconds
    Timeout used for HTTP/TLS and port checks.
.PARAMETER AcknowledgeAuthorizedUse
    Required value AUTHORIZED_LAB_USE when -EnablePortScan is set.
.PARAMETER OutputJson
    Path to export JSON output.
.PARAMETER OutputCsv
    Path to export CSV output.
.EXAMPLE
    pwsh ./windows/recon/authorized-surface-map.ps1 -Target demo.lab.internal -EnablePortScan -AcknowledgeAuthorizedUse AUTHORIZED_LAB_USE
#>
param(
	[string[]]$Target = @(),
	[string]$TargetsFile = '',
	[switch]$EnablePortScan,
	[ValidateRange(1, 100)]
	[int]$TopPorts = 20,
	[ValidateRange(1, 30)]
	[int]$TimeoutSeconds = 5,
	[string]$AcknowledgeAuthorizedUse = '',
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'authorized-surface-map/authorized-surface-map.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'authorized-surface-map/authorized-surface-map.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

if ($EnablePortScan -and $AcknowledgeAuthorizedUse -ne 'AUTHORIZED_LAB_USE') {
	throw 'Port scanning requires -AcknowledgeAuthorizedUse AUTHORIZED_LAB_USE'
}

$targets = [System.Collections.Generic.List[string]]::new()
foreach ($entry in $Target) {
	if (-not [string]::IsNullOrWhiteSpace($entry)) {
		$targets.Add($entry.Trim())
	}
}

if (-not [string]::IsNullOrWhiteSpace($TargetsFile)) {
	if (-not (Test-Path -LiteralPath $TargetsFile)) {
		throw "Targets file not found: $TargetsFile"
	}

	Get-Content -LiteralPath $TargetsFile | ForEach-Object {
		if (-not [string]::IsNullOrWhiteSpace($_) -and -not $_.Trim().StartsWith('#')) {
			$targets.Add($_.Trim())
		}
	}
}

if ($targets.Count -eq 0) {
	throw 'At least one target is required via -Target or -TargetsFile.'
}

$topCommonPorts = @(443, 80, 3389, 22, 445, 5985, 5986, 53, 135, 139, 25, 110, 143, 636, 389, 8443, 8080, 1433, 1521, 3306, 5432, 27017, 6379, 9200, 11211)
$portsToScan = $topCommonPorts | Select-Object -First $TopPorts
$findings = @()

<#
.SYNOPSIS
    Adds one normalized surface-map finding.
#>
function Add-Finding {
	param(
		[string]$TargetName,
		[string]$Category,
		[string]$Status,
		[string]$Details,
		[string]$Recommendation
	)

	$script:findings += [PSCustomObject]@{
		Target         = $TargetName
		Category       = $Category
		Status         = $Status
		Details        = $Details
		Recommendation = $Recommendation
	}
}

<#
.SYNOPSIS
    Collects bounded HTTP metadata for a target.
#>
function Get-HttpStatusSummary {
	param([string]$TargetName, [string]$Scheme)

	$uri = '{0}://{1}' -f $Scheme, $TargetName

	try {
		$response = Invoke-WebRequest -Uri $uri -Method Head -TimeoutSec $TimeoutSeconds -MaximumRedirection 1 -ErrorAction Stop
		Add-Finding -TargetName $TargetName -Category ($Scheme.ToUpperInvariant()) -Status 'OK' -Details "Status=$([int]$response.StatusCode), Server=$([string]$response.Headers['Server'])" -Recommendation 'Review response metadata and banner exposure.'
	}
	catch {
		Add-Finding -TargetName $TargetName -Category ($Scheme.ToUpperInvariant()) -Status 'INFO' -Details $_.Exception.Message -Recommendation 'No action required if this endpoint is intentionally unavailable.'
	}
}

<#
.SYNOPSIS
    Performs bounded TCP checks for top common ports.
#>
function Invoke-PortScan {
	param([string]$TargetName)

	if (-not $EnablePortScan) {
		Add-Finding -TargetName $TargetName -Category 'PortScan' -Status 'SKIPPED' -Details 'Port scanning disabled.' -Recommendation 'Enable with explicit authorization token for lab use.'
		return
	}

	$openPorts = @()
	foreach ($port in $portsToScan) {
		$testResult = Test-NetConnection -ComputerName $TargetName -Port $port -InformationLevel Quiet -WarningAction SilentlyContinue
		if ($testResult) {
			$openPorts += $port
		}
	}

	if ($openPorts.Count -gt 0) {
		Add-Finding -TargetName $TargetName -Category 'PortScan' -Status 'OK' -Details ('Open ports: {0}' -f ($openPorts -join ', ')) -Recommendation 'Validate exposed services against authorized scope.'
	}
	else {
		Add-Finding -TargetName $TargetName -Category 'PortScan' -Status 'INFO' -Details 'No open ports found in selected top-port set.' -Recommendation 'Increase TopPorts only for approved environments.'
	}
}

foreach ($targetName in $targets | Select-Object -Unique) {
	try {
		$resolved = Resolve-DnsName -Name $targetName -Type A -ErrorAction Stop | Select-Object -First 1
		Add-Finding -TargetName $targetName -Category 'Resolution' -Status 'OK' -Details "Resolved IPv4: $([string]$resolved.IPAddress)" -Recommendation 'Confirm ownership and scope before deeper testing.'
	}
	catch {
		Add-Finding -TargetName $targetName -Category 'Resolution' -Status 'WARNING' -Details $_.Exception.Message -Recommendation 'Use direct IPs when DNS is intentionally absent.'
	}

	Get-HttpStatusSummary -TargetName $targetName -Scheme 'https'
	Get-HttpStatusSummary -TargetName $targetName -Scheme 'http'

	try {
		$tcp = [System.Net.Sockets.TcpClient]::new()
		$connect = $tcp.ConnectAsync($targetName, 443)
		if ($connect.Wait([TimeSpan]::FromSeconds($TimeoutSeconds))) {
			$ssl = [System.Net.Security.SslStream]::new($tcp.GetStream(), $false, { $true })
			$ssl.AuthenticateAsClient($targetName)
			$cert = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($ssl.RemoteCertificate)
			Add-Finding -TargetName $targetName -Category 'TLS' -Status 'OK' -Details "Subject=$($cert.Subject); NotAfter=$($cert.NotAfter.ToUniversalTime().ToString('o'))" -Recommendation 'Review cert expiry and issuer trust.'
			$ssl.Dispose()
		}
		else {
			Add-Finding -TargetName $targetName -Category 'TLS' -Status 'INFO' -Details 'TLS handshake timeout on port 443.' -Recommendation 'No action required if HTTPS is not expected.'
		}

		$tcp.Dispose()
	}
	catch {
		Add-Finding -TargetName $targetName -Category 'TLS' -Status 'INFO' -Details $_.Exception.Message -Recommendation 'No action required if HTTPS is intentionally absent.'
	}

	Invoke-PortScan -TargetName $targetName
}

$report = [ordered]@{
	SchemaVersion = '1.0'
	Tool          = 'authorized-surface-map'
	GeneratedAt   = [DateTime]::UtcNow.ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Summary       = [ordered]@{
		targets         = @($targets | Select-Object -Unique).Count
		findings        = @($findings).Count
		ok              = @($findings | Where-Object Status -EQ 'OK').Count
		warning         = @($findings | Where-Object Status -EQ 'WARNING').Count
		info            = @($findings | Where-Object Status -EQ 'INFO').Count
		skipped         = @($findings | Where-Object Status -EQ 'SKIPPED').Count
		portScanEnabled = [bool]$EnablePortScan
	}
	Findings      = $findings
}

$findings | Export-Csv -Path $OutputCsv -NoTypeInformation
$report | ConvertTo-Json -Depth 7 | Set-Content -Path $OutputJson -Encoding utf8
Write-Host "Authorized surface map exported to $OutputJson and $OutputCsv" -ForegroundColor Green
