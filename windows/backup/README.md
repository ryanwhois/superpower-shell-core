# Windows Backup Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

## File backups

Run these commands from a PowerShell 7 session. Supply directories for the sources and a backup root outside those directories. Each run creates an exclusive folder named `Backup_YYYYMMDD_HHMMSS_<run-id>`. Each requested source has its own numbered destination, so two sources named Documents remain distinct. The file copy uses Robocopy with junction exclusion.

```powershell
.\windows\backup\manage-windows-backup.ps1 -Action CreateBackup -BackupPath 'E:\Backups' -SourcePaths 'C:\Projects','D:\Projects'
.\windows\backup\manage-windows-backup.ps1 -Action ListBackups -BackupPath 'E:\Backups'
```

The manifest and per-source CSV record successful copies, missing sources and failures. The command writes the manifest before reporting an incomplete run as an error. Open the manifest to find the original source for each numbered directory. Use `-OutputCsv` to select an alternate CSV location.

To check a run, pass its directory to `-Action VerifyBackup`. Schema 2 verification checks the recorded source outcomes and verifies the file counts, byte totals and SHA-256 digest of relative paths and file contents for each destination. Creation compares that digest with the source. Earlier schema 2 manifests without digests support structural verification. Legacy manifests support checking the recorded copy outcomes and the presence of the source folders, including after moving a backup. Automated restore, system images and system state capture are unsupported. To recover individual files, identify the source in the manifest and copy files into a separate recovery directory.

## Retention

Preview expired backups with a positive retention period. Apply the same selection explicitly to delete. Only complete schema 2 backups whose manifest identifies the run and its original directory are eligible. Older formats and interrupted runs remain available for manual review.

```powershell
.\windows\backup\manage-windows-backup.ps1 -Action DeleteOldBackups -BackupPath 'E:\Backups' -RetentionDays 30
.\windows\backup\manage-windows-backup.ps1 -Action DeleteOldBackups -BackupPath 'E:\Backups' -RetentionDays 30 -ApplyRetention -WhatIf
```

## Inventory, readiness and comparisons

| Command | Question |
| --- | --- |
| `export-backup-inventory.ps1 -BackupPath E:\Backups` | Which backup directories and manifests are present? |
| `test-backup-storage-readiness.ps1 -BackupPath E:\Backups -MinimumFreeSpaceGB 50` | Does the destination meet the free-space threshold? |
| `compare-backup-manifests.ps1 -BackupPath E:\Backups` | Which recorded source outcomes changed between the latest two runs? |


## Navigation

- [Windows Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Linux Toolkit Modules](../../linux/README.md)
