<#
.SYNOPSIS
    Run a compact Windows quick-triage workflow.
.DESCRIPTION
    Executes a bounded set of Windows host/network/persistence checks and emits
    quick-triage JSON/CSV manifests similar to the Linux quick triage flow.
.PARAMETER IncludeDriftInventories
    Include local scheduled task and Windows Update service inventories for saved-run comparisons.
.PARAMETER Profile
    Select QuickTriage or the four-step local desktop investigation.
.PARAMETER OutputDirectory
    Output directory for triage artifacts.
.PARAMETER DaysBack
    Lookback window for persistence/recent executable checks.
.PARAMETER MaxItems
    Maximum rows per bounded collectors.
.PARAMETER OutputJson
    Output JSON summary path.
.PARAMETER OutputCsv
    Output CSV summary path.
.EXAMPLE
    pwsh ./windows/tasks/run-windows-quick-triage.ps1 -OutputDirectory reports/windows-quick-triage
#>
param(
	[string]$OutputDirectory = $null,

	[ValidateRange(1, 30)]
	[int]$DaysBack = 3,

	[ValidateRange(10, 1000)]
	[int]$MaxItems = 120,

	[string]$OutputJson = '',

	[string]$OutputCsv = '',
	[ValidateSet('QuickTriage','InvestigateThisPC')][string]$Profile = 'QuickTriage',
	[switch]$IncludeDriftInventories
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if ($Profile -eq 'InvestigateThisPC') {
    $profileHelper = Join-Path (Split-Path -Parent $toolRuntimePath) 'local-investigation.ps1'
    Assert-SpsPackageFile -Path $profileHelper
    . $profileHelper
    if (-not $OutputDirectory) { $OutputDirectory = Resolve-SpsToolOutputPath -RelativePath ("investigations/" + [guid]::NewGuid()) }
    $ok = Invoke-SpsLocalInvestigation -Directory $OutputDirectory -SummaryJson $OutputJson -SummaryCsv $OutputCsv -IncludeDriftInventories:$IncludeDriftInventories
    if (-not $ok) { throw "Investigation incomplete. Review $OutputDirectory/investigation.json." }
    return
}
if (-not $PSBoundParameters.ContainsKey('OutputDirectory')) { $OutputDirectory = Resolve-SpsToolOutputPath -RelativePath 'run-windows-quick-triage' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputDirectory, $OutputJson)

if (-not (Test-Path -LiteralPath $OutputDirectory)) {
	New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
}

if ([string]::IsNullOrWhiteSpace($OutputJson)) {
	$OutputJson = Join-Path $OutputDirectory 'windows-quick-triage.json'
}

if ([string]::IsNullOrWhiteSpace($OutputCsv)) {
	$OutputCsv = Join-Path $OutputDirectory 'windows-quick-triage.csv'
}

$artifactsDir = Join-Path $OutputDirectory ('artifacts/' + [guid]::NewGuid())
if (-not (Test-Path -LiteralPath $artifactsDir)) {
	New-Item -ItemType Directory -Path $artifactsDir -Force | Out-Null
}

$results = @()

<#
.SYNOPSIS
    Appends one triage execution result row.
#>
function Add-Result {
	param(
		[string]$Script,
		[string]$Status,
		[string]$OutputJson,
		[string]$OutputCsv,
		[string]$Message
	)

	$script:results += [PSCustomObject]@{
		Script     = $Script
		Status     = $Status
		OutputJson = $OutputJson
		OutputCsv  = $OutputCsv
		Message    = $Message
	}
}

<#
.SYNOPSIS
    Invokes a triage step and captures status safely.
#>
function Invoke-TriageStep {
	param(
		[string]$Name,
		[string]$Path,
		[scriptblock]$Action,
		[string]$StepOutputJson = '',
		[string]$StepOutputCsv = ''
	)

	if (-not (Test-Path -LiteralPath $Path)) {
		Add-Result -Script $Name -Status 'SKIPPED' -OutputJson $StepOutputJson -OutputCsv $StepOutputCsv -Message 'Script not present in repository.'
		return
	}

	try {
		$global:LASTEXITCODE = 0
		& $Action
		foreach ($file in @($StepOutputJson, $StepOutputCsv)) { if ($file -and -not [IO.File]::Exists($file)) { throw "Missing declared output: $file" } }
		if ($LASTEXITCODE -ne 0) {
			throw "Packaged child command exited with code $LASTEXITCODE."
		}
		Add-Result -Script $Name -Status 'OK' -OutputJson $StepOutputJson -OutputCsv $StepOutputCsv -Message 'Completed successfully.'
	}
	catch {
		Add-Result -Script $Name -Status 'ERROR' -OutputJson $StepOutputJson -OutputCsv $StepOutputCsv -Message $_.Exception.Message
	}
}

$hostFactsJson = Join-Path $artifactsDir 'host-facts.json'
$hostFactsCsv = Join-Path $artifactsDir 'host-facts.csv'
$hostFactsScript = Resolve-SpsToolCommand -Name 'collect-host-facts'
Invoke-TriageStep -Name 'collect-host-facts' -Path $hostFactsScript -Action { & $hostFactsScript -OutputJson $hostFactsJson -OutputCsv $hostFactsCsv } -StepOutputJson $hostFactsJson -StepOutputCsv $hostFactsCsv

$softwareCsv = Join-Path $artifactsDir 'installed-software.csv'
$softwareScript = Resolve-SpsToolCommand -Name 'audit-installed-software'
Invoke-TriageStep -Name 'audit-installed-software' -Path $softwareScript -Action { & $softwareScript -OutputCsv $softwareCsv } -StepOutputCsv $softwareCsv

$startupJson = Join-Path $artifactsDir 'startup-persistence.json'
$startupCsv = Join-Path $artifactsDir 'startup-persistence.csv'
$startupScript = Resolve-SpsToolCommand -Name 'audit-startup-persistence'
Invoke-TriageStep -Name 'audit-startup-persistence' -Path $startupScript -Action { & $startupScript -DaysBack $DaysBack -OutputJson $startupJson -OutputCsv $startupCsv } -StepOutputJson $startupJson -StepOutputCsv $startupCsv

$recentJson = Join-Path $artifactsDir 'recent-executables.json'
$recentCsv = Join-Path $artifactsDir 'recent-executables.csv'
$recentScript = Resolve-SpsToolCommand -Name 'scan-recent-executables'
Invoke-TriageStep -Name 'scan-recent-executables' -Path $recentScript -Action { & $recentScript -DaysBack $DaysBack -MaxResults $MaxItems -OutputJson $recentJson -OutputCsv $recentCsv } -StepOutputJson $recentJson -StepOutputCsv $recentCsv

$networkJson = Join-Path $artifactsDir 'network-anomalies.json'
$networkCsv = Join-Path $artifactsDir 'network-anomalies.csv'
$networkScript = Resolve-SpsToolCommand -Name 'hunt-network-anomalies'
Invoke-TriageStep -Name 'hunt-network-anomalies' -Path $networkScript -Action { & $networkScript -MaxResults $MaxItems -OutputJson $networkJson -OutputCsv $networkCsv } -StepOutputJson $networkJson -StepOutputCsv $networkCsv

$socketJson = Join-Path $artifactsDir 'socket-exposure.json'
$socketCsv = Join-Path $artifactsDir 'socket-exposure.csv'
$socketScript = Resolve-SpsToolCommand -Name 'snapshot-socket-exposure'
Invoke-TriageStep -Name 'snapshot-socket-exposure' -Path $socketScript -Action { & $socketScript -OutputJson $socketJson -OutputCsv $socketCsv } -StepOutputJson $socketJson -StepOutputCsv $socketCsv

$dnsJson = Join-Path $artifactsDir 'dns-client-posture.json'
$dnsCsv = Join-Path $artifactsDir 'dns-client-posture.csv'
$dnsScript = Resolve-SpsToolCommand -Name 'audit-dns-client'
Invoke-TriageStep -Name 'audit-dns-client' -Path $dnsScript -Action { & $dnsScript -OutputJson $dnsJson -OutputCsv $dnsCsv } -StepOutputJson $dnsJson -StepOutputCsv $dnsCsv

$report = [ordered]@{
	SchemaVersion = '1.0'
	Tool          = 'run-windows-quick-triage'
	GeneratedAt   = [DateTime]::UtcNow.ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Summary       = [ordered]@{
		scripts         = @($results).Count
		ok              = @($results | Where-Object Status -EQ 'OK').Count
		error           = @($results | Where-Object Status -EQ 'ERROR').Count
		skipped         = @($results | Where-Object Status -EQ 'SKIPPED').Count
		outputDirectory = $OutputDirectory
	}
	Results       = $results
}

$results | Export-Csv -Path $OutputCsv -NoTypeInformation
$report | ConvertTo-Json -Depth 7 | Set-Content -Path $OutputJson -Encoding utf8
Write-Host "Windows quick triage completed with artifacts in $OutputDirectory" -ForegroundColor Green
if ($SpsPackagedMode -and $report.Summary.error -gt 0) {
	exit 1
}
