<#
.SYNOPSIS
    Collect a read-only incident bundle for Windows triage.
.DESCRIPTION
    Captures bounded command outputs and configuration snapshots into a local
    directory and writes a manifest describing each collected artifact.
.PARAMETER OutputDirectory
    Directory where bundle artifacts are written.
.PARAMETER ManifestJson
    Path for the JSON manifest. Defaults inside the output directory.
.PARAMETER ManifestCsv
    Path for the CSV manifest. Defaults inside the output directory.
.PARAMETER LookbackHours
    How far back to query recent event log activity.
.PARAMETER MaxItems
    Maximum number of rows to include per bounded artifact.
.EXAMPLE
    .\windows\utils\collect-incident-bundle.ps1 -OutputDirectory .\output\collect-incident-bundle
#>
param(
	[string]$OutputDirectory = $null,

	[string]$ManifestJson,

	[string]$ManifestCsv,

	[ValidateRange(1, 168)]
	[int]$LookbackHours = 24,

	[ValidateRange(10, 1000)]
	[int]$MaxItems = 200
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputDirectory')) { $OutputDirectory = Resolve-SpsToolOutputPath -RelativePath 'collect-incident-bundle' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($ManifestCsv, $ManifestJson, $OutputDirectory)

function Truncate-Text {
	param(
		[string]$Text,
		[int]$MaxLength = 300
	)

	if ([string]::IsNullOrWhiteSpace($Text)) {
		return ''
	}

	$clean = ($Text -replace '\s+', ' ').Trim()
	if ($clean.Length -le $MaxLength) {
		return $clean
	}

	return $clean.Substring(0, $MaxLength - 3) + '...'
}

function Get-LogonTypeName {
	param([string]$Value)

	switch ($Value) {
		'2' { 'Interactive' }
		'3' { 'Network' }
		'4' { 'Batch' }
		'5' { 'Service' }
		'7' { 'Unlock' }
		'8' { 'NetworkCleartext' }
		'9' { 'NewCredentials' }
		'10' { 'RemoteInteractive' }
		'11' { 'CachedInteractive' }
		default { if ([string]::IsNullOrWhiteSpace($Value)) { 'Unknown' } else { "LogonType_$Value" } }
	}
}

function Get-EventDataMap {
	param([System.Diagnostics.Eventing.Reader.EventRecord]$EventRecord)

	$map = @{}
	try {
		$xml = [xml]$EventRecord.ToXml()
		foreach ($node in $xml.Event.EventData.Data) {
			if ($node.Name) {
				$map[$node.Name] = [string]$node.'#text'
			}
		}
	}
	catch {
		# Best effort only. If the XML cannot be parsed, the caller still gets a valid artifact.
	}

	return $map
}

function Get-FieldValue {
	param(
		[hashtable]$Map,
		[string[]]$Names
	)

	foreach ($name in $Names) {
		if ($Map.ContainsKey($name) -and -not [string]::IsNullOrWhiteSpace([string]$Map[$name])) {
			return [string]$Map[$name]
		}
	}

	return ''
}

function Add-ArtifactRecord {
	param(
		[string]$Name,
		[string]$Kind,
		[string]$Path,
		[string]$Status,
		[int]$ItemCount,
		[string]$Notes,
		[string]$Source
	)

	$script:Artifacts += [PSCustomObject]@{
		Name      = $Name
		Kind      = $Kind
		Path      = $Path
		Status    = $Status
		ItemCount = $ItemCount
		Notes     = $Notes
		Source    = $Source
	}
}

function Write-JsonArtifact {
	param(
		[string]$Path,
		[object]$Value
	)

	$Value | ConvertTo-Json -Depth 8 | Set-Content -Path $Path -Encoding UTF8
}

function Write-TextArtifact {
	param(
		[string]$Path,
		[object]$Value
	)

	$Value | Out-String -Width 240 | Set-Content -Path $Path -Encoding UTF8
}

function Write-CsvArtifact {
	param(
		[string]$Path,
		[object[]]$Rows,
		[string[]]$Columns
	)

	if (@($Rows).Count -gt 0) {
		$Rows | Select-Object $Columns | Export-Csv -Path $Path -NoTypeInformation
		return
	}

	Set-Content -Path $Path -Value ($Columns -join ',') -Encoding UTF8
}

function Invoke-CollectionStep {
	param(
		[string]$Name,
		[string]$Kind,
		[string]$Path,
		[scriptblock]$Collector,
		[string[]]$Columns = @(),
		[string]$Source = 'PowerShell',
		[string]$Notes = ''
	)

	$status = 'OK'
	$errorMessage = ''
	$payload = $null

	try {
		$payload = & $Collector
	}
	catch {
		$status = 'ERROR'
		$errorMessage = $_.Exception.Message
		$payload = $null
	}

	switch ($Kind) {
		'json' {
			if ($status -eq 'OK') {
				Write-JsonArtifact -Path $Path -Value $payload
			}
			else {
				Write-JsonArtifact -Path $Path -Value [PSCustomObject]@ {
					SchemaVersion = '1.0'
					Status = 'ERROR'
					Error = $errorMessage
				}
			}
		}
		'csv' {
			if ($status -eq 'OK') {
				Write-CsvArtifact -Path $Path -Rows @($payload) -Columns $Columns
			}
			else {
				Write-CsvArtifact -Path $Path -Rows @([PSCustomObject]@{
						Status = 'ERROR'
						Error  = $errorMessage
					}) -Columns @('Status', 'Error')
			}
		}
		'text' {
			if ($status -eq 'OK') {
				Write-TextArtifact -Path $Path -Value $payload
			}
			else {
				Set-Content -Path $Path -Value $errorMessage -Encoding UTF8
			}
		}
		default {
			throw "Unsupported artifact kind: $Kind"
		}
	}

	$itemCount = @($payload).Count
	Add-ArtifactRecord -Name $Name -Kind $Kind -Path $Path -Status $status -ItemCount $itemCount -Notes $(if ($status -eq 'OK') { $Notes } else { $errorMessage }) -Source $Source
}

function Get-SystemSnapshot {
	$os = Get-CimInstance Win32_OperatingSystem
	$cs = Get-CimInstance Win32_ComputerSystem
	$bios = Get-CimInstance Win32_BIOS
	$cpu = Get-CimInstance Win32_Processor
	$disks = Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3'

	[PSCustomObject]@{
		ComputerName = $env:COMPUTERNAME
		UserName     = $env:USERNAME
		Domain       = $env:USERDOMAIN
		OS           = [PSCustomObject]@{
			Caption        = $os.Caption
			Version        = $os.Version
			BuildNumber    = $os.BuildNumber
			LastBootUpTime = $os.LastBootUpTime
			InstallDate    = $os.InstallDate
		}
		Computer     = [PSCustomObject]@{
			Manufacturer  = $cs.Manufacturer
			Model         = $cs.Model
			Domain        = $cs.Domain
			TotalMemoryGB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 2)
		}
		BIOS         = [PSCustomObject]@{
			Manufacturer      = $bios.Manufacturer
			SMBIOSBIOSVersion = $bios.SMBIOSBIOSVersion
			SerialNumber      = $bios.SerialNumber
		}
		Processor    = @(
			$cpu | Select-Object Name, NumberOfCores, NumberOfLogicalProcessors, MaxClockSpeed
		)
		Disks        = @(
			$disks | Select-Object DeviceID, VolumeName,
			@{N = 'SizeGB'; E = { [math]::Round($_.Size / 1GB, 2) } },
			@{N = 'FreeGB'; E = { [math]::Round($_.FreeSpace / 1GB, 2) } }
		)
		TimeZone     = (Get-TimeZone).Id
		PowerShell   = $PSVersionTable.PSVersion.ToString()
	}
}

function Get-NetworkSnapshot {
	$ipConfigs = Get-NetIPConfiguration -ErrorAction SilentlyContinue | Select-Object -First $MaxItems
	$adapters = Get-NetAdapter -ErrorAction SilentlyContinue | Select-Object -First $MaxItems
	$routes = Get-NetRoute -ErrorAction SilentlyContinue |
		Where-Object { $_.DestinationPrefix -in @('0.0.0.0/0', '::/0') } |
		Select-Object -First $MaxItems
	$listeners = Get-NetTCPConnection -ErrorAction SilentlyContinue |
		Where-Object { $_.State -eq 'Listen' } |
		Select-Object -First $MaxItems

	[PSCustomObject]@{
		IPConfiguration = @(
			$ipConfigs | ForEach-Object {
				[PSCustomObject]@{
					InterfaceAlias = $_.InterfaceAlias
					IPv4Address    = @($_.IPv4Address | Select-Object -ExpandProperty IPAddress -ErrorAction SilentlyContinue) -join ', '
					IPv6Address    = @($_.IPv6Address | Select-Object -ExpandProperty IPAddress -ErrorAction SilentlyContinue) -join ', '
					DNSServers     = @($_.DNSServer.ServerAddresses) -join ', '
					NetProfile     = $_.NetProfile.Name
				}
			}
		)
		Adapters        = @(
			$adapters | Select-Object Name, InterfaceDescription, Status, MacAddress, LinkSpeed
		)
		DefaultRoutes   = @(
			$routes | Select-Object ifIndex, InterfaceAlias, DestinationPrefix, NextHop, RouteMetric
		)
		Listeners       = @(
			$listeners | Select-Object LocalAddress, LocalPort, OwningProcess, State
		)
	}
}

function Get-FirewallSnapshot {
	Get-NetFirewallProfile -ErrorAction SilentlyContinue |
		Select-Object Name, Enabled, DefaultInboundAction, DefaultOutboundAction,
		AllowInboundRules, AllowLocalFirewallRules, NotifyOnListen,
		LogAllowed, LogBlocked, LogMaxSizeKilobytes
}

function Get-DefenderSnapshot {
	if (-not (Get-Command Get-MpComputerStatus -ErrorAction SilentlyContinue)) {
		return [PSCustomObject]@{
			Available = $false
			Notes     = 'Defender cmdlets are not available on this host.'
		}
	}

	$status = Get-MpComputerStatus
	$prefs = Get-MpPreference

	[PSCustomObject]@{
		Available   = $true
		Status      = [PSCustomObject]@{
			AntivirusEnabled              = $status.AntivirusEnabled
			RealTimeProtection            = $status.RealTimeProtectionEnabled
			BehaviorMonitor               = $status.BehaviorMonitorEnabled
			CloudProtection               = $prefs.MAPSReporting -ne 0
			TamperProtected               = $status.IsTamperProtected
			AntivirusSignatureAge         = $status.AntivirusSignatureAge
			AntivirusSignatureLastUpdated = $status.AntivirusSignatureLastUpdated
		}
		Preferences = [PSCustomObject]@{
			DisableArchiveScanning        = $prefs.DisableArchiveScanning
			DisableRemovableDriveScanning = $prefs.DisableRemovableDriveScanning
			DisableScanningNetworkFiles   = $prefs.DisableScanningNetworkFiles
			DisableEmailScanning          = $prefs.DisableEmailScanning
			DisableScriptScanning         = $prefs.DisableScriptScanning
			ExclusionPath                 = @($prefs.ExclusionPath)
			ExclusionExtension            = @($prefs.ExclusionExtension)
			ExclusionProcess              = @($prefs.ExclusionProcess)
		}
	}
}

function Get-ServiceSnapshot {
	Get-CimInstance Win32_Service -ErrorAction SilentlyContinue |
		Select-Object -First $MaxItems Name, DisplayName, State, StartMode, StartName |
		Sort-Object Name
}

function Get-ScheduledTaskSnapshot {
	if (-not (Get-Command Get-ScheduledTask -ErrorAction SilentlyContinue)) {
		return @()
	}

	Get-ScheduledTask -ErrorAction SilentlyContinue |
		Select-Object -First $MaxItems TaskName, TaskPath, State, Author, Description |
		Sort-Object TaskName
}

function Get-LocalAccountsSnapshot {
	Get-CimInstance Win32_UserAccount -Filter 'LocalAccount=True' -ErrorAction SilentlyContinue |
		Select-Object -First $MaxItems Name, FullName, Disabled, Lockout, Status, Domain |
		Sort-Object Name
}

function Get-LocalGroupsSnapshot {
	Get-CimInstance Win32_Group -Filter 'LocalAccount=True' -ErrorAction SilentlyContinue |
		Select-Object -First $MaxItems Name, Domain, SID, LocalAccount |
		Sort-Object Name
}

function Get-StartupRunKeysSnapshot {
	$keys = @(
		'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run',
		'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
	)

	$results = foreach ($key in $keys) {
		if (Test-Path $key) {
			$props = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue
			foreach ($prop in $props.PSObject.Properties) {
				if ($prop.Name -like 'PS*') {
					continue
				}

				[PSCustomObject]@{
					Hive    = ($key -split ':')[0]
					KeyPath = $key
					Name    = $prop.Name
					Value   = [string]$prop.Value
				}
			}
		}
	}

	@($results) | Select-Object -First $MaxItems
}

function Get-FailedLogonSnapshot {
	$eventIds = @(4625, 4771, 4776)
	$startTime = (Get-Date).AddHours(-$LookbackHours)
	$raw = @()
	$status = 'OK'
	$errorMessage = ''

	try {
		$raw = Get-WinEvent -FilterHashtable @{
			LogName   = 'Security'
			Id        = $eventIds
			StartTime = $startTime
		} -MaxEvents $MaxItems -ErrorAction Stop | Sort-Object TimeCreated -Descending
	}
	catch {
		$status = 'Unavailable'
		$errorMessage = $_.Exception.Message
	}

	$events = foreach ($event in $raw | Select-Object -First $MaxItems) {
		$dataMap = Get-EventDataMap -EventRecord $event
		$logonType = Get-FieldValue -Map $dataMap -Names @('LogonType')

		[PSCustomObject]@{
			TimeCreated     = $event.TimeCreated.ToUniversalTime().ToString('o')
			EventId         = $event.Id
			ProviderName    = $event.ProviderName
			AccountName     = Get-FieldValue -Map $dataMap -Names @('TargetUserName', 'AccountName', 'SubjectUserName', 'FailureAccountName')
			DomainName      = Get-FieldValue -Map $dataMap -Names @('TargetDomainName', 'AccountDomain', 'SubjectDomainName')
			SourceIp        = Get-FieldValue -Map $dataMap -Names @('IpAddress', 'SourceNetworkAddress', 'ClientAddress')
			WorkstationName = Get-FieldValue -Map $dataMap -Names @('WorkstationName', 'Workstation', 'ClientName')
			LogonType       = $logonType
			LogonTypeName   = Get-LogonTypeName -Value $logonType
			Status          = Get-FieldValue -Map $dataMap -Names @('Status', 'FailureCode')
			SubStatus       = Get-FieldValue -Map $dataMap -Names @('SubStatus', 'FailureReason')
			FailureReason   = Get-FieldValue -Map $dataMap -Names @('FailureReason')
			Message         = Truncate-Text -Text $event.Message -MaxLength 250
		}
	}

	[PSCustomObject]@{
		QueryStatus = $status
		QueryError  = $errorMessage
		TotalEvents = @($raw).Count
		Events      = @($events)
		ByAccount   = @(
			@($events) |
				Group-Object -Property AccountName |
				Sort-Object Count -Descending |
				Select-Object -First 10 |
				ForEach-Object { [PSCustomObject]@{ Name = if ($_.Name) { [string]$_.Name } else { '<unknown>' }; Count = $_.Count } }
		)
		BySourceIp  = @(
			@($events) |
				Group-Object -Property SourceIp |
				Sort-Object Count -Descending |
				Select-Object -First 10 |
				ForEach-Object { [PSCustomObject]@{ Name = if ($_.Name) { [string]$_.Name } else { '<unknown>' }; Count = $_.Count } }
		)
	}
}

function Get-RecentEventErrors {
	$since = (Get-Date).AddHours(-$LookbackHours)
	$logs = @('System', 'Application')
	$rows = @()

	foreach ($logName in $logs) {
		try {
			$rows += Get-WinEvent -FilterHashtable @{
				LogName   = $logName
				Level     = 1, 2, 3
				StartTime = $since
			} -MaxEvents $MaxItems -ErrorAction Stop |
				Select-Object -First $MaxItems |
				ForEach-Object {
					[PSCustomObject]@{
						TimeCreated  = $_.TimeCreated.ToUniversalTime().ToString('o')
						LogName      = $logName
						EventId      = $_.Id
						Level        = $_.LevelDisplayName
						ProviderName = $_.ProviderName
						Message      = Truncate-Text -Text $_.Message -MaxLength 250
					}
				}
		}
		catch {
			$rows += [PSCustomObject]@{
				TimeCreated  = (Get-Date).ToUniversalTime().ToString('o')
				LogName      = $logName
				EventId      = 0
				Level        = 'Unavailable'
				ProviderName = 'QueryError'
				Message      = $_.Exception.Message
			}
		}
	}

	@($rows) | Select-Object -First $MaxItems
}

if (-not (Test-Path $OutputDirectory)) {
	New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
}

$ManifestJson = if ($ManifestJson) { $ManifestJson } else { Join-Path $OutputDirectory 'manifest.json' }
$ManifestCsv = if ($ManifestCsv) { $ManifestCsv } else { Join-Path $OutputDirectory 'manifest.csv' }

$Artifacts = @()

$systemJson = Join-Path $OutputDirectory 'system-snapshot.json'
Invoke-CollectionStep -Name 'system-snapshot' -Kind 'json' -Path $systemJson -Source 'CimCmdlets' -Notes 'Basic host inventory and hardware snapshot' -Collector {
	Get-SystemSnapshot
}

$networkJson = Join-Path $OutputDirectory 'network-snapshot.json'
Invoke-CollectionStep -Name 'network-snapshot' -Kind 'json' -Path $networkJson -Source 'NetTCPIP' -Notes 'Bounded adapter, route, and listener snapshot' -Collector {
	Get-NetworkSnapshot
}

$firewallJson = Join-Path $OutputDirectory 'firewall-profiles.json'
Invoke-CollectionStep -Name 'firewall-profiles' -Kind 'json' -Path $firewallJson -Source 'NetSecurity' -Notes 'Windows Firewall profile settings' -Collector {
	Get-FirewallSnapshot
}

$defenderJson = Join-Path $OutputDirectory 'defender-status.json'
Invoke-CollectionStep -Name 'defender-status' -Kind 'json' -Path $defenderJson -Source 'Defender' -Notes 'Windows Defender status and preferences' -Collector {
	Get-DefenderSnapshot
}

$servicesCsv = Join-Path $OutputDirectory 'services.csv'
Invoke-CollectionStep -Name 'services' -Kind 'csv' -Path $servicesCsv -Source 'CimCmdlets' -Notes 'Local service inventory' -Columns @('Name', 'DisplayName', 'State', 'StartMode', 'StartName') -Collector {
	Get-ServiceSnapshot
}

$tasksCsv = Join-Path $OutputDirectory 'scheduled-tasks.csv'
Invoke-CollectionStep -Name 'scheduled-tasks' -Kind 'csv' -Path $tasksCsv -Source 'ScheduledTasks' -Notes 'Scheduled task inventory' -Columns @('TaskName', 'TaskPath', 'State', 'Author', 'Description') -Collector {
	Get-ScheduledTaskSnapshot
}

$localUsersCsv = Join-Path $OutputDirectory 'local-users.csv'
Invoke-CollectionStep -Name 'local-users' -Kind 'csv' -Path $localUsersCsv -Source 'CimCmdlets' -Notes 'Local user account snapshot' -Columns @('Name', 'FullName', 'Disabled', 'Lockout', 'Status', 'Domain') -Collector {
	Get-LocalAccountsSnapshot
}

$localGroupsCsv = Join-Path $OutputDirectory 'local-groups.csv'
Invoke-CollectionStep -Name 'local-groups' -Kind 'csv' -Path $localGroupsCsv -Source 'CimCmdlets' -Notes 'Local group snapshot' -Columns @('Name', 'Domain', 'SID', 'LocalAccount') -Collector {
	Get-LocalGroupsSnapshot
}

$startupJson = Join-Path $OutputDirectory 'startup-run-keys.json'
Invoke-CollectionStep -Name 'startup-run-keys' -Kind 'json' -Path $startupJson -Source 'Registry' -Notes 'Registry Run key entries' -Collector {
	Get-StartupRunKeysSnapshot
}

$logonJson = Join-Path $OutputDirectory 'failed-logons.json'
Invoke-CollectionStep -Name 'failed-logons' -Kind 'json' -Path $logonJson -Source 'Security' -Notes 'Recent failed logon events' -Collector {
	Get-FailedLogonSnapshot
}

$eventErrorsCsv = Join-Path $OutputDirectory 'recent-event-errors.csv'
Invoke-CollectionStep -Name 'recent-event-errors' -Kind 'csv' -Path $eventErrorsCsv -Source 'EventLog' -Notes 'Recent System and Application errors and warnings' -Columns @('TimeCreated', 'LogName', 'EventId', 'Level', 'ProviderName', 'Message') -Collector {
	Get-RecentEventErrors
}

$summary = [PSCustomObject]@{
	TotalArtifacts  = @($Artifacts).Count
	Succeeded       = @($Artifacts | Where-Object Status -EQ 'OK').Count
	Failed          = @($Artifacts | Where-Object Status -EQ 'ERROR').Count
	OutputDirectory = $OutputDirectory
}

$manifest = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'collect-incident-bundle'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Summary       = $summary
	Artifacts     = $Artifacts
}

$manifest | ConvertTo-Json -Depth 8 | Set-Content -Path $ManifestJson -Encoding UTF8
Write-CsvArtifact -Path $ManifestCsv -Rows $Artifacts -Columns @('Name', 'Kind', 'Path', 'Status', 'ItemCount', 'Notes', 'Source')

Write-Host 'Superpower Shell · Windows incident bundle collected' -ForegroundColor Cyan
Write-Host "Output directory: $OutputDirectory" -ForegroundColor Gray
Write-Host "Artifacts written: $(@($Artifacts).Count)" -ForegroundColor Gray
Write-Host "Manifest: $ManifestJson" -ForegroundColor Gray

$manifest
