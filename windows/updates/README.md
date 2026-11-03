# Windows Updates Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Wrapper for Windows Update actions including scan, install, and reboot posture.

## Tools

| Tool                                   | Purpose                                                                | Key Parameters                                         | Inputs                               | Outputs                                 |
| -------------------------------------- | ---------------------------------------------------------------------- | ------------------------------------------------------ | ------------------------------------ | --------------------------------------- |
| Manage Windows Updates                 | Scan, list, install, or configure auto-reboots.                        | `Action`, `AutoReboot`, `UpdateType`, `OutputCsv`      | Windows Update service.              | Console progress plus optional CSV log. |
| Export Windows Update History Summary  | Build compact update-history posture summary artifacts.                | `MaxEntries`, `OutputJson`, `OutputCsv`                | Windows Update history API.          | JSON/CSV grouped summary.               |
| Export Windows Update Pending Summary  | Summarize currently pending updates by severity and mandatory posture. | `Criteria`, `OutputJson`, `OutputCsv`                  | Windows Update search API.           | JSON/CSV pending update summary.        |
| Export Windows Update Policy Posture   | Audit Windows Update policy registry posture.                          | `OutputJson`, `OutputCsv`                              | Windows Update policy registry keys. | JSON/CSV policy posture snapshot.       |
| Test Windows Update Service Posture    | Validate service state/startup posture for key update services.        | `OutputJson`, `OutputCsv`                              | Win32_Service state.                 | JSON/CSV readiness posture report.      |
| Compare Windows Update History         | Compare two history CSV snapshots for added/removed entries.           | `BaselineCsv`, `CurrentCsv`, `OutputJson`, `OutputCsv` | Two update-history CSV snapshots.    | JSON/CSV drift findings.                |
| Compare Windows Update Service Posture | Compare two service-posture CSV snapshots for drift.                   | `BaselineCsv`, `CurrentCsv`, `OutputJson`, `OutputCsv` | Two service-posture CSV snapshots.   | JSON/CSV service drift findings.        |

## Examples

### Install Available Updates
Scan and install updates while skipping auto reboot.

```powershell
pwsh ./windows/updates/manage-windows-updates.ps1 -Action Install -AutoReboot:$false -OutputCsv updates.csv
```

```
Found 5 updates, installing...
Installation complete. Reboot required: True
```

### Export History Summary
Create a compact summary for recent update-history posture.

```powershell
pwsh ./windows/updates/export-windows-update-history-summary.ps1 -MaxEntries 200
```

```
windows-update-history-summary.json — grouped result/operation counts
windows-update-history-summary.csv  — flattened summary rows
```

### Export Pending Update Summary
Summarize currently pending updates by severity and mandatory status.

```powershell
pwsh ./windows/updates/export-windows-update-pending-summary.ps1
```

```
windows-update-pending-summary.json — pending summary object
windows-update-pending-summary.csv  — grouped pending breakdown rows
```

### Export Policy Posture
Capture Windows Update policy posture from registry.

```powershell
pwsh ./windows/updates/export-windows-update-policy-posture.ps1
```

```
windows-update-policy-posture.json — policy posture object
windows-update-policy-posture.csv  — policy setting rows
```

### Validate Update Service Posture
Check update-critical service status and startup configuration.

```powershell
pwsh ./windows/updates/test-windows-update-service-posture.ps1
```

```
wuauserv  Running  Manual  Low
bits      Running  Manual  Low
```

### Compare History Snapshots
Identify added/removed history records between two captures.

```powershell
pwsh ./windows/updates/compare-windows-update-history.ps1 -BaselineCsv updates-day1.csv -CurrentCsv updates-day2.csv
```

```
windows-update-history-drift.json — drift summary and findings
windows-update-history-drift.csv  — flattened drift rows
```

### Compare Service Posture Snapshots
Detect service state/start-mode/risk drift between captures.

```powershell
pwsh ./windows/updates/compare-windows-update-service-posture.ps1 -BaselineCsv update-services-day1.csv -CurrentCsv update-services-day2.csv
```

```
windows-update-service-posture-drift.json — service drift summary and findings
windows-update-service-posture-drift.csv  — flattened service drift rows
```

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Linux Toolkit Modules](../../linux/README.md)
