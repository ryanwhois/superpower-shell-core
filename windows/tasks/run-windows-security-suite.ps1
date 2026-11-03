<#
.SYNOPSIS
    Run a safe Windows security suite and collect artifacts.
.DESCRIPTION
    Orchestrates read-only Windows tooling, writes a suite manifest, and can
    generate a markdown report over the produced JSON and CSV artifacts.
.PARAMETER OutputDirectory
    Directory where suite artifacts are written.
.PARAMETER ReportMarkdown
    Path to the markdown report.
.PARAMETER LookbackHours
    How far back event-log style scripts should query.
.PARAMETER MaxLogonEvents
    Bounded event count for the failed logon audit.
.PARAMETER MaxItems
    Bounded row count for other inventory scripts.
.PARAMETER DaysBack
    Lookback window for recent-file and persistence style scripts.
.PARAMETER DnsHosts
    DNS targets used by the DNS validation step. An empty array skips active DNS queries.
.PARAMETER NoReport
    Skip the markdown report generation step.
.PARAMETER SkipIncidentBundle
    Skip the incident-bundle collection step.
.EXAMPLE
    .\windows\tasks\run-windows-security-suite.ps1 -OutputDirectory out\windows-suite
#>
param(
	[string]$OutputDirectory = $null,

	[string]$ReportMarkdown,

	[ValidateRange(1, 168)]
	[int]$LookbackHours = 24,

	[ValidateRange(10, 5000)]
	[int]$MaxLogonEvents = 250,

	[ValidateRange(10, 1000)]
	[int]$MaxItems = 200,

	[ValidateRange(1, 90)]
	[int]$DaysBack = 7,

	[string[]]$DnsHosts = @('about.whoisryan.chatgpt.site', 'microsoft.com'),

	[switch]$NoReport,

	[switch]$SkipIncidentBundle
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputDirectory')) { $OutputDirectory = Resolve-SpsToolOutputPath -RelativePath 'run-windows-security-suite' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputDirectory, $ReportMarkdown)

function Add-ResultRecord {
	param(
		[string]$Script,
		[string]$Path,
		[string]$Status,
		[string]$OutputJson,
		[string]$OutputCsv,
		[string]$Message,
		[double]$DurationSeconds
	)

	$script:Results += [PSCustomObject]@{
		Script          = $Script
		Path            = $Path
		Status          = $Status
		OutputJson      = $OutputJson
		OutputCsv       = $OutputCsv
		DurationSeconds = [math]::Round($DurationSeconds, 2)
		Message         = $Message
	}
}

function Write-StructuredCsv {
	param(
		[object[]]$Rows,
		[string[]]$Columns,
		[string]$Path
	)

	if (@($Rows).Count -gt 0) {
		$Rows | Select-Object $Columns | Export-Csv -Path $Path -NoTypeInformation
		return
	}

	Set-Content -Path $Path -Value ($Columns -join ',') -Encoding UTF8
}

function Invoke-ToolStep {
	param(
		[string]$Script,
		[string]$Path,
		[scriptblock]$Action,
		[string]$OutputJson = '',
		[string]$OutputCsv = '',
		[string]$Message = ''
	)

	$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
	$status = 'OK'
	$resultMessage = 'Completed successfully'

	if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path $Path)) {
		$status = 'ERROR'
		$resultMessage = 'Script not present in repository'
	}
	else {
		$previousPreference = $ErrorActionPreference
		$ErrorActionPreference = 'Stop'

		try {
			$global:LASTEXITCODE = 0
			& $Action
			if ($LASTEXITCODE -ne 0) {
				throw "Child command exited with code $LASTEXITCODE."
			}
		}
		catch {
			$status = 'ERROR'
			$resultMessage = $_.Exception.Message
		}
		finally {
			$ErrorActionPreference = $previousPreference
		}
	}

	$stopwatch.Stop()

	if ($status -eq 'OK') {
		if ($OutputJson -and -not (Test-Path $OutputJson)) {
			$status = 'ERROR'
			$resultMessage = 'Completed, but the JSON artifact was not created'
		}

		if ($OutputCsv -and -not (Test-Path $OutputCsv)) {
			$status = 'ERROR'
			if ($resultMessage -eq 'Completed successfully') {
				$resultMessage = 'Completed, but the CSV artifact was not created'
			}
			else {
				$resultMessage = "$resultMessage | CSV artifact missing"
			}
		}
	}

	$finalMessage = if ($status -eq 'OK' -and $Message) { $Message } else { $resultMessage }
	Add-ResultRecord -Script $Script -Path $Path -Status $status -OutputJson $OutputJson -OutputCsv $OutputCsv -Message $finalMessage -DurationSeconds $stopwatch.Elapsed.TotalSeconds
}

if (-not (Test-Path $OutputDirectory)) {
	New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
}

if (-not $ReportMarkdown) {
	$ReportMarkdown = Join-Path $OutputDirectory 'windows-security-report.md'
}

$artifactDir = Join-Path $OutputDirectory 'artifacts'
if (-not (Test-Path $artifactDir)) {
	New-Item -ItemType Directory -Path $artifactDir -Force | Out-Null
}

$bundleDir = Join-Path $OutputDirectory 'incident-bundle'
$suiteJson = Join-Path $OutputDirectory 'windows-security-suite.json'
$suiteCsv = Join-Path $OutputDirectory 'windows-security-suite.csv'

$Results = @()

$cimReady = $true
$cimError = ''
try {
	Get-CimInstance Win32_OperatingSystem -ErrorAction Stop | Out-Null
}
catch {
	$cimReady = $false
	$cimError = $_.Exception.Message
}

$wingetReady = $false
if (Get-Command winget -ErrorAction SilentlyContinue) {
	try {
		& winget --version *> $null
		$wingetReady = $true
	}
	catch {
		$wingetReady = $false
	}
}

$systemInfoCsv = Join-Path $artifactDir 'system-info.csv'
$systemInfoScript = Resolve-SpsToolCommand -AllowMissing -Name 'get-system-info'
if ($cimReady) {
	Invoke-ToolStep -Script 'get-system-info' -Path $systemInfoScript -Action { & $systemInfoScript -OutputCsv $systemInfoCsv } -OutputCsv $systemInfoCsv -Message 'Basic host inventory'
}
else {
	Add-ResultRecord -Script 'get-system-info' -Path $systemInfoScript -Status 'SKIPPED' -OutputJson '' -OutputCsv $systemInfoCsv -Message "CIM access unavailable: $cimError" -DurationSeconds 0
}

$hostFactsJson = Join-Path $artifactDir 'host-facts.json'
$hostFactsCsv = Join-Path $artifactDir 'host-facts.csv'
$hostFactsScript = Resolve-SpsToolCommand -AllowMissing -Name 'collect-host-facts'
Invoke-ToolStep -Script 'collect-host-facts' -Path $hostFactsScript -Action { & $hostFactsScript -OutputJson $hostFactsJson -OutputCsv $hostFactsCsv } -OutputJson $hostFactsJson -OutputCsv $hostFactsCsv -Message 'Compact Windows host facts'

$startupJson = Join-Path $artifactDir 'startup-persistence.json'
$startupCsv = Join-Path $artifactDir 'startup-persistence.csv'
$startupScript = Resolve-SpsToolCommand -AllowMissing -Name 'audit-startup-persistence'
Invoke-ToolStep -Script 'audit-startup-persistence' -Path $startupScript -Action { & $startupScript -OutputJson $startupJson -OutputCsv $startupCsv -DaysBack $DaysBack } -OutputJson $startupJson -OutputCsv $startupCsv -Message 'Startup persistence review'

$recentExecJson = Join-Path $artifactDir 'recent-executables.json'
$recentExecCsv = Join-Path $artifactDir 'recent-executables.csv'
$recentExecScript = Resolve-SpsToolCommand -AllowMissing -Name 'scan-recent-executables'
Invoke-ToolStep -Script 'scan-recent-executables' -Path $recentExecScript -Action { & $recentExecScript -OutputJson $recentExecJson -OutputCsv $recentExecCsv -DaysBack $DaysBack -MaxResults $MaxItems } -OutputJson $recentExecJson -OutputCsv $recentExecCsv -Message 'Recently modified executables and scripts'

$dnsCsv = Join-Path $artifactDir 'dns-results.csv'
$dnsScript = Resolve-SpsToolCommand -AllowMissing -Name 'test-dns'
if ($DnsHosts.Count -gt 0) {
	Invoke-ToolStep -Script 'test-dns' -Path $dnsScript -Action { & $dnsScript -Hosts $DnsHosts -OutputCsv $dnsCsv } -OutputCsv $dnsCsv -Message 'DNS reachability check'
}
else {
	Add-ResultRecord -Script 'test-dns' -Path $dnsScript -Status 'SKIPPED' -Message 'No DNS targets selected; active DNS queries skipped.'
}

$suspiciousCsv = Join-Path $artifactDir 'suspicious-processes.csv'
$suspiciousScript = Resolve-SpsToolCommand -AllowMissing -Name 'detect-suspicious-processes'
Invoke-ToolStep -Script 'detect-suspicious-processes' -Path $suspiciousScript -Action { & $suspiciousScript -OutputCsv $suspiciousCsv } -OutputCsv $suspiciousCsv -Message 'Bounded process triage'

$networkAnomalyJson = Join-Path $artifactDir 'network-anomalies.json'
$networkAnomalyCsv = Join-Path $artifactDir 'network-anomalies.csv'
$networkAnomalyScript = Resolve-SpsToolCommand -AllowMissing -Name 'hunt-network-anomalies'
Invoke-ToolStep -Script 'hunt-network-anomalies' -Path $networkAnomalyScript -Action { & $networkAnomalyScript -OutputJson $networkAnomalyJson -OutputCsv $networkAnomalyCsv -MaxResults $MaxItems } -OutputJson $networkAnomalyJson -OutputCsv $networkAnomalyCsv -Message 'Socket-to-process anomaly review'

$dnsClientJson = Join-Path $artifactDir 'dns-client-posture.json'
$dnsClientCsv = Join-Path $artifactDir 'dns-client-posture.csv'
$dnsClientScript = Resolve-SpsToolCommand -AllowMissing -Name 'audit-dns-client'
Invoke-ToolStep -Script 'audit-dns-client' -Path $dnsClientScript -Action { & $dnsClientScript -OutputJson $dnsClientJson -OutputCsv $dnsClientCsv } -OutputJson $dnsClientJson -OutputCsv $dnsClientCsv -Message 'DNS client and resolver posture'

$socketJson = Join-Path $artifactDir 'socket-exposure.json'
$socketCsv = Join-Path $artifactDir 'socket-exposure.csv'
$socketScript = Resolve-SpsToolCommand -AllowMissing -Name 'snapshot-socket-exposure'
Invoke-ToolStep -Script 'snapshot-socket-exposure' -Path $socketScript -Action { & $socketScript -OutputJson $socketJson -OutputCsv $socketCsv } -OutputJson $socketJson -OutputCsv $socketCsv -Message 'TCP and UDP socket exposure snapshot'

$firewallJson = Join-Path $artifactDir 'firewall-profile-audit.json'
$firewallCsv = Join-Path $artifactDir 'firewall-profile-audit.csv'
$firewallScript = Resolve-SpsToolCommand -AllowMissing -Name 'audit-firewall-profile'
Invoke-ToolStep -Script 'audit-firewall-profile' -Path $firewallScript -Action { & $firewallScript -OutputJson $firewallJson -OutputCsv $firewallCsv } -OutputJson $firewallJson -OutputCsv $firewallCsv -Message 'Firewall profile posture and logging review'

$baselineJson = Join-Path $artifactDir 'system-security-baseline.json'
$baselineCsv = Join-Path $artifactDir 'system-security-baseline.csv'
$baselineScript = Resolve-SpsToolCommand -AllowMissing -Name 'system-security-baseline'
Invoke-ToolStep -Script 'system-security-baseline' -Path $baselineScript -Action { & $baselineScript -OutputJson $baselineJson -OutputCsv $baselineCsv } -OutputJson $baselineJson -OutputCsv $baselineCsv -Message 'Compact host security baseline'

$servicePostureJson = Join-Path $artifactDir 'service-startup-posture.json'
$servicePostureCsv = Join-Path $artifactDir 'service-startup-posture.csv'
$servicePostureScript = Resolve-SpsToolCommand -AllowMissing -Name 'audit-service-startup-posture'
Invoke-ToolStep -Script 'audit-service-startup-posture' -Path $servicePostureScript -Action { & $servicePostureScript -OutputJson $servicePostureJson -OutputCsv $servicePostureCsv -MaxServices $MaxItems } -OutputJson $servicePostureJson -OutputCsv $servicePostureCsv -Message 'Service startup and executable path posture'

$filesystemAuditJson = Join-Path $artifactDir 'filesystem-permissions-audit.json'
$filesystemAuditCsv = Join-Path $artifactDir 'filesystem-permissions-audit.csv'
$filesystemAuditScript = Resolve-SpsToolCommand -AllowMissing -Name 'audit-filesystem-permissions'
Invoke-ToolStep -Script 'audit-filesystem-permissions' -Path $filesystemAuditScript -Action { & $filesystemAuditScript -OutputJson $filesystemAuditJson -OutputCsv $filesystemAuditCsv -MaxFindings $MaxItems } -OutputJson $filesystemAuditJson -OutputCsv $filesystemAuditCsv -Message 'Filesystem ACL and writable-path posture'

$privilegeAuditJson = Join-Path $artifactDir 'privilege-assignment-posture.json'
$privilegeAuditCsv = Join-Path $artifactDir 'privilege-assignment-posture.csv'
$privilegeAuditScript = Resolve-SpsToolCommand -AllowMissing -Name 'audit-privilege-assignment-posture'
Invoke-ToolStep -Script 'audit-privilege-assignment-posture' -Path $privilegeAuditScript -Action { & $privilegeAuditScript -OutputJson $privilegeAuditJson -OutputCsv $privilegeAuditCsv } -OutputJson $privilegeAuditJson -OutputCsv $privilegeAuditCsv -Message 'Local admin and account privilege posture'

$remoteManagementJson = Join-Path $artifactDir 'remote-management-exposure.json'
$remoteManagementCsv = Join-Path $artifactDir 'remote-management-exposure.csv'
$remoteManagementScript = Resolve-SpsToolCommand -AllowMissing -Name 'audit-remote-management-exposure'
Invoke-ToolStep -Script 'audit-remote-management-exposure' -Path $remoteManagementScript -Action { & $remoteManagementScript -OutputJson $remoteManagementJson -OutputCsv $remoteManagementCsv } -OutputJson $remoteManagementJson -OutputCsv $remoteManagementCsv -Message 'RDP/SSH/WinRM service and listener exposure'

$programInventoryJson = Join-Path $artifactDir 'windows-program-inventory.json'
$programInventoryCsv = Join-Path $artifactDir 'windows-program-inventory.csv'
$programInventoryScript = Resolve-SpsToolCommand -AllowMissing -Name 'invest-installed-programs'
Invoke-ToolStep -Script 'invest-installed-programs' -Path $programInventoryScript -Action { & $programInventoryScript -OutputJson $programInventoryJson -OutputCsv $programInventoryCsv } -OutputJson $programInventoryJson -OutputCsv $programInventoryCsv -Message 'Installed program inventory and stale entry review'

$packageJson = Join-Path $artifactDir 'windows-package-upgrades.json'
$packageCsv = Join-Path $artifactDir 'windows-package-upgrades.csv'
$packageScript = Resolve-SpsToolCommand -AllowMissing -Name 'audit-package-upgrades'
if ($wingetReady) {
	Invoke-ToolStep -Script 'audit-package-upgrades' -Path $packageScript -Action { & $packageScript -OutputJson $packageJson -OutputCsv $packageCsv } -OutputJson $packageJson -OutputCsv $packageCsv -Message 'Winget upgrade posture'
}
else {
	Add-ResultRecord -Script 'audit-package-upgrades' -Path $packageScript -Status 'SKIPPED' -OutputJson $packageJson -OutputCsv $packageCsv -Message 'Winget is not available on this host' -DurationSeconds 0
}

$packageSourceJson = Join-Path $artifactDir 'windows-package-sources.json'
$packageSourceCsv = Join-Path $artifactDir 'windows-package-sources.csv'
$packageSourceScript = Resolve-SpsToolCommand -AllowMissing -Name 'audit-package-sources'
Invoke-ToolStep -Script 'audit-package-sources' -Path $packageSourceScript -Action { & $packageSourceScript -OutputJson $packageSourceJson -OutputCsv $packageSourceCsv } -OutputJson $packageSourceJson -OutputCsv $packageSourceCsv -Message 'Package manager source posture'

$cleanupJson = Join-Path $artifactDir 'windows-software-cleanup-plan.json'
$cleanupCsv = Join-Path $artifactDir 'windows-software-cleanup-plan.csv'
$cleanupScript = Resolve-SpsToolCommand -AllowMissing -Name 'plan-software-cleanup'
Invoke-ToolStep -Script 'plan-software-cleanup' -Path $cleanupScript -Action { & $cleanupScript -ProgramInventoryJson $programInventoryJson -PackageAuditJson $packageJson -OutputPlanJson $cleanupJson -OutputPlanCsv $cleanupCsv } -OutputJson $cleanupJson -OutputCsv $cleanupCsv -Message 'Derived cleanup and upgrade plan'

$logonJson = Join-Path $artifactDir 'windows-logon-failures.json'
$logonCsv = Join-Path $artifactDir 'windows-logon-failures.csv'
$logonScript = Resolve-SpsToolCommand -AllowMissing -Name 'audit-logon-failures'
Invoke-ToolStep -Script 'audit-logon-failures' -Path $logonScript -Action { & $logonScript -LookbackHours $LookbackHours -MaxEvents $MaxLogonEvents -DetailLimit $MaxItems -OutputJson $logonJson -OutputCsv $logonCsv } -OutputJson $logonJson -OutputCsv $logonCsv -Message 'Security log failed logon summary'

$bundleManifestJson = Join-Path $bundleDir 'manifest.json'
$bundleManifestCsv = Join-Path $bundleDir 'manifest.csv'
$bundleScript = Resolve-SpsToolCommand -AllowMissing -Name 'collect-incident-bundle'
if (-not $SkipIncidentBundle) {
	Invoke-ToolStep -Script 'collect-incident-bundle' -Path $bundleScript -Action { & $bundleScript -OutputDirectory $bundleDir -ManifestJson $bundleManifestJson -ManifestCsv $bundleManifestCsv -LookbackHours $LookbackHours -MaxItems $MaxItems } -OutputJson $bundleManifestJson -OutputCsv $bundleManifestCsv -Message 'Read-only incident bundle'
}

$summary = [PSCustomObject]@{
	TotalSteps      = @($Results).Count
	Succeeded       = @($Results | Where-Object Status -EQ 'OK').Count
	Failed          = @($Results | Where-Object Status -EQ 'ERROR').Count
	Skipped         = @($Results | Where-Object Status -EQ 'SKIPPED').Count
	OutputDirectory = $OutputDirectory
	ReportMarkdown  = $ReportMarkdown
}

$suite = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'run-windows-security-suite'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Summary       = $summary
	Results       = $Results
}

$suite | ConvertTo-Json -Depth 8 | Set-Content -Path $suiteJson -Encoding UTF8
Write-StructuredCsv -Rows $Results -Columns @('Script', 'Path', 'Status', 'OutputJson', 'OutputCsv', 'DurationSeconds', 'Message') -Path $suiteCsv

if (-not $NoReport) {
	$reportScript = Resolve-SpsToolCommand -AllowMissing -Name 'generate-windows-security-report'
	if (Test-Path $reportScript) {
		& $reportScript -InputDirectory $OutputDirectory -OutputMarkdown $ReportMarkdown
		if ($SpsPackagedMode -and $LASTEXITCODE -ne 0) {
			throw "Packaged report command exited with code $LASTEXITCODE."
		}
	}
}

Write-Host 'Superpower Shell · Windows security suite completed' -ForegroundColor Cyan
Write-Host "Output directory: $OutputDirectory" -ForegroundColor Gray
Write-Host "Report markdown: $ReportMarkdown" -ForegroundColor Gray
Write-Host "Steps run: $(@($Results).Count)" -ForegroundColor Gray
Write-Host "Succeeded: $(@($Results | Where-Object Status -EQ 'OK').Count)" -ForegroundColor Gray
Write-Host "Failed: $(@($Results | Where-Object Status -EQ 'ERROR').Count)" -ForegroundColor Gray
Write-Host "Skipped: $(@($Results | Where-Object Status -EQ 'SKIPPED').Count)" -ForegroundColor Gray

$suite
if ($summary.Failed -gt 0) {
	exit 1
}
