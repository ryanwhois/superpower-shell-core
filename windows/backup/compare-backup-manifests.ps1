<#
.SYNOPSIS
    Compare two backup manifests to identify source-level drift.
.DESCRIPTION
    Compares backup-manifest.json files between two backup folders. If specific
    backup names are not provided, the script compares the two most recent
    timestamped backup folders in the backup root path.
.PARAMETER BackupPath
    Root folder that contains backup folders.
.PARAMETER NewerBackupName
    Backup folder name to treat as the newer baseline.
.PARAMETER OlderBackupName
    Backup folder name to treat as the older baseline.
.PARAMETER OutputJson
    Path for JSON findings output.
.PARAMETER OutputCsv
    Path for CSV findings output.
.EXAMPLE
    .\compare-backup-manifests.ps1 -BackupPath "E:\Backups"
.EXAMPLE
    .\compare-backup-manifests.ps1 -BackupPath "E:\Backups" -NewerBackupName "Backup_20260720_010000" -OlderBackupName "Backup_20260713_010000"
#>
param(
	[Parameter(Mandatory)]
	[string]$BackupPath,
	[string]$NewerBackupName,
	[string]$OlderBackupName,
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'compare-backup-manifests/windows-backup-manifest-comparison.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'compare-backup-manifests/windows-backup-manifest-comparison.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

if (-not (Test-Path -LiteralPath $BackupPath)) {
	Write-Error "Backup path not found: $BackupPath"
}

$backupFolders = Get-ChildItem -LiteralPath $BackupPath -Directory |
	Where-Object { $_.Name -match '^Backup_\d{8}_\d{6}(?:_[a-f0-9]{32})?$' } |
	Sort-Object Name -Descending

if ($backupFolders.Count -lt 2) {
	Write-Error "At least two backup folders are required under $BackupPath"
}

if (-not $NewerBackupName -or -not $OlderBackupName) {
	$NewerBackupName = $backupFolders[0].Name
	$OlderBackupName = $backupFolders[1].Name
}

$newerPath = Join-Path $BackupPath $NewerBackupName
$olderPath = Join-Path $BackupPath $OlderBackupName

if (-not (Test-Path -LiteralPath $newerPath)) {
	Write-Error "Newer backup folder not found: $newerPath"
}
if (-not (Test-Path -LiteralPath $olderPath)) {
	Write-Error "Older backup folder not found: $olderPath"
}

$newerManifestPath = Join-Path $newerPath 'backup-manifest.json'
$olderManifestPath = Join-Path $olderPath 'backup-manifest.json'

if (-not (Test-Path -LiteralPath $newerManifestPath)) {
	Write-Error "Missing manifest: $newerManifestPath"
}
if (-not (Test-Path -LiteralPath $olderManifestPath)) {
	Write-Error "Missing manifest: $olderManifestPath"
}

$newerManifest = Get-Content -LiteralPath $newerManifestPath -Raw | ConvertFrom-Json
$olderManifest = Get-Content -LiteralPath $olderManifestPath -Raw | ConvertFrom-Json

# Build index maps keyed by source path for deterministic comparison.
$newerBySource = @{}
foreach ($entry in @($newerManifest.Results)) {
	$newerBySource[[string]$entry.Source] = $entry
}
$olderBySource = @{}
foreach ($entry in @($olderManifest.Results)) {
	$olderBySource[[string]$entry.Source] = $entry
}

$allSources = @($newerBySource.Keys + $olderBySource.Keys | Sort-Object -Unique)

$findings = foreach ($source in $allSources) {
	$newEntry = $newerBySource[$source]
	$oldEntry = $olderBySource[$source]

	$newSuccess = if ($newEntry) { [bool]$newEntry.Success } else { $false }
	$oldSuccess = if ($oldEntry) { [bool]$oldEntry.Success } else { $false }
	$newSize = if ($newEntry) { [double]$newEntry.SizeMB } else { 0.0 }
	$oldSize = if ($oldEntry) { [double]$oldEntry.SizeMB } else { 0.0 }

	[PSCustomObject]@{
		Source        = $source
		InNewerBackup = $newEntry -ne $null
		InOlderBackup = $oldEntry -ne $null
		NewerSuccess  = $newSuccess
		OlderSuccess  = $oldSuccess
		NewerSizeMB   = [math]::Round($newSize, 2)
		OlderSizeMB   = [math]::Round($oldSize, 2)
		SizeDeltaMB   = [math]::Round(($newSize - $oldSize), 2)
		Drift         = if (($newEntry -eq $null) -or ($oldEntry -eq $null) -or ($newSuccess -ne $oldSuccess)) { 'Yes' } else { 'No' }
	}
}

$result = [PSCustomObject]@{
	SchemaVersion   = '1.0'
	Tool            = 'compare-backup-manifests'
	GeneratedAt     = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName    = $env:COMPUTERNAME
	ComparedBackups = [PSCustomObject]@{
		Newer = $NewerBackupName
		Older = $OlderBackupName
	}
	Summary         = [PSCustomObject]@{
		SourceCount = @($findings).Count
		DriftCount  = @($findings | Where-Object Drift -EQ 'Yes').Count
	}
	Findings        = @($findings)
}

$result | ConvertTo-Json -Depth 7 | Set-Content -Path $OutputJson -Encoding UTF8
$findings | Export-Csv -Path $OutputCsv -NoTypeInformation

Write-Host "Backup manifest comparison exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$findings |
	Sort-Object -Property @{ Expression = 'Drift'; Descending = $true }, Source |
	Format-Table -AutoSize Source, InNewerBackup, InOlderBackup, NewerSuccess, OlderSuccess, SizeDeltaMB, Drift
