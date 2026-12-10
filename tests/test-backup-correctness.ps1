<#
.SYNOPSIS
    Check file backup creation, verification and retention using synthetic folders.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'File backup correctness'
$root = Join-Path ([IO.Path]::GetTempPath()) ('sps-backup-fixture-' + [guid]::NewGuid().ToString('N'))
$scriptPath = Join-Path $PSScriptRoot '../windows/backup/manage-windows-backup.ps1'
$backupRoot = Join-Path $root 'backups [local]'
$left = Join-Path $root 'one copy/Documents'
$right = Join-Path $root 'two copy/Documents'
$missing = Join-Path $root 'missing'
$bad = Join-Path $root 'failed'
$csv = Join-Path $root 'results.csv'
$oldOutput = $env:SPS_OUTPUT_ROOT
$env:SPS_OUTPUT_ROOT = Join-Path $root 'runtime'
$copyCalls = [Collections.Generic.List[string]]::new()

function robocopy.exe {
    $source, $dest, $rest = $args
    $copyCalls.Add($source)
    if (-not ([IO.Path]::GetFullPath($dest)).StartsWith($backupRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Fixture copy escaped its test root.'
    }
    if ($source -eq $bad) { $global:LASTEXITCODE = 8; return }
    [void][IO.Directory]::CreateDirectory($dest)
    foreach ($file in [IO.Directory]::GetFiles($source)) { [IO.File]::Copy($file, (Join-Path $dest (Split-Path -Leaf $file))) }
    $global:LASTEXITCODE = 1
}

function Assert-BackupThrows([scriptblock]$Action, [string]$Pattern) {
    $message = ''
    try { & $Action | Out-Null }
    catch { $message = $_.Exception.Message }
    Assert-SpsTest -Condition ($message -match $Pattern) -Message "Expected '$Pattern', received '$message'."
}

try {
    foreach ($path in @($left, $right, $bad)) { [void][IO.Directory]::CreateDirectory($path) }
    [IO.File]::WriteAllText((Join-Path $left 'first.txt'), 'first')
    [IO.File]::WriteAllText((Join-Path $right 'second.txt'), 'second')
    & $scriptPath -Action CreateBackup -SourcePaths $left,$right -BackupPath $backupRoot -OutputCsv $csv
    $run = @(Get-ChildItem -LiteralPath $backupRoot -Directory)[0]
    $manifestPath = Join-Path $run.FullName 'backup-manifest.json'
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    Assert-SpsEqual -Actual $manifest.Status -Expected Complete -Message 'Two source backup succeeded'
    Assert-SpsEqual -Actual $copyCalls.Count -Expected 2 -Message 'Exactly two fake copy operations occurred'
    Assert-SpsTest -Condition ($manifest.Results[0].Destination -ne $manifest.Results[1].Destination) -Message 'Duplicate source leaf names need distinct targets'
    Assert-SpsTest -Condition (Test-Path -LiteralPath (Join-Path $manifest.Results[0].Destination 'first.txt')) -Message 'First source retained'
    Assert-SpsTest -Condition (Test-Path -LiteralPath (Join-Path $manifest.Results[1].Destination 'second.txt')) -Message 'Second source retained'
    Assert-SpsTest -Condition (& $scriptPath -Action VerifyBackup -BackupPath $run.FullName) -Message 'Complete backup passes structural verification'

    & $scriptPath -Action CreateBackup -SourcePaths $left -BackupPath $backupRoot -OutputCsv $csv
    Assert-SpsEqual -Actual @(Get-ChildItem -LiteralPath $backupRoot -Directory).Count -Expected 2 -Message 'Repeat creates an isolated run'
    Assert-BackupThrows { & $scriptPath -Action CreateBackup -SourcePaths $left,$missing,$bad -BackupPath $backupRoot -OutputCsv $csv } 'Incomplete backup'
    $rows = @(Import-Csv -LiteralPath $csv)
    Assert-SpsEqual -Actual ($rows.Status -join ',') -Expected 'Copied,MissingSource,Failed' -Message 'Every requested source is recorded'
    Assert-SpsEqual -Actual $rows[2].ExitCode -Expected '8' -Message 'Robocopy error retained'
    $partialRun = Split-Path -Parent $rows[0].Destination
    Assert-BackupThrows { & $scriptPath -Action VerifyBackup -BackupPath $partialRun } 'Unsuccessful source|Incomplete backup'
    Assert-BackupThrows { & $scriptPath -Action CreateBackup -SourcePaths $left -BackupPath (Join-Path $left 'nested') -OutputCsv $csv } 'outside source'
    Assert-BackupThrows { & $scriptPath -Action RestoreBackup -BackupPath $run.FullName } 'unsupported'

    $tamperedFile = Join-Path $manifest.Results[0].Destination 'first.txt'
    $originalBytes = [IO.File]::ReadAllBytes($tamperedFile)
    $tampered = [byte[]]$originalBytes.Clone()
    $tampered[0] = $tampered[0] -bxor 1
    [IO.File]::WriteAllBytes($tamperedFile, $tampered)
    Assert-BackupThrows { & $scriptPath -Action VerifyBackup -BackupPath $run.FullName } 'contents disagree'
    [IO.File]::WriteAllBytes($tamperedFile, $originalBytes)
    $legacy = Join-Path $backupRoot 'Backup_20000101_010000'
    [void][IO.Directory]::CreateDirectory((Join-Path $legacy 'Documents'))
    $legacyManifest = @{ BackupFolder = 'D:\Former\Backup_20000101_010000'; SourceCount = 1
        Results = @(@{Source = 'C:\Original\Documents'; Destination = 'D:\Former\Backup_20000101_010000\Documents'; Success = $true}) }
    $legacyFile = Join-Path $legacy 'backup-manifest.json'
    $legacyManifest | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $legacyFile
    Assert-SpsTest -Condition (& $scriptPath -Action VerifyBackup -BackupPath $legacy) -Message 'Relocated legacy manifest checks local destination'
    $legacyManifest.Results = @()
    $legacyManifest | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $legacyFile
    Assert-BackupThrows { & $scriptPath -Action VerifyBackup -BackupPath $legacy } 'Incomplete backup'
    # Freeze the naming clock in two simultaneous runspaces to exercise same-second creation.
    $concurrentRoot = Join-Path $root 'concurrent runs'
    1..2 | ForEach-Object -Parallel {
        $manager = $using:scriptPath
        $sourceDir = $using:left
        $destinationRoot = $using:concurrentRoot
        function Get-Date { param($Format); return '20260101_010203' }
        function robocopy.exe {
            $dest = [IO.Path]::GetFullPath($args[1])
            if (-not $dest.StartsWith($destinationRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) { throw 'Unexpected copy path.' }
            [void][IO.Directory]::CreateDirectory($dest)
            foreach ($file in Get-ChildItem -LiteralPath $args[0] -File) { [IO.File]::Copy($file.FullName,(Join-Path $dest $file.Name)) }
            $global:LASTEXITCODE = 0
        }
        & $manager -Action CreateBackup -SourcePaths $sourceDir -BackupPath $destinationRoot
    } -ThrottleLimit 2
    $simultaneous = @(Get-ChildItem -LiteralPath $concurrentRoot -Directory)
    Assert-SpsEqual -Actual $simultaneous.Count -Expected 2 -Message 'Same-second concurrent runs have exclusive directories'
    foreach ($directory in $simultaneous) {
        Assert-SpsTest -Condition (Test-Path -LiteralPath (Join-Path $directory.FullName 'backup-results.csv')) -Message 'Concurrent default results stay with each run'
    }

    $manifest.BackupDate = [datetime]::UtcNow.AddDays(-40).ToString('o')
    $manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $manifestPath
    & $scriptPath -Action DeleteOldBackups -BackupPath $backupRoot -RetentionDays 30
    Assert-SpsTest -Condition $run.Exists -Message 'Retention previews by default'
    & $scriptPath -Action DeleteOldBackups -BackupPath $backupRoot -RetentionDays 30 -ApplyRetention -WhatIf
    Assert-SpsTest -Condition (Test-Path -LiteralPath $run.FullName) -Message 'WhatIf never removes eligible runs'
    Assert-BackupThrows { & $scriptPath -Action DeleteOldBackups -BackupPath $backupRoot -RetentionDays 0 -ApplyRetention } 'range|greater|less'
    & $scriptPath -Action DeleteOldBackups -BackupPath $backupRoot -RetentionDays 30 -ApplyRetention -Confirm:$false
    Assert-SpsTest -Condition (-not (Test-Path -LiteralPath $run.FullName)) -Message 'Explicit apply removes one owned, expired run'
    Assert-SpsTest -Condition (Test-Path -LiteralPath $legacy) -Message 'Legacy folder retained for manual review'
    Assert-SpsTest -Condition (Test-Path -LiteralPath $partialRun) -Message 'Incomplete backup retained'
}
catch {
    if (Test-Path -LiteralPath $csv) { Import-Csv -LiteralPath $csv | Format-List Status,Message | Out-Host }
    throw
}
finally {
    $env:SPS_OUTPUT_ROOT = $oldOutput
    $tempPath = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
    $ownedPath = [IO.Path]::GetFullPath($root)
    if ((Split-Path -Parent $ownedPath) -eq $tempPath.TrimEnd('\','/') -and
        (Split-Path -Leaf $ownedPath) -match '^sps-backup-fixture-[a-f0-9]{32}$' -and (Test-Path -LiteralPath $ownedPath)) {
        Remove-Item -LiteralPath $ownedPath -Recurse -Force
    }
}
if (-not (Complete-SpsTestSuite)) { exit 1 }
