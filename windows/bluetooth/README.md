# Windows Bluetooth Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Bluetooth inventory and adapter troubleshooting for Windows hosts. Builds a graph-oriented report of adapters, radios, protocol services, classic and BLE devices, driver metadata, and posture findings from Windows PnP and CIM data. The reset tool is the only command in this folder that changes device state.

## Tools

| Tool                                    | Purpose                                                            | Key Parameters                                                                         | Inputs                                  | Outputs                                        |
| --------------------------------------- | ------------------------------------------------------------------ | -------------------------------------------------------------------------------------- | --------------------------------------- | ---------------------------------------------- |
| Map Bluetooth Surface                   | Build a read-only Bluetooth device inventory.                      | `OutputJson`, `OutputCsv`, `IncludeAllStatuses`, `IncludeDeviceProperties`, `PassThru` | Windows PnP and CIM data.               | JSON graph report and flattened CSV inventory. |
| Export Bluetooth Posture Summary        | Build compact reporting artifacts from a Bluetooth surface report. | `ReportJson`, `OutputJson`, `OutputCsv`                                                | map-bluetooth-surface JSON output.      | JSON/CSV posture summary breakdown.            |
| Compare Bluetooth Surface Reports       | Compare two Bluetooth surface reports for drift.                   | `BaselineJson`, `CurrentJson`, `OutputJson`, `OutputCsv`                               | Two map-bluetooth-surface JSON reports. | JSON/CSV drift findings.                       |
| Test Bluetooth Surface Report Integrity | Validate Bluetooth report schema and graph integrity.              | `ReportJson`, `OutputJson`, `OutputCsv`                                                | map-bluetooth-surface JSON report.      | JSON/CSV integrity check results.              |
| Reset Bluetooth Adapter                 | Disable and reenable a physical Bluetooth adapter.                 | `InstanceId`, `Name`, `DelaySeconds`, `WhatIf`, `PassThru`                             | Local Windows PnP adapter state.        | Console status and optional result objects.    |

## Examples

### Quick Bluetooth Inventory
Run a default surface map and export results to JSON and CSV.

```powershell
pwsh ./windows/bluetooth/map-bluetooth-surface.ps1
```

The collector prints progress while reading device metadata, drivers and properties. Its final summary gives node, edge and finding counts plus the JSON and CSV paths. In the desktop workbench, a two-minute deadline stops a stalled inventory with exit code `124`. A direct PowerShell run can continue beyond that deadline.

### Full Inventory with Device Properties
Include non-OK devices and verbose PnP properties.

```powershell
pwsh ./windows/bluetooth/map-bluetooth-surface.ps1 -IncludeAllStatuses -IncludeDeviceProperties -OutputJson bluetooth.json -OutputCsv bluetooth.csv
```

```
bluetooth.json — full graph-oriented report
bluetooth.csv  — flattened node inventory
```

### Export Posture Summary
Create compact summary artifacts from a previously captured report.

```powershell
pwsh ./windows/bluetooth/export-bluetooth-posture-summary.ps1 -ReportJson bluetooth.json
```

```
windows-bluetooth-posture-summary.json — summary and risk posture
windows-bluetooth-posture-summary.csv  — grouped breakdown rows
```

### Compare Two Surface Reports
Detect added, removed, and status-changed Bluetooth nodes.

```powershell
pwsh ./windows/bluetooth/compare-bluetooth-surface-reports.ps1 -BaselineJson bluetooth-day1.json -CurrentJson bluetooth-day2.json
```

```
windows-bluetooth-surface-drift.json — drift summary and findings
windows-bluetooth-surface-drift.csv  — flattened drift rows
```

### Validate Surface Report Integrity
Check node/edge consistency and required schema sections.

```powershell
pwsh ./windows/bluetooth/test-bluetooth-surface-report-integrity.ps1 -ReportJson bluetooth.json
```

```
windows-bluetooth-surface-integrity.json — check outcomes
windows-bluetooth-surface-integrity.csv  — flattened checks
```

### Reset a Bluetooth Adapter
Preview the automatically discovered physical adapters without changing state.

```powershell
pwsh ./windows/bluetooth/reset-bluetooth-adapter.ps1 -WhatIf
```

Run the reset from an elevated PowerShell session. A high-impact confirmation is
shown unless it is explicitly suppressed.

```powershell
pwsh ./windows/bluetooth/reset-bluetooth-adapter.ps1 -Name '*Intel*' -Confirm:$false
```

Bluetooth keyboards, mice, audio devices, and other connected peripherals will
briefly disconnect. When more than one physical adapter matches, each is reset;
use `-Name` or `-InstanceId` to narrow the selection.

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Linux Toolkit Modules](../../linux/README.md)
