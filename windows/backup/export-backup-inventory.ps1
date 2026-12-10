<#
.SYNOPSIS
    Export a structured inventory of backup folders and manifests.
.DESCRIPTION
    Scans backup folders that match the Backup_YYYYMMDD_HHMMSS naming pattern,
    reads backup-manifest.json when present, and exports machine-readable JSON
    and CSV inventory artifacts.
.PARAMETER BackupPath
    Root folder that contains backup folders.
.PARAMETER OutputJson
    Path for JSON findings output.
.PARAMETER OutputCsv
    Path for CSV findings output.
.EXAMPLE
    .\export-backup-inventory.ps1 -BackupPath "E:\Backups"
#>
param(
	[Parameter(Mandatory)]
	[string]$BackupPath,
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'export-backup-inventory/windows-backup-inventory.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'export-backup-inventory/windows-backup-inventory.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

if (-not (Test-Path -LiteralPath $BackupPath)) {
	Write-Error "Backup path not found: $BackupPath"
}

$backupFolders = Get-ChildItem -LiteralPath $BackupPath -Directory |
	Where-Object { $_.Name -match '^Backup_\d{8}_\d{6}(?:_[a-f0-9]{32})?$' } |
	Sort-Object Name -Descending

$findings = foreach ($folder in $backupFolders) {
	$manifestPath = Join-Path $folder.FullName 'backup-manifest.json'
	$manifest = $null
	if (Test-Path -LiteralPath $manifestPath) {
		$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
	}

	$files = Get-ChildItem -LiteralPath $folder.FullName -Recurse -File -ErrorAction SilentlyContinue
	$sizeBytes = ($files | Measure-Object -Property Length -Sum).Sum
	if (-not $sizeBytes) { $sizeBytes = 0 }

	[PSCustomObject]@{
		BackupName          = $folder.Name
		BackupPath          = $folder.FullName
		CreatedLocal        = $folder.CreationTime
		AgeDays             = [math]::Round(((Get-Date) - $folder.CreationTime).TotalDays, 2)
		FileCount           = @($files).Count
		SizeMB              = [math]::Round(($sizeBytes / 1MB), 2)
		HasManifest         = $manifest -ne $null
		ManifestBackupDate  = if ($manifest) { [string]$manifest.BackupDate } else { $null }
		ManifestSourceCount = if ($manifest) { [int]$manifest.SourceCount } else { 0 }
		ManifestComputer    = if ($manifest) { [string]$manifest.ComputerName } else { $null }
	}
}

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'export-backup-inventory'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	BackupRoot    = (Resolve-Path -LiteralPath $BackupPath).Path
	Summary       = [PSCustomObject]@{
		TotalBackups = @($findings).Count
		WithManifest = @($findings | Where-Object HasManifest).Count
		TotalSizeMB  = [math]::Round((@($findings | Measure-Object -Property SizeMB -Sum).Sum), 2)
	}
	Findings      = @($findings)
}

$result | ConvertTo-Json -Depth 6 | Set-Content -Path $OutputJson -Encoding UTF8
$findings | Export-Csv -Path $OutputCsv -NoTypeInformation

Write-Host "Backup inventory exported to $OutputJson and $OutputCsv" -ForegroundColor Green
$findings | Select-Object BackupName, CreatedLocal, AgeDays, FileCount, SizeMB, HasManifest | Format-Table -AutoSize
