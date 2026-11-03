# Windows Registry Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

One-stop registry helper for creating, querying, backing up, and monitoring keys.

## Tools

| Tool                    | Purpose                                                 | Key Parameters                                                                                            | Inputs                    | Outputs                                 |
| ----------------------- | ------------------------------------------------------- | --------------------------------------------------------------------------------------------------------- | ------------------------- | --------------------------------------- |
| Manage Windows Registry | Create/update keys, search values, or monitor activity. | `Action`, `KeyPath`, `ValueName`, `ValueData`, `BackupPath`, `SearchTerm`, `MonitorDuration`, `OutputCsv` | Windows Registry hive(s). | CSV operation log and optional backups. |

## Examples

### Backup Registry Key
Save a registry path before edits.

```powershell
pwsh ./windows/registry/manage-windows-registry.ps1 -Action Backup -KeyPath 'HKLM:\\Software\\Contoso' -BackupPath registry-backup.reg
```

```
Backup saved: registry-backup.reg
```

### Monitor Registry Key
Watch a sensitive key for 5 minutes.

```powershell
pwsh ./windows/registry/manage-windows-registry.ps1 -Action Monitor -KeyPath 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Run' -MonitorDuration 300 -OutputCsv registry-watch.csv
```

```
Timestamp,Action,Key,Value,Data
2024-10-15T10:05:00Z,SetValue,...,Updater,Updater.exe
```

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Linux Toolkit Modules](../../linux/README.md)
