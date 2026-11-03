# Linux System Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

System-level posture checks for scheduled activity, systemd units, and baseline configuration.

## Tools

| Tool                     | Purpose                                           | Key Parameters                                                                               | Inputs                                  | Outputs                           |
| ------------------------ | ------------------------------------------------- | -------------------------------------------------------------------------------------------- | --------------------------------------- | --------------------------------- |
| Audit Scheduled Activity | Export cron, timers, and at jobs.                 | `--all`, `--output-json`, `--output-csv`, `--no-legend`                                      | Cron tables, systemd timers.            | JSON/CSV scheduled activity list. |
| Audit Systemd Units      | Summarize unit status with optional filtering.    | `--type`, `--failed`, `--max-units`, `--all`, `--output-json`, `--output-csv`, `--no-legend` | systemd unit status.                    | JSON/CSV unit inventory.          |
| System Security Baseline | Run baseline checks for common misconfigurations. | `--state`, `--output-json`, `--output-csv`                                                   | System configuration and service state. | JSON/CSV baseline results.        |

## Examples

### Audit Systemd Units
List failed and running units with CSV export.

```bash
bash ./linux/system/audit-systemd-units.sh --failed --output-csv systemd-units.csv
```

```
Unit,Load,Active,Sub,Description
apache2.service,loaded,failed,failed,The Apache HTTP Server
```

### Audit Scheduled Activity
Capture cron and timer jobs without legends.

```bash
bash ./linux/system/audit-scheduled-activity.sh --all --no-legend --output-json scheduled.json
```

```
{"type":"cron","user":"root","schedule":"0 2 * * *","command":"/usr/local/bin/backup.sh"}
```

### System Security Baseline
Run the baseline checks and export to CSV.

```bash
bash ./linux/system/system-security-baseline.sh --output-csv baseline.csv
```

```
Check,Status,Details
FirewallEnabled,pass,ufw active
AutoUpdates,fail,unattended-upgrades disabled
```

## Navigation

- [Linux Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Windows Toolkit Modules](../../windows/README.md)
