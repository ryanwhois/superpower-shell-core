<#
.SYNOPSIS
    Audit common Windows startup persistence locations.
.DESCRIPTION
    Inspects startup folders, Run keys, services, and scheduled-task patterns
    that can provide persistence. The script is read-only and exports JSON/CSV.
.PARAMETER OutputJson
    Path to export the JSON report.
.PARAMETER OutputCsv
    Path to export the CSV report.
.PARAMETER DaysBack
    How far back to consider recently modified startup artifacts.
#>
param(
	[string]$OutputJson = $null,
	[string]$OutputCsv = $null,
	[int]$DaysBack = 14
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'audit-startup-persistence/windows-startup-persistence-audit.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'audit-startup-persistence/windows-startup-persistence-audit.csv' }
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

function Test-SuspiciousCommand {
	param([string]$Value)

	if (-not $Value) {
		return $false
	}

	return $Value -match '(?i)(\\temp\\|\\appdata\\|\\downloads\\|powershell(\.exe)?\s+-enc|cmd\.exe\s+/c|wscript\.exe|cscript\.exe|rundll32\.exe|mshta\.exe|regsvr32\.exe|bitsadmin|curl\s|wget\s)'
}

function Test-SuspiciousPath {
	param([string]$Path)

	if (-not $Path) {
		return $false
	}

	return $Path -match '(?i)(\\temp\\|\\appdata\\|\\users\\public\\|\\downloads\\|\\windows\\temp\\)'
}

$cutoff = (Get-Date).AddDays( - [Math]::Abs($DaysBack))

$startupFolders = @(
	Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Startup'
	Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup'
)

foreach ($folder in ($startupFolders | Select-Object -Unique)) {
	if (-not (Test-Path $folder)) {
		Add-Finding -Category 'StartupFolder' -Name $folder -Status 'SKIPPED' -Details 'Folder not present' -Recommendation 'Startup folder not available on this host.' -Source 'Filesystem'
		continue
	}

	Get-ChildItem -Path $folder -Force -File -ErrorAction SilentlyContinue | ForEach-Object {
		$status = if ($_.LastWriteTime -ge $cutoff) { 'INFO' } else { 'OK' }
		$recommendation = if ($_.LastWriteTime -ge $cutoff) { 'Recently modified startup items deserve review.' } else { 'Startup item observed.' }
		if (Test-SuspiciousPath -Path $_.FullName) {
			$status = 'WARNING'
			$recommendation = 'Startup item lives in a user-writable path.'
		}

		Add-Finding -Category 'StartupFolder' -Name $_.Name -Status $status -Details $_.FullName -Recommendation $recommendation -Source 'Startup Folder'
	}
}

$runKeyPaths = @(
	'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
	'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce'
	'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run'
	'HKLM:\Software\Microsoft\Windows\CurrentVersion\RunOnce'
	'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
	'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\RunOnce'
)

foreach ($keyPath in $runKeyPaths) {
	if (-not (Test-Path $keyPath)) {
		Add-Finding -Category 'RunKey' -Name $keyPath -Status 'SKIPPED' -Details 'Registry path not present' -Recommendation 'No Run key data available at this path.' -Source 'Registry'
		continue
	}

	$props = Get-ItemProperty -Path $keyPath -ErrorAction SilentlyContinue
	if ($null -eq $props) {
		Add-Finding -Category 'RunKey' -Name $keyPath -Status 'SKIPPED' -Details 'Registry path unreadable' -Recommendation 'Run key could not be read.' -Source 'Registry'
		continue
	}

	$propertyNames = $props.PSObject.Properties | Where-Object { $_.Name -notin @('PSPath', 'PSParentPath', 'PSChildName', 'PSDrive', 'PSProvider') }
	if (-not $propertyNames) {
		Add-Finding -Category 'RunKey' -Name $keyPath -Status 'INFO' -Details 'No values present' -Recommendation 'Empty Run key is still useful as a baseline.' -Source 'Registry'
		continue
	}

	foreach ($prop in $propertyNames) {
		$status = if (Test-SuspiciousCommand -Value [string]$prop.Value) { 'WARNING' } else { 'INFO' }
		$recommendation = if ($status -eq 'WARNING') { 'Run key value looks like a launchable script or command.' } else { 'Run key value observed.' }
		Add-Finding -Category 'RunKey' -Name "$keyPath\$($prop.Name)" -Status $status -Details [string]$prop.Value -Recommendation $recommendation -Source 'Registry'
	}
}

try {
	$services = Get-CimInstance -ClassName Win32_Service -ErrorAction Stop | Where-Object { $_.StartMode -eq 'Auto' } | Select-Object -First 100
	foreach ($service in $services | Select-Object -First 75) {
		$status = 'INFO'
		$recommendation = 'Automatic service start observed.'
		if (Test-SuspiciousPath -Path $service.PathName) {
			$status = 'WARNING'
			$recommendation = 'Service binary or command line is in a writable path.'
		}
		Add-Finding -Category 'Service' -Name $service.Name -Status $status -Details "$($service.State) | $($service.PathName)" -Recommendation $recommendation -Source 'Win32_Service'
	}
}
catch {
	Add-Finding -Category 'Service' -Name 'Win32_Service' -Status 'ERROR' -Details $_.Exception.Message -Recommendation 'Service inventory could not be collected.' -Source 'Win32_Service'
}

try {
	$tasks = Get-ScheduledTask -ErrorAction Stop | Where-Object {
		$_.TaskPath -notlike '\Microsoft\Windows\*'
	}

	foreach ($task in $tasks | Select-Object -First 100) {
		$triggerType = ($task.Triggers | ForEach-Object { $_.PSObject.TypeNames[0] }) -join '; '
		$actionExec = ($task.Actions | Select-Object -ExpandProperty Execute -First 1)
		$status = 'INFO'
		$recommendation = 'Scheduled task observed.'

		if ($triggerType -match 'Logon|Boot|Registration' -or $actionExec -match '(?i)(powershell|cmd\.exe|wscript\.exe|cscript\.exe)') {
			$status = 'WARNING'
			$recommendation = 'Task uses a persistence-friendly trigger or launch pattern.'
		}

		Add-Finding -Category 'ScheduledTask' -Name $task.TaskName -Status $status -Details "$triggerType | $actionExec" -Recommendation $recommendation -Source 'Get-ScheduledTask'
	}
}
catch {
	Add-Finding -Category 'ScheduledTask' -Name 'Get-ScheduledTask' -Status 'SKIPPED' -Details $_.Exception.Message -Recommendation 'Scheduled task inventory could not be collected.' -Source 'Get-ScheduledTask'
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
	tool          = 'audit-startup-persistence'
	generatedAt   = Get-UtcStamp
	computerName  = $env:COMPUTERNAME
	summary       = $summary
	findings      = $results
}

$results | Format-Table Category, Name, Status, Details -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
$report | ConvertTo-Json -Depth 6 | Set-Content -Path $OutputJson -Encoding utf8

Write-Host "Startup persistence audit exported to $OutputJson and $OutputCsv" -ForegroundColor Green
