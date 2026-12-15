# Windows System Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Host investigation and health scripts focused on Windows machines. The tools collect inventory, watch for anomalies, and emit CSV/JSON artifacts that plug into the broader reporting pipeline.

## Tools

| Tool                        | Purpose                                           | Key Parameters                                                                       | Inputs                                               | Outputs                              |
| --------------------------- | ------------------------------------------------- | ------------------------------------------------------------------------------------ | ---------------------------------------------------- | ------------------------------------ |
| Audit Installed Software    | Export a fast inventory of installed software.    | `OutputCsv`                                                                          | Local registry and WMI inventory.                    | CSV inventory of installed software. |
| Audit Startup Persistence   | List recent startup items for persistence review. | `DaysBack`, `OutputJson`, `OutputCsv`                                                | Startup folders, registry run keys, scheduled tasks. | JSON and CSV persistence findings.   |
| Collect Host Facts          | Capture compact host profile for later merging.   | `OutputJson`, `OutputCsv`                                                            | System metadata (OS, hardware, network).             | JSON and CSV fact bundles.           |
| Detect Suspicious Processes | Flag common suspicious process traits.            | `OutputCsv`                                                                          | Active processes.                                    | CSV of suspicious processes.         |
| Get System Info             | Summarize OS, CPU, memory, and disk quickly.      | `OutputCsv`                                                                          | Local OS and hardware info.                          | CSV and console summary.             |
| Hunt Network Anomalies      | Highlight odd network listeners and connections.  | `MaxResults`, `OutputJson`, `OutputCsv`                                              | Netstat outputs and process links.                   | JSON and CSV anomalies.              |
| Monitor CPU and Memory      | Sample CPU/RAM over time with thresholds.         | `IntervalSeconds`, `DurationSeconds`, `CpuThreshold`, `MemoryThreshold`, `OutputCsv` | Live performance counters.                           | CSV time-series metrics.             |
| Monitor Process Tree        | Watch a process tree over an interval.            | `ProcessName`, `IntervalSeconds`, `OutputCsv`                                        | Running processes and children.                      | CSV process tree snapshots.          |
| Scan Recent Executables     | Find recently written executables.                | `DaysBack`, `MaxResults`, `OutputJson`, `OutputCsv`                                  | File system timestamps.                              | JSON and CSV of recent binaries.     |

## Examples

### Gather System Info
Quick inventory of the host’s OS and hardware footprint.

```powershell
pwsh ./windows/system/get-system-info.ps1 -OutputCsv system-info.csv
```

```
ComputerName : WINHOST01
OS           : Microsoft Windows 11 Pro
CPU          : Intel(R) Core(TM) i7-8650U CPU @ 1.90GHz
MemoryGB     : 16
DiskGB       : 475
```

### Monitor CPU and Memory
Sample resource usage for one minute with a CSV trace.

```powershell
pwsh ./windows/system/monitor-cpu-memory.ps1 -IntervalSeconds 5 -DurationSeconds 60 -OutputCsv cpu-mem.csv
```

```
Timestamp,CPUPercent,MemoryPercent
2024-10-15T10:00:00Z,12.5,43.1
2024-10-15T10:00:05Z,18.2,44.0
```

### Scan Recent Executables
Surface newly dropped executables from the last day.

```powershell
pwsh ./windows/system/scan-recent-executables.ps1 -DaysBack 1 -MaxResults 50 -OutputCsv recent-exes.csv
```

```
Path,FirstSeenUtc,ProcessOwner
C:\Users\Public\Downloads\tool.exe,2024-10-15T08:12:00Z,alice
```

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Linux Toolkit Modules](../../linux/README.md)

## System Security Baseline

Run `sps system-security-baseline` to export JSON and CSV findings. Firewall rows use the effective ActiveStore policy. WinRM is informational because its expected state depends on remote management requirements. Defender protection reports the operating mode, antivirus status and real-time protection separately from the service state. A skipped check indicates unavailable evidence. A passive Defender result requires checking the active antivirus provider separately.
