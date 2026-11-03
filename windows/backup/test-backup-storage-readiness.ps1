<#
.SYNOPSIS
    Validate backup destination storage readiness before running backups.
.DESCRIPTION
    Evaluates free space and path accessibility for a backup destination.
    Emits JSON and CSV artifacts with a readiness verdict and details.
.PARAMETER BackupPath
    Target backup root path to evaluate.
.PARAMETER MinimumFreeSpaceGB
    Minimum free space threshold in GB.
.PARAMETER OutputJson
    Path for JSON findings output.
.PARAMETER OutputCsv
    Path for CSV findings output.
.EXAMPLE
    .\test-backup-storage-readiness.ps1 -BackupPath "E:\Backups" -MinimumFreeSpaceGB 50
#>
param(
	[Parameter(Mandatory)]
	[string]$BackupPath,
	[int]$MinimumFreeSpaceGB = 25,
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
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'test-backup-storage-readiness/windows-backup-storage-readiness.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'test-backup-storage-readiness/windows-backup-storage-readiness.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

$qualified = Split-Path -Path $BackupPath -Qualifier
if ([string]::IsNullOrWhiteSpace($qualified)) {
	Write-Error "BackupPath must include a drive qualifier (for example E:\Backups): $BackupPath"
}

$driveName = $qualified.TrimEnd('\', ':')
$drive = Get-PSDrive -Name $driveName -ErrorAction SilentlyContinue
if (-not $drive) {
	Write-Error "Drive not found for BackupPath: $BackupPath"
}

$freeGB = [math]::Round(($drive.Free / 1GB), 2)
$usedGB = [math]::Round((($drive.Used) / 1GB), 2)
$totalGB = [math]::Round((($drive.Free + $drive.Used) / 1GB), 2)
$freePct = if (($drive.Free + $drive.Used) -gt 0) {
	[math]::Round((100 * $drive.Free / ($drive.Free + $drive.Used)), 2)
}
else {
	0
}

$pathAccessible = Test-Path -LiteralPath (Split-Path -Path $BackupPath -Qualifier)
$status = if ($pathAccessible -and $freeGB -ge $MinimumFreeSpaceGB) { 'Ready' } else { 'NotReady' }

$finding = [PSCustomObject]@{
	BackupPath         = $BackupPath
	Drive              = $driveName
	MinimumFreeSpaceGB = $MinimumFreeSpaceGB
	FreeSpaceGB        = $freeGB
	UsedSpaceGB        = $usedGB
	TotalSpaceGB       = $totalGB
	FreePercent        = $freePct
	PathAccessible     = $pathAccessible
	Status             = $status
	RecommendedAction  = if ($status -eq 'Ready') { 'Proceed' } else { 'FreeSpaceOrSelectDifferentTarget' }
}

$result = [PSCustomObject]@{
	SchemaVersion = '1.0'
	Tool          = 'test-backup-storage-readiness'
	GeneratedAt   = (Get-Date).ToUniversalTime().ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Findings      = @($finding)
}

$result | ConvertTo-Json -Depth 5 | Set-Content -Path $OutputJson -Encoding UTF8
@($finding) | Export-Csv -Path $OutputCsv -NoTypeInformation

Write-Host "Backup storage readiness exported to $OutputJson and $OutputCsv" -ForegroundColor Green
@($finding) | Format-Table -AutoSize BackupPath, Drive, FreeSpaceGB, FreePercent, MinimumFreeSpaceGB, Status
