# Windows Events Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Event log monitoring and logon failure auditing to support threat hunting and incident response.

## Tools

| Tool                 | Purpose                                                      | Key Parameters                                                                                | Inputs               | Outputs                     |
| -------------------- | ------------------------------------------------------------ | --------------------------------------------------------------------------------------------- | -------------------- | --------------------------- |
| Audit Logon Failures | Pull recent failed logons for brute-force and misuse review. | `LookbackHours`, `MaxEvents`, `DetailLimit`, `OutputJson`, `OutputCsv`                        | Security event logs. | JSON/CSV failed logon list. |
| Monitor Event Logs   | Tail or filter event logs and optionally alert on matches.   | `Action`, `LogName`, `EventIds`, `Level`, `Duration`, `Keywords`, `AlertOnMatch`, `OutputCsv` | Windows Event Logs.  | Live console + CSV export.  |

## Examples

### Audit Logon Failures
Review the last 24 hours of failed logons with a CSV export.

```powershell
pwsh ./windows/events/audit-logon-failures.ps1 -LookbackHours 24 -MaxEvents 200 -OutputCsv logon-failures.csv
```

```
TimeCreated,Account,IpAddress,LogonType,Status
2024-10-15T09:00:22Z,LAB\\alice,192.168.1.50,3,0xC000006D
```

### Monitor Event Logs
Watch the System log for service crashes for 10 minutes.

```powershell
pwsh ./windows/events/monitor-event-logs.ps1 -Action Tail -LogName System -EventIds 7031 -Duration 600 -OutputCsv system-events.csv
```

```
Detected: Service Control Manager (7031) - Service XYZ terminated unexpectedly.
```

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Linux Toolkit Modules](../../linux/README.md)
