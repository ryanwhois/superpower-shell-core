<#
.SYNOPSIS
    Gather a compact Windows host fact snapshot.
.DESCRIPTION
    Produces a bounded host inventory with OS, hardware, storage, security, and
    network facts. The script is read-only and exports both JSON and CSV.
.PARAMETER OutputJson
    Path to export the JSON report.
.PARAMETER OutputCsv
    Path to export the CSV report.
#>
param(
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'collect-host-facts/windows-host-facts.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'collect-host-facts/windows-host-facts.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

$results = @()

function Get-UtcStamp {
	return [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
}

function Add-Finding {
	param(
		[Parameter(Mandatory)] [string]$Category,
		[Parameter(Mandatory)] [string]$Name,
		[Parameter(Mandatory)] [string]$Status,
		[Parameter(Mandatory)] [string]$Details,
		[Parameter(Mandatory)] [string]$Recommendation,
		[Parameter(Mandatory)] [string]$Source
	)

	$script:results += [PSCustomObject]@{
		Category       = $Category
		Name           = $Name
		Status         = $Status
		Details        = $Details
		Recommendation = $Recommendation
		Source         = $Source
	}
}

function Format-SizeGb {
	param([double]$Bytes)

	return [math]::Round($Bytes / 1GB, 2)
}

$computerName = $env:COMPUTERNAME
if (-not $computerName) {
	$computerName = [System.Environment]::MachineName
}

Add-Finding -Category 'Host' -Name 'ComputerName' -Status 'OK' -Details $computerName -Recommendation 'Host identity captured.' -Source 'Environment'

try {
	$os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
	Add-Finding -Category 'OS' -Name 'Caption' -Status 'OK' -Details $os.Caption -Recommendation 'Operating system identified.' -Source 'Win32_OperatingSystem'
	Add-Finding -Category 'OS' -Name 'Version' -Status 'OK' -Details $os.Version -Recommendation 'Keep the OS version aligned with patch policy.' -Source 'Win32_OperatingSystem'
	Add-Finding -Category 'OS' -Name 'BuildNumber' -Status 'OK' -Details $os.BuildNumber -Recommendation 'Use build number for inventory correlation.' -Source 'Win32_OperatingSystem'
	Add-Finding -Category 'OS' -Name 'Uptime' -Status 'INFO' -Details ((New-TimeSpan -Start $os.LastBootUpTime -End (Get-Date)).ToString()) -Recommendation 'Useful for quick triage and reboot correlation.' -Source 'Win32_OperatingSystem'
}
catch {
	Add-Finding -Category 'OS' -Name 'OperatingSystem' -Status 'ERROR' -Details $_.Exception.Message -Recommendation 'OS facts could not be collected.' -Source 'Win32_OperatingSystem'
}

try {
	$cpu = Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop | Select-Object -First 1
	Add-Finding -Category 'Hardware' -Name 'CPU' -Status 'OK' -Details $cpu.Name -Recommendation 'CPU model captured.' -Source 'Win32_Processor'
	Add-Finding -Category 'Hardware' -Name 'Cores' -Status 'INFO' -Details "$($cpu.NumberOfCores) cores / $($cpu.NumberOfLogicalProcessors) threads" -Recommendation 'Use thread count for capacity planning.' -Source 'Win32_Processor'
}
catch {
	Add-Finding -Category 'Hardware' -Name 'CPU' -Status 'ERROR' -Details $_.Exception.Message -Recommendation 'CPU facts could not be collected.' -Source 'Win32_Processor'
}

try {
	$cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
	$memoryGb = [math]::Round($cs.TotalPhysicalMemory / 1GB, 2)
	Add-Finding -Category 'Hardware' -Name 'MemoryGB' -Status 'OK' -Details "$memoryGb GB" -Recommendation 'Memory size captured for baseline review.' -Source 'Win32_ComputerSystem'
	Add-Finding -Category 'Hardware' -Name 'DomainRole' -Status 'INFO' -Details $cs.DomainRole -Recommendation 'Domain role can help classify the host.' -Source 'Win32_ComputerSystem'
}
catch {
	Add-Finding -Category 'Hardware' -Name 'MemoryGB' -Status 'ERROR' -Details $_.Exception.Message -Recommendation 'Computer system facts could not be collected.' -Source 'Win32_ComputerSystem'
}

try {
	$systemDrive = $env:SystemDrive
	if (-not $systemDrive) {
		$systemDrive = 'C:'
	}

	$disk = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$systemDrive'" -ErrorAction Stop
	$totalGb = Format-SizeGb -Bytes $disk.Size
	$freeGb = Format-SizeGb -Bytes $disk.FreeSpace
	$freePct = if ($disk.Size -gt 0) { [math]::Round(($disk.FreeSpace / $disk.Size) * 100, 2) } else { 0 }
	$status = if ($freePct -lt 15) { 'WARNING' } else { 'OK' }
	$recommendation = if ($status -eq 'WARNING') { 'Free disk space is low; review cleanup and capacity.' } else { 'Storage headroom looks acceptable.' }
	Add-Finding -Category 'Storage' -Name $systemDrive -Status $status -Details "$freeGb GB free of $totalGb GB ($freePct%)" -Recommendation $recommendation -Source 'Win32_LogicalDisk'
}
catch {
	Add-Finding -Category 'Storage' -Name 'SystemDrive' -Status 'ERROR' -Details $_.Exception.Message -Recommendation 'Storage facts could not be collected.' -Source 'Win32_LogicalDisk'
}

try {
	$tz = Get-TimeZone
	Add-Finding -Category 'Host' -Name 'TimeZone' -Status 'INFO' -Details $tz.Id -Recommendation 'Time zone is useful for event correlation.' -Source 'Get-TimeZone'
}
catch {
	Add-Finding -Category 'Host' -Name 'TimeZone' -Status 'SKIPPED' -Details $_.Exception.Message -Recommendation 'Time zone could not be queried.' -Source 'Get-TimeZone'
}

try {
	$partOfDomain = $false
	if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System') {
		$policy = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction SilentlyContinue
		if ($null -ne $policy.EnableLUA) {
			$uacStatus = if ($policy.EnableLUA -eq 1) { 'OK' } else { 'WARNING' }
			$uacRecommendation = if ($uacStatus -eq 'WARNING') { 'UAC is disabled or reduced; review the security posture.' } else { 'UAC is enabled.' }
			Add-Finding -Category 'Security' -Name 'UAC' -Status $uacStatus -Details "EnableLUA=$($policy.EnableLUA)" -Recommendation $uacRecommendation -Source 'Registry'
		}
	}

	$domainCheck = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
	$partOfDomain = [bool]$domainCheck.PartOfDomain
	Add-Finding -Category 'Security' -Name 'DomainMembership' -Status 'INFO' -Details ($partOfDomain.ToString()) -Recommendation 'Use domain membership to scope policy and asset management.' -Source 'Win32_ComputerSystem'
}
catch {
	Add-Finding -Category 'Security' -Name 'DomainMembership' -Status 'SKIPPED' -Details $_.Exception.Message -Recommendation 'Domain membership could not be queried.' -Source 'Win32_ComputerSystem'
}

try {
	$networkAdapters = Get-NetAdapter -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' }
	$adapterCount = @($networkAdapters).Count
	Add-Finding -Category 'Network' -Name 'UpAdapters' -Status 'INFO' -Details "$adapterCount adapter(s) up" -Recommendation 'Adapter count provides a quick connectivity baseline.' -Source 'Get-NetAdapter'
}
catch {
	Add-Finding -Category 'Network' -Name 'UpAdapters' -Status 'SKIPPED' -Details $_.Exception.Message -Recommendation 'Network adapter facts could not be collected.' -Source 'Get-NetAdapter'
}

$summary = [ordered]@{
	totalFindings = $results.Count
	ok            = @($results | Where-Object { $_.Status -eq 'OK' }).Count
	warning       = @($results | Where-Object { $_.Status -eq 'WARNING' }).Count
	info          = @($results | Where-Object { $_.Status -eq 'INFO' }).Count
	error         = @($results | Where-Object { $_.Status -eq 'ERROR' }).Count
	skipped       = @($results | Where-Object { $_.Status -eq 'SKIPPED' }).Count
}

$report = [ordered]@{
	schemaVersion = '1.0'
	tool          = 'collect-host-facts'
	generatedAt   = Get-UtcStamp
	computerName  = $computerName
	summary       = $summary
	findings      = $results
}

$results | Format-Table Category, Name, Status, Details -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
$report | ConvertTo-Json -Depth 6 | Set-Content -Path $OutputJson -Encoding utf8

Write-Host "Host facts exported to $OutputJson and $OutputCsv" -ForegroundColor Green
