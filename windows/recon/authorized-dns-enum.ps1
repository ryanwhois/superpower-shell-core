<#
.SYNOPSIS
    Enumerate DNS records for authorized targets.
.DESCRIPTION
    Performs bounded Resolve-DnsName queries for selected record types and
    optionally attempts an AXFR-style transfer check when explicitly allowed.
.PARAMETER Target
    Authorized DNS name or zone.
.PARAMETER RecordTypes
    DNS record types to query.
.PARAMETER AllowAxfr
    Attempt a transfer check when set.
.PARAMETER AcknowledgeAuthorizedUse
    Required token when -AllowAxfr is used.
.PARAMETER OutputJson
    Path to export JSON output.
.PARAMETER OutputCsv
    Path to export CSV output.
.EXAMPLE
    pwsh ./windows/recon/authorized-dns-enum.ps1 -Target demo.lab.internal -RecordTypes @('A','MX','TXT')
#>
param(
	[Parameter(Mandatory)]
	[string]$Target,

	[ValidateSet('A', 'AAAA', 'MX', 'TXT', 'CNAME', 'NS', 'SOA', IgnoreCase = $false)]
	[string[]]$RecordTypes = @('A', 'AAAA', 'MX', 'TXT', 'CNAME', 'NS'),

	[switch]$AllowAxfr,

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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'authorized-dns-enum/authorized-dns-enum.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'authorized-dns-enum/authorized-dns-enum.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

if ($AllowAxfr -and $AcknowledgeAuthorizedUse -ne 'AUTHORIZED_LAB_USE') {
	throw 'AXFR checks require -AcknowledgeAuthorizedUse AUTHORIZED_LAB_USE'
}

$rows = @()

<#
.SYNOPSIS
    Adds a normalized DNS finding row.
#>
function Add-Row {
	param(
		[string]$RecordType,
		[string]$Name,
		[string]$Value,
		[string]$Status,
		[string]$Details
	)

	$script:rows += [PSCustomObject]@{
		Target     = $Target
		RecordType = $RecordType
		Name       = $Name
		Value      = $Value
		Status     = $Status
		Details    = $Details
	}
}

foreach ($recordType in $RecordTypes) {
	try {
		$answers = Resolve-DnsName -Name $Target -Type $recordType -ErrorAction Stop
		if (@($answers).Count -eq 0) {
			Add-Row -RecordType $recordType -Name $Target -Value '' -Status 'INFO' -Details 'No records returned.'
			continue
		}

		foreach ($answer in $answers) {
			$value = ''
			if ($answer.PSObject.Properties.Name -contains 'IPAddress') { $value = [string]$answer.IPAddress }
			elseif ($answer.PSObject.Properties.Name -contains 'NameHost') { $value = [string]$answer.NameHost }
			elseif ($answer.PSObject.Properties.Name -contains 'Strings') { $value = (@($answer.Strings) -join '; ') }
			elseif ($answer.PSObject.Properties.Name -contains 'PrimaryServer') { $value = [string]$answer.PrimaryServer }
			else { $value = ($answer | Out-String).Trim() }

			Add-Row -RecordType $recordType -Name ([string]$answer.Name) -Value $value -Status 'OK' -Details 'Record resolved successfully.'
		}
	}
	catch {
		Add-Row -RecordType $recordType -Name $Target -Value '' -Status 'WARNING' -Details $_.Exception.Message
	}
}

if ($AllowAxfr) {
	Add-Row -RecordType 'AXFR' -Name $Target -Value '' -Status 'INFO' -Details 'AXFR transfer checks are not performed automatically in this PowerShell-safe implementation.'
}

$report = [ordered]@{
	SchemaVersion = '1.0'
	Tool          = 'authorized-dns-enum'
	GeneratedAt   = [DateTime]::UtcNow.ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Summary       = [ordered]@{
		findings = @($rows).Count
		ok       = @($rows | Where-Object Status -EQ 'OK').Count
		warning  = @($rows | Where-Object Status -EQ 'WARNING').Count
		info     = @($rows | Where-Object Status -EQ 'INFO').Count
	}
	Findings      = $rows
}

$rows | Export-Csv -Path $OutputCsv -NoTypeInformation
$report | ConvertTo-Json -Depth 7 | Set-Content -Path $OutputJson -Encoding utf8
Write-Host "Authorized DNS enum exported to $OutputJson and $OutputCsv" -ForegroundColor Green
