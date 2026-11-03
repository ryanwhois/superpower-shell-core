# Windows Backup Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Single-entry backup orchestrator that handles file backups, retention, and optional system state captures.

## Tools

| Tool                          | Purpose                                                                         | Key Parameters                                                                                          | Inputs                            | Outputs                              |
| ----------------------------- | ------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------- | --------------------------------- | ------------------------------------ |
| Manage Windows Backup         | Create, verify, list, or clean backups with retention.                          | `Action`, `BackupPath`, `SourcePaths`, `BackupType`, `RetentionDays`, `IncludeSystemState`, `OutputCsv` | Source paths on disk.             | Backup folders and optional CSV log. |
| Export Backup Inventory       | Export structured inventory of backup folders and manifest coverage.            | `BackupPath`, `OutputJson`, `OutputCsv`                                                                 | Backup root folder and manifests. | JSON/CSV inventory artifacts.        |
| Test Backup Storage Readiness | Validate destination drive capacity and readiness threshold before backup runs. | `BackupPath`, `MinimumFreeSpaceGB`, `OutputJson`, `OutputCsv`                                           | Backup target path.               | JSON/CSV readiness verdict.          |
| Compare Backup Manifests      | Compare two backup manifests to detect source-level drift between runs.         | `BackupPath`, `NewerBackupName`, `OlderBackupName`, `OutputJson`, `OutputCsv`                           | Two backup-manifest.json files.   | JSON/CSV drift comparison report.    |

## Examples

### Create File Backup
Backup user folders with 14-day retention.

```powershell
pwsh ./windows/backup/manage-windows-backup.ps1 -Action CreateBackup -BackupPath \"E:\\Backups\" -SourcePaths \"C:\\Users\\Alice\",\"C:\\Projects\" -RetentionDays 14
```

```
Backup created: E:\Backups\2024-10-15
Retention applied: keeping last 14 days
```

### Export Backup Inventory
Generate inventory artifacts for the backup repository.

```powershell
pwsh ./windows/backup/export-backup-inventory.ps1 -BackupPath "E:\Backups"
```

```
Backup inventory exported to ...windows-backup-inventory.json and ...windows-backup-inventory.csv
```

### Test Backup Storage Readiness
Check destination free space against the minimum threshold.

```powershell
pwsh ./windows/backup/test-backup-storage-readiness.ps1 -BackupPath "E:\Backups" -MinimumFreeSpaceGB 50
```

```
Status: Ready
RecommendedAction: Proceed
```

### Compare Backup Manifests
Compare the two most recent backup manifests.

```powershell
pwsh ./windows/backup/compare-backup-manifests.ps1 -BackupPath "E:\Backups"
```

```
DriftCount: 1
Backup manifest comparison exported to ...windows-backup-manifest-comparison.json and ...windows-backup-manifest-comparison.csv
```

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Linux Toolkit Modules](../../linux/README.md)
