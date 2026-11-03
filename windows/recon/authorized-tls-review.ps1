<#
.SYNOPSIS
    Capture TLS certificate details for authorized endpoints.
.DESCRIPTION
    Opens a bounded TLS connection and reports certificate metadata including
    subject, issuer, validity windows, thumbprint, and protocol details.
.PARAMETER Target
    Authorized TLS host.
.PARAMETER Port
    TLS port to connect to.
.PARAMETER ServerName
    SNI name to send. Defaults to Target.
.PARAMETER TimeoutSeconds
    TCP connection timeout.
.PARAMETER OutputJson
    Path to export JSON output.
.PARAMETER OutputCsv
    Path to export CSV output.
.EXAMPLE
    pwsh ./windows/recon/authorized-tls-review.ps1 -Target demo.lab.internal -Port 443
#>
param(
	[Parameter(Mandatory)]
	[string]$Target,

	[ValidateRange(1, 65535)]
	[int]$Port = 443,

	[string]$ServerName = '',

	[ValidateRange(1, 30)]
	[int]$TimeoutSeconds = 5,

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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'authorized-tls-review/authorized-tls-review.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'authorized-tls-review/authorized-tls-review.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

if ([string]::IsNullOrWhiteSpace($ServerName)) {
	$ServerName = $Target
}

$result = $null
$tcp = $null
$ssl = $null

try {
	$tcp = [System.Net.Sockets.TcpClient]::new()
	$connectTask = $tcp.ConnectAsync($Target, $Port)
	if (-not $connectTask.Wait([TimeSpan]::FromSeconds($TimeoutSeconds))) {
		throw "TLS connection timeout after $TimeoutSeconds seconds."
	}

	$ssl = [System.Net.Security.SslStream]::new($tcp.GetStream(), $false, { $true })
	$handshakeTask = $ssl.AuthenticateAsClientAsync($ServerName)
	if (-not $handshakeTask.Wait([TimeSpan]::FromSeconds($TimeoutSeconds))) {
		throw "TLS handshake timeout after $TimeoutSeconds seconds."
	}

	$cert = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($ssl.RemoteCertificate)
	$result = [PSCustomObject]@{
		Target          = $Target
		Port            = $Port
		ServerName      = $ServerName
		Status          = 'OK'
		Subject         = $cert.Subject
		Issuer          = $cert.Issuer
		NotBeforeUtc    = $cert.NotBefore.ToUniversalTime().ToString('o')
		NotAfterUtc     = $cert.NotAfter.ToUniversalTime().ToString('o')
		Thumbprint      = $cert.Thumbprint
		SignatureAlg    = $cert.SignatureAlgorithm.FriendlyName
		TlsProtocol     = [string]$ssl.SslProtocol
		CipherAlgorithm = [string]$ssl.CipherAlgorithm
		CipherStrength  = [int]$ssl.CipherStrength
		Recommendation  = 'Review expiry windows and issuer trust policy.'
	}
}
catch {
	$result = [PSCustomObject]@{
		Target          = $Target
		Port            = $Port
		ServerName      = $ServerName
		Status          = 'ERROR'
		Subject         = ''
		Issuer          = ''
		NotBeforeUtc    = ''
		NotAfterUtc     = ''
		Thumbprint      = ''
		SignatureAlg    = ''
		TlsProtocol     = ''
		CipherAlgorithm = ''
		CipherStrength  = 0
		Recommendation  = $_.Exception.Message
	}
}
finally {
	if ($ssl) { $ssl.Dispose() }
	if ($tcp) { $tcp.Dispose() }
}

$report = [ordered]@{
	SchemaVersion = '1.0'
	Tool          = 'authorized-tls-review'
	GeneratedAt   = [DateTime]::UtcNow.ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Result        = $result
}

@($result) | Export-Csv -Path $OutputCsv -NoTypeInformation
$report | ConvertTo-Json -Depth 6 | Set-Content -Path $OutputJson -Encoding utf8
Write-Host "Authorized TLS review exported to $OutputJson and $OutputCsv" -ForegroundColor Green
