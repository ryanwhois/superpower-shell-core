#Requires -Version 7.0
<#
.SYNOPSIS
    Create, inspect, verify and retain Windows file backups.
.DESCRIPTION
    Copies each source directory into its own destination and records copy outcomes
    and file counts. Verification checks the manifest, destination counts and bytes.
.PARAMETER Action
    Select file backup creation, verification, listing, retention, or status.
.PARAMETER BackupPath
    Backup root. For VerifyBackup specify one run directory.
.PARAMETER SourcePaths
    Source directories for CreateBackup.
.PARAMETER BackupType
    Files is the supported creation mode.
.PARAMETER RetentionDays
    Positive minimum age in days for retention candidates.
.PARAMETER OutputCsv
    Optional destination for create or list results in CSV format.
.PARAMETER ApplyRetention
    Delete eligible backup directories. Omit for a preview.
.PARAMETER IncludeSystemState
    Legacy parameter. File backups do not support system state.
.EXAMPLE
    .\manage-windows-backup.ps1 -Action CreateBackup -BackupPath 'E:\Backups' -SourcePaths 'C:\Projects','D:\Projects'
.EXAMPLE
    .\manage-windows-backup.ps1 -Action DeleteOldBackups -BackupPath 'E:\Backups' -RetentionDays 30
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [ValidateSet('CreateBackup', 'RestoreBackup', 'ListBackups', 'GetStatus', 'VerifyBackup', 'DeleteOldBackups', 'ScheduleBackup')]
    [string]$Action,
    [string]$BackupPath,
    [string[]]$SourcePaths,
    [ValidateSet('SystemImage', 'Files', 'Both')]
    [string]$BackupType = 'Files',
    [ValidateRange(1, 365000)]
    [int]$RetentionDays = 30,
    [switch]$ApplyRetention,
    [bool]$IncludeSystemState = $false,
    [string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
    throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
Initialize-SpsTool -ScriptPath $PSCommandPath
$backupNamePattern = '^Backup_\d{8}_\d{6}(?:_[a-f0-9]{32})?$'

function Get-BackupFullPath([string]$Path) {
    $provider = $null
    $drive = $null
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path, [ref]$provider, [ref]$drive)
    if ($provider.Name -ne 'FileSystem') { throw "Expected a filesystem path: $Path" }
    return [IO.Path]::TrimEndingDirectorySeparator($full)
}

function Assert-PlainDirectoryPath([string]$Path) {
    # Reject redirected ancestors, including a junction above a not-yet-created root.
    for ($cursor = [IO.DirectoryInfo]::new($Path); $null -ne $cursor; $cursor = $cursor.Parent) {
        if ($cursor.Exists -and ($cursor.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Backup paths cannot pass through a reparse point: $($cursor.FullName)"
        }
    }
}

function Measure-BackupContents([string]$Path) {
    # Enumerate with Force so hidden files participate. Never follow redirected children.
    $count = 0L
    $bytes = 0L
    $entries = [Collections.Generic.SortedDictionary[string,object]]::new([StringComparer]::Ordinal)
    foreach ($item in Get-ChildItem -LiteralPath $Path -Recurse -Force -ErrorAction Stop) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Unexpected reparse point: $($item.FullName)" }
        $relative = [IO.Path]::GetRelativePath($Path, $item.FullName).Replace('\', '/')
        $entries.Add($relative, $item)
    }
    $digest = [Security.Cryptography.IncrementalHash]::CreateHash('SHA256')
    try {
        foreach ($entry in $entries.GetEnumerator()) {
            # Zero terminates a filename and cannot occur in a filesystem name.
            $digest.AppendData([Text.Encoding]::UTF8.GetBytes($entry.Key))
            $digest.AppendData([byte[]]@(0))
            if ($entry.Value.PSIsContainer) { $digest.AppendData([byte[]]@(0)); continue }
            $digest.AppendData([byte[]]@(1))
            $fileHash = Get-FileHash -LiteralPath $entry.Value.FullName -Algorithm SHA256
            $digest.AppendData([Convert]::FromHexString($fileHash.Hash))
            $count++
            $bytes += $entry.Value.Length
        }
        return @{ Count=$count; Bytes=$bytes; Sha256=[Convert]::ToHexString($digest.GetHashAndReset()) }
    } finally { $digest.Dispose() }
}

function New-FileBackup([string[]]$Sources, [string]$Destination) {
    $root = Get-BackupFullPath $Destination
    Assert-PlainDirectoryPath $root
    $sourceSet = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $sourceList = foreach ($source in $Sources) {
        $full = Get-BackupFullPath $source
        Assert-PlainDirectoryPath $full
        if (-not $sourceSet.Add($full)) { throw "Repeated source: $source" }
        $relativeRoot = [IO.Path]::GetRelativePath($full, $root)
        if (-not [IO.Path]::IsPathRooted($relativeRoot) -and $relativeRoot -notmatch '^\.\.(?:[\\/]|$)') {
            throw "Backup root must be outside source directory: $full"
        }
        $full
    }

    $runId = [guid]::NewGuid().ToString('N')
    $runName = 'Backup_{0}_{1}' -f (Get-Date -Format 'yyyyMMdd_HHmmss'), $runId
    $runPath = Join-Path $root $runName
    [void][IO.Directory]::CreateDirectory($root)
    [void](New-Item -ItemType Directory -Path $runPath -ErrorAction Stop)
    $rows = [Collections.Generic.List[object]]::new()
    $totalBytes = 0L
    foreach ($full in $sourceList) {
        $relative = 'source-{0:D4}' -f ($rows.Count + 1)
        $target = Join-Path $runPath $relative
        $row = [ordered]@{
            Source = $full; Destination = $target; RelativeDestination = $relative
            Status = 'Failed'; Success = $false; ExitCode = $null; Message = ''
            TreeSha256 = $null; FileCount = $null; SizeBytes = $null; SizeMB = $null; DurationSec = 0
        }
        $timer = [Diagnostics.Stopwatch]::StartNew()
        try {
            if (-not (Test-Path -LiteralPath $full -PathType Container)) {
                $row.Status = 'MissingSource'
                throw "Source directory missing: $full"
            }
            $logPath = Join-Path $runPath "$relative.log"
            $copyArguments = @($full, $target, '/E', '/XJ', '/R:3', '/W:5', '/MT:8', '/NP', '/NDL', '/NFL', "/LOG:$logPath")
            # Robocopy reserves 0–7 for successful outcomes.
            $PSNativeCommandUseErrorActionPreference = $false
            & robocopy.exe @copyArguments | Out-Host
            $row.ExitCode = $LASTEXITCODE
            if ($row.ExitCode -lt 0 -or $row.ExitCode -ge 8) { throw "Robocopy exited with code $($row.ExitCode)." }
            $observed = Measure-BackupContents $target
            $original = Measure-BackupContents $full
            if ($original.Sha256 -ne $observed.Sha256) { throw 'Copied file names or contents differ from the source.' }
            $row.TreeSha256 = $observed.Sha256
            $totalBytes += $observed.Bytes
            $row.FileCount = $observed.Count
            $row.SizeBytes = $observed.Bytes
            $row.SizeMB = [math]::Round($observed.Bytes / 1MB, 2)
            $row.Success = $true
            $row.Status = 'Copied'
        }
        catch { $row.Message = $_.Exception.Message }
        $row.DurationSec = [math]::Round($timer.Elapsed.TotalSeconds, 2)
        $rows.Add([pscustomobject]$row)
    }
    $failedCount = @($rows | Where-Object { -not $_.Success }).Count
    $manifest = [pscustomobject]@{
        SchemaVersion = '2.0'; Tool = 'manage-windows-backup'; RunId = $runId
        BackupDate = [datetime]::UtcNow.ToString('o'); BackupFolder = $runPath
        SourceCount = $rows.Count; TotalSizeMB = [math]::Round($totalBytes / 1MB, 2)
        BackupType = 'Files'; ComputerName = $env:COMPUTERNAME
        Status = if ($failedCount -eq 0) { 'Complete' } else { 'Incomplete' }
        Results = $rows
    }
    $manifestPath = Join-Path $runPath 'backup-manifest.json'
    $temporary = "$manifestPath.tmp"
    $manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $temporary -Encoding utf8
    [IO.File]::Move($temporary, $manifestPath)
    return $manifest
}

function Get-BackupList([string]$Path) {
    Get-ChildItem -LiteralPath $Path -Directory | Where-Object { $_.Name -match $backupNamePattern } |
        Sort-Object Name -Descending | ForEach-Object {
            $folder = $_
            $manifestPath = Join-Path $folder.FullName 'backup-manifest.json'
            $manifest = if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
                try { Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable }
                catch { Write-Warning "Unreadable manifest in $($folder.FullName)" }
            }
            [pscustomobject]@{
                BackupName = $folder.Name; Path = $folder.FullName; Date = $folder.CreationTime
                Age = [math]::Round(((Get-Date) - $folder.CreationTime).TotalDays, 1)
                SizeMB = if ($manifest) { $manifest.TotalSizeMB }
                HasManifest = $null -ne $manifest
                SourceCount = if ($manifest) { $manifest.SourceCount }
            }
        }
}

function Test-BackupIntegrity([string]$Path) {
    $run = Get-BackupFullPath $Path
    Assert-PlainDirectoryPath $run
    $manifest = Get-Content -LiteralPath (Join-Path $run 'backup-manifest.json') -Raw | ConvertFrom-Json -AsHashtable
    $isLegacy = -not $manifest.ContainsKey('SchemaVersion')
    if (-not $isLegacy -and ($manifest.SchemaVersion -ne '2.0' -or $manifest.Tool -ne 'manage-windows-backup')) {
        throw 'Unsupported backup manifest.'
    }
    if (-not $isLegacy -and $manifest.Status -ne 'Complete') { throw 'Incomplete backup manifest.' }
    if ($manifest.Results -isnot [array] -or $manifest.Results.Count -eq 0 -or
        $manifest.SourceCount -ne $manifest.Results.Count) { throw 'Incomplete backup source list.' }
    $contentVerified = -not $isLegacy
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($row in $manifest.Results) {
        if ($row.Success -isnot [bool] -or -not $row.Success) { throw "Unsuccessful source: $($row.Source)" }
        if ($isLegacy) {
            # Legacy manifests store absolute paths. Only map a direct child of the original run.
            if (-not $manifest.BackupFolder -or -not $row.Destination -or
                (Split-Path -Parent $row.Destination) -ne $manifest.BackupFolder) { throw 'Invalid legacy destination.' }
            $relative = Split-Path -Leaf $row.Destination
        }
        else { $relative = $row.RelativeDestination }
        if (-not $relative -or $relative -in @('.', '..') -or $relative -match '[:\\/]' -or -not $seen.Add($relative)) {
            throw 'Invalid or duplicate backup destination.'
        }
        $dest = Join-Path $run $relative
        if (-not (Test-Path -LiteralPath $dest -PathType Container)) { throw "Missing destination: $relative" }
        Assert-PlainDirectoryPath $dest
        if (-not $isLegacy) {
            $observed = Measure-BackupContents $dest
            if (-not $row.ContainsKey('TreeSha256')) { $contentVerified = $false }
            elseif ($row.TreeSha256 -ne $observed.Sha256) { throw "Backup contents disagree with the manifest: $relative" }
            if ($row.Status -ne 'Copied' -or $null -eq $row.FileCount -or $null -eq $row.SizeBytes -or
                $observed.Count -ne $row.FileCount -or $observed.Bytes -ne $row.SizeBytes) {
                throw "Backup contents disagree with the manifest: $relative"
            }
        }
    }
    if ($isLegacy) { Write-Host 'Legacy backup: recorded copy results and directory presence verified.' }
    elseif ($contentVerified) { Write-Host 'Content verified: copied paths and file SHA-256 digests match the manifest.' }
    else { Write-Host 'Present: recorded file counts and byte totals match; this manifest has no content digests.' }
    return $true
}

function Remove-OldBackups([string]$Path, [int]$RetentionDays) {
    $root = Get-BackupFullPath $Path
    Assert-PlainDirectoryPath $root
    $cutoff = [datetime]::UtcNow.AddDays(-$RetentionDays)
    foreach ($folder in Get-ChildItem -LiteralPath $root -Directory) {
        if ($folder.Name -notmatch '^Backup_\d{8}_\d{6}_(?<id>[a-f0-9]{32})$' -or
            ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
        $id = $Matches.id
        $manifestPath = Join-Path $folder.FullName 'backup-manifest.json'
        try {
            $manifestFile = Get-Item -LiteralPath $manifestPath
            if ($manifestFile.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
            if ($manifest.Tool -ne 'manage-windows-backup' -or $manifest.SchemaVersion -ne '2.0' -or
                $manifest.RunId -ne $id -or $manifest.BackupFolder -ne $folder.FullName -or $manifest.Status -ne 'Complete') { continue }
            $created = [datetimeoffset]::Parse($manifest.BackupDate, [cultureinfo]::InvariantCulture)
            if ($created.UtcDateTime -ge $cutoff) { continue }
            $ownedNames = @('backup-manifest.json','backup-results.csv')
            foreach ($row in $manifest.Results) {
                if ($row.RelativeDestination -notmatch '^source-\d{4,}$' -or -not $row.TreeSha256) { throw 'Unverified source directory' }
                $ownedNames += $row.RelativeDestination, ($row.RelativeDestination + '.log')
            }
            if (@(Get-ChildItem -LiteralPath $folder.FullName -Force | Where-Object { $_.Name -notin $ownedNames -or ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) }).Count) {
                throw 'Backup contains additional files'
            }
            $null = Test-BackupIntegrity $folder.FullName
        }
        catch { Write-Warning "Skipping unrecognised backup $($folder.Name)"; continue }
        if (-not $ApplyRetention) {
            Write-Host "Eligible for removal: $($folder.FullName)"
            continue
        }
        if ($folder.Parent.FullName -ne $root) { throw 'Retention target is outside the selected root.' }
        if ($PSCmdlet.ShouldProcess($folder.FullName, 'Delete expired SPS backup')) {
            Remove-Item -LiteralPath $folder.FullName -Recurse -Force -ErrorAction Stop
            Write-Host "Removed $($folder.FullName)"
        }
    }
}

if ($Action -in @('CreateBackup','ListBackups','VerifyBackup','DeleteOldBackups') -and -not $BackupPath) {
    throw "BackupPath is required for $Action."
}
if ($Action -eq 'RestoreBackup') { throw 'Automated restore is unsupported. Inspect the manifest to recover files into a separate directory.' }
if ($Action -eq 'CreateBackup' -and ($BackupType -ne 'Files' -or $IncludeSystemState)) { throw 'Only file backups are supported.' }
switch ($Action) {
    'CreateBackup' {
        if (-not $SourcePaths) { throw 'SourcePaths is required for file backup.' }
        if (-not $PSCmdlet.ShouldProcess($BackupPath, 'Create file backup')) { break }
        $result = New-FileBackup -Sources $SourcePaths -Destination $BackupPath
        Write-Host "Backup manifest: $(Join-Path $result.BackupFolder 'backup-manifest.json')"
        if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Join-Path $result.BackupFolder 'backup-results.csv' }
        if ($OutputCsv) {
            $csvDir = Split-Path -Parent $OutputCsv
            if ($csvDir) { [void][IO.Directory]::CreateDirectory((Get-BackupFullPath $csvDir)) }
            $result.Results | Export-Csv -LiteralPath $OutputCsv -NoTypeInformation
        }
        if ($result.Status -ne 'Complete') { throw "Incomplete backup: inspect $($result.BackupFolder)." }
    }
    'ListBackups' {
        $backups = @(Get-BackupList $BackupPath)
        $backups | Format-Table -AutoSize BackupName, Date, Age, SizeMB, SourceCount | Out-Host
        if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'manage-windows-backup/backup-results.csv' }
        if ($OutputCsv) {
            $csvDir = Split-Path -Parent $OutputCsv
            if ($csvDir) { [void][IO.Directory]::CreateDirectory((Get-BackupFullPath $csvDir)) }
            $backups | Export-Csv -LiteralPath $OutputCsv -NoTypeInformation
        }
    }
    'DeleteOldBackups' { Remove-OldBackups $BackupPath $RetentionDays }
    'VerifyBackup' { Test-BackupIntegrity $BackupPath }
	'GetStatus' {
		Write-Host '=== Windows Backup Status ===' -ForegroundColor Cyan

		# Check if Windows Server Backup is installed (Server OS only)
		try {
			$wsbFeature = Get-WindowsFeature -Name Windows-Server-Backup -ErrorAction Stop
			Write-Host "`nWindows Server Backup: $($wsbFeature.InstallState)" -ForegroundColor Yellow
		}
		catch {
			# Get-WindowsFeature Doesn't Exist on Client OS
			Write-Host "`nWindows Server Backup: Not Available (Windows Client OS)" -ForegroundColor Yellow
		}

		# Check File History status (Client OS)
		try {
			$fhConfig = Get-CimInstance -Namespace root\Microsoft\Windows\FileHistory -ClassName MSFT_FileHistoryConfig -ErrorAction SilentlyContinue
			if ($fhConfig) {
				Write-Host 'File History: Enabled' -ForegroundColor Yellow
				Write-Host "  Target: $($fhConfig.TargetUrl)" -ForegroundColor Cyan
			}
			else {
				Write-Host 'File History: Not Configured' -ForegroundColor Yellow
			}
		}
		catch {
			Write-Host 'File History: Unable to query status' -ForegroundColor Gray
		}
	}

	'ScheduleBackup' {
		Write-Host 'To schedule automatic backups, use the Windows Task Scheduler:' -ForegroundColor Cyan
		Write-Host "`nExample command to create scheduled backup task:" -ForegroundColor Yellow
		Write-Host 'schtasks /create /tn "Daily Backup" /tr "pwsh.exe -File C:\Scripts\windows\backup\manage-windows-backup.ps1 -Action CreateBackup -BackupPath E:\Backups -SourcePaths C:\Users,C:\Important" /sc daily /st 02:00 /ru SYSTEM' -ForegroundColor Gray
		Write-Host "`nOr use the manage-scheduled-tasks.ps1 script in the windows/tasks folder" -ForegroundColor Cyan
	}
}
