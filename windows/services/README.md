# Windows Services Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Service management helpers for inventory, control, and high-availability monitoring.

## Tools

| Tool                      | Purpose                                        | Key Parameters                                                                         | Inputs                           | Outputs                                   |
| ------------------------- | ---------------------------------------------- | -------------------------------------------------------------------------------------- | -------------------------------- | ----------------------------------------- |
| Manage Windows Services   | List, start/stop, enable, or disable services. | `Action`, `ServiceName`, `ComputerName`, `OutputCsv`                                   | Windows Service Control Manager. | CSV service status.                       |
| Monitor Critical Services | Watch key services with restart attempts.      | `ServiceNames`, `CheckIntervalSeconds`, `AutoRestart`, `LogFile`, `MaxRestartAttempts` | Target services on host.         | Console/log updates about service health. |

## Examples

### List Services
Export all services with their status.

```powershell
pwsh ./windows/services/manage-windows-services.ps1 -Action List -OutputCsv services.csv
```

```
ServiceName,Status,StartType
Spooler,Running,Automatic
```

### Monitor Critical Services
Restart if required while logging to disk.

```powershell
pwsh ./windows/services/monitor-critical-services.ps1 -ServiceNames Spooler,WinDefend -CheckIntervalSeconds 30 -AutoRestart -LogFile critical-services.log
```

```
[10:00:05] Spooler running
[10:00:35] WinDefend restarted after stop event
```

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Linux Toolkit Modules](../../linux/README.md)
