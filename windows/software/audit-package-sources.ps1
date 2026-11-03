<#
.SYNOPSIS
    Inventory package-manager source posture on Windows.
.DESCRIPTION
    Collects visible source configuration from Winget, Chocolatey, Scoop, NuGet, and Microsoft Store/App Installer.
    The script is read-only and does not change package-manager configuration.
.PARAMETER OutputJson
    Path to the JSON report.
.PARAMETER OutputCsv
    Path to the CSV report.
.EXAMPLE
    .\windows\software\audit-package-sources.ps1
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'audit-package-sources/windows-package-sources.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'audit-package-sources/windows-package-sources.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

function Get-UtcStamp {
	return [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
}

function Test-CommandAvailable {
	param([Parameter(Mandatory)][string]$Name)
	return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function New-SourceRecord {
	param(
		[Parameter(Mandatory)][string]$Manager,
		[string]$Name = '',
		[string]$Value = '',
		[string]$Enabled = '',
		[string]$Trusted = '',
		[string]$Scope = '',
		[string]$State = '',
		[string]$RawLine = '',
		[string]$DetectedVia = '',
		[string]$Notes = ''
	)

	[PSCustomObject]@{
		Manager     = $Manager
		Name        = $Name
		Value       = $Value
		Enabled     = $Enabled
		Trusted     = $Trusted
		Scope       = $Scope
		State       = $State
		RawLine     = $RawLine
		DetectedVia = $DetectedVia
		Notes       = $Notes
	}
}

function Get-WingetSources {
	$records = @()
	if (-not (Test-CommandAvailable -Name 'winget')) {
		return $records
	}

	try {
		$raw = (& winget source list 2>&1 | Out-String)
	}
	catch {
		return $records
	}

	foreach ($line in @($raw -split "`r?`n")) {
		$trimmed = $line.Trim()
		if ([string]::IsNullOrWhiteSpace($trimmed) -or $trimmed -match '^-{3,}$' -or $trimmed -match '^(Name|Source)\b') {
			continue
		}

		$parts = @($trimmed -split '\s{2,}' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
		if ($parts.Count -lt 2) {
			continue
		}

		$records += New-SourceRecord -Manager 'Winget' -Name $parts[0] -Value $parts[1] -Enabled ($(if ($parts.Count -ge 5) { $parts[4] } else { '' })) -Trusted ($(if ($parts.Count -ge 4) { $parts[3] } else { '' })) -Scope 'Machine' -State ($(if ($parts.Count -ge 3) { $parts[2] } else { '' })) -RawLine $trimmed -DetectedVia 'winget source list' -Notes 'VisibleWingetSource'
	}

	return $records
}

function Get-ChocolateySources {
	$records = @()
	if (-not (Test-CommandAvailable -Name 'choco')) {
		return $records
	}

	try {
		$raw = (& choco source list --limit-output 2>&1 | Out-String)
	}
	catch {
		return $records
	}

	foreach ($line in @($raw -split "`r?`n")) {
		$trimmed = $line.Trim()
		if ([string]::IsNullOrWhiteSpace($trimmed) -or $trimmed -match '^-{3,}$' -or $trimmed -match '^(Chocolatey|Sources?)\b') {
			continue
		}

		$parts = @($trimmed -split '\|' | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
		if ($parts.Count -lt 2) {
			$parts = @($trimmed -split '\s{2,}' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
		}

		if ($parts.Count -lt 2) {
			continue
		}

		$records += New-SourceRecord -Manager 'Chocolatey' -Name $parts[0] -Value $parts[1] -Enabled ($(if ($parts.Count -ge 3) { $parts[2] } else { '' })) -Trusted ($(if ($parts.Count -ge 5) { $parts[4] } else { '' })) -Scope 'Machine' -State ($(if ($parts.Count -ge 4) { $parts[3] } else { '' })) -RawLine $trimmed -DetectedVia 'choco source list' -Notes 'VisibleChocolateySource'
	}

	return $records
}

function Get-ScoopBuckets {
	$records = @()
	if (-not (Test-CommandAvailable -Name 'scoop')) {
		return $records
	}

	try {
		$raw = (& scoop bucket list 2>&1 | Out-String)
	}
	catch {
		return $records
	}

	foreach ($line in @($raw -split "`r?`n")) {
		$trimmed = $line.Trim()
		if ([string]::IsNullOrWhiteSpace($trimmed) -or $trimmed -match '^(bucket|name)\b' -or $trimmed -match '^-{3,}$') {
			continue
		}

		$parts = @($trimmed -split '\s{2,}' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
		if ($parts.Count -lt 1) {
			$parts = @($trimmed -split '\s+' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
		}

		if ($parts.Count -lt 1) {
			continue
		}

		$records += New-SourceRecord -Manager 'Scoop' -Name $parts[0] -Value ($(if ($parts.Count -ge 2) { $parts[1] } else { '' })) -Enabled 'True' -Trusted '' -Scope 'CurrentUser' -State 'Bucket' -RawLine $trimmed -DetectedVia 'scoop bucket list' -Notes 'VisibleScoopBucket'
	}

	return $records
}

function Get-NuGetSources {
	$records = @()
	$candidatePaths = @(
		(Join-Path $env:AppData 'NuGet\NuGet.Config'),
		(Join-Path $env:ProgramData 'NuGet\Config\NuGet.Config')
	)

	foreach ($path in $candidatePaths) {
		if (-not (Test-Path -LiteralPath $path)) {
			continue
		}

		try {
			[xml]$xml = Get-Content -LiteralPath $path -Raw
			foreach ($node in @($xml.configuration.packageSources.add)) {
				$scope = if ($path -like '*AppData*') { 'CurrentUser' } else { 'Machine' }
				$records += New-SourceRecord -Manager 'NuGet' -Name ([string]$node.key) -Value ([string]$node.value) -Enabled 'True' -Trusted '' -Scope $scope -State 'ConfigSource' -RawLine $path -DetectedVia 'NuGet.Config' -Notes 'VisibleNuGetSource'
			}
		}
		catch {
			Write-Warning ('Unable to parse NuGet config source file {0}: {1}' -f $path, $_.Exception.Message)
		}
	}

	return $records
}

function Get-MicrosoftStorePosture {
	$records = @()

	$storePackage = $null
	try {
		$storePackage = Get-AppxPackage -Name 'Microsoft.WindowsStore' -AllUsers -ErrorAction Stop | Select-Object -First 1
	}
	catch {
		try {
			$storePackage = Get-AppxPackage -Name 'Microsoft.WindowsStore' -ErrorAction SilentlyContinue | Select-Object -First 1
		}
		catch {
			$storePackage = $null
		}
	}

	$appInstaller = $null
	try {
		$appInstaller = Get-AppxPackage -Name 'Microsoft.DesktopAppInstaller' -AllUsers -ErrorAction Stop | Select-Object -First 1
	}
	catch {
		try {
			$appInstaller = Get-AppxPackage -Name 'Microsoft.DesktopAppInstaller' -ErrorAction SilentlyContinue | Select-Object -First 1
		}
		catch {
			$appInstaller = $null
		}
	}

	$records += New-SourceRecord -Manager 'Microsoft Store' -Name 'Microsoft.WindowsStore' -Value ($(if ($storePackage) { [string]$storePackage.Version } else { '' })) -Enabled ($(if ($storePackage) { 'Present' } else { 'Absent' })) -Trusted 'Microsoft' -Scope 'Machine' -State ($(if ($storePackage) { 'Installed' } else { 'Missing' })) -RawLine '' -DetectedVia 'Get-AppxPackage' -Notes 'StoreClientAvailability'
	$records += New-SourceRecord -Manager 'Microsoft Store' -Name 'Microsoft.DesktopAppInstaller' -Value ($(if ($appInstaller) { [string]$appInstaller.Version } else { '' })) -Enabled ($(if ($appInstaller) { 'Present' } else { 'Absent' })) -Trusted 'Microsoft' -Scope 'Machine' -State ($(if ($appInstaller) { 'Installed' } else { 'Missing' })) -RawLine '' -DetectedVia 'Get-AppxPackage' -Notes 'WingetAppInstallerAvailability'

	return $records
}

$records = @()
$records += Get-WingetSources
$records += Get-ChocolateySources
$records += Get-ScoopBuckets
$records += Get-NuGetSources
$records += Get-MicrosoftStorePosture
$records = @($records | Sort-Object Manager, Name, Value)

$summary = [PSCustomObject]@{
	ComputerName         = $env:COMPUTERNAME
	TotalSourceEntries   = [int]$records.Count
	WingetAvailable      = [bool](Test-CommandAvailable -Name 'winget')
	ChocolateyAvailable  = [bool](Test-CommandAvailable -Name 'choco')
	ScoopAvailable       = [bool](Test-CommandAvailable -Name 'scoop')
	NuGetSourcesDetected = [int](@($records | Where-Object Manager -EQ 'NuGet').Count)
	StoreClientPresent   = [bool](@($records | Where-Object { $_.Manager -eq 'Microsoft Store' -and $_.Name -eq 'Microsoft.WindowsStore' -and $_.State -eq 'Installed' }).Count)
	AppInstallerPresent  = [bool](@($records | Where-Object { $_.Manager -eq 'Microsoft Store' -and $_.Name -eq 'Microsoft.DesktopAppInstaller' -and $_.State -eq 'Installed' }).Count)
}

$result = [PSCustomObject]@{
	schemaVersion = '1.0'
	tool          = 'audit-package-sources'
	generatedAt   = Get-UtcStamp
	computerName  = $env:COMPUTERNAME
	summary       = $summary
	findings      = $records
}

$result | ConvertTo-Json -Depth 6 | Set-Content -Path $OutputJson -Encoding utf8
$records | Export-Csv -Path $OutputCsv -NoTypeInformation

Write-Host "Package source audit exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$records |
	Select-Object Manager, Name, Value, Enabled, Trusted, Scope, State |
	Format-Table -AutoSize
