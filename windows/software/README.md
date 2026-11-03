# Windows Software Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Software posture workflows for Windows: inventory programs, audit upgrade readiness, and plan cleanup actions with CSV/JSON artifacts.

## Tools

| Tool                      | Purpose                                                 | Key Parameters                                                                | Inputs                                       | Outputs                             |
| ------------------------- | ------------------------------------------------------- | ----------------------------------------------------------------------------- | -------------------------------------------- | ----------------------------------- |
| Audit Package Sources     | Snapshot package feeds (WinGet/Chocolatey) for review.  | `OutputJson`, `OutputCsv`                                                     | Package manager metadata.                    | JSON/CSV package source list.       |
| Audit Package Upgrades    | Identify available upgrades across installed software.  | `OutputJson`, `OutputCsv`                                                     | Installed software inventory.                | JSON/CSV upgrade candidates.        |
| Execute Software Cleanup  | Apply cleanup actions from a generated plan.            | `PlanJson`, `ActionIds`, `Execute`, `ConfirmToken`, `AllowRegistryChanges`    | Cleanup plan file.                           | Console status and applied actions. |
| Invest Installed Programs | Collect a normalized inventory of installed programs.   | `IncludeWmi`, `OutputJson`, `OutputCsv`                                       | Registry and WMI program data.               | JSON/CSV inventory.                 |
| Plan Software Cleanup     | Build a cleanup plan from inventory plus upgrade audit. | `ProgramInventoryJson`, `PackageAuditJson`, `OutputPlanJson`, `OutputPlanCsv` | Program inventory and upgrade audit outputs. | JSON/CSV cleanup plan.              |

## Examples

### Inventory Installed Programs
Capture a normalized view of installed software for later audits.

```powershell
pwsh ./windows/software/invest-installed-programs.ps1 -OutputJson windows-program-inventory.json -OutputCsv windows-program-inventory.csv
```

```
Name,Version,Publisher,InstallDate
7-Zip 22.01,22.01,7-Zip,2024-01-15
Microsoft Visual Studio Code,1.84.2,Microsoft Corporation,2024-03-02
```

### Plan Software Cleanup
Combine inventory and upgrade checks into an actionable plan.

```powershell
pwsh ./windows/software/plan-software-cleanup.ps1 -ProgramInventoryJson windows-program-inventory.json -PackageAuditJson windows-package-upgrades.json -OutputPlanCsv cleanup-plan.csv
```

```
ActionId,Program,Action,Reason
101,OldAgent,Uninstall,Unsupported version and unused
```

### Execute Cleanup Plan
Apply selected cleanup steps with confirmation.

```powershell
pwsh ./windows/software/execute-software-cleanup.ps1 -PlanJson cleanup-plan.json -ActionIds 101,205 -Execute -ConfirmToken I_UNDERSTAND_THE_RISK
```

```
Applied actions: 2
Skipped actions: 0
```

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Linux Toolkit Modules](../../linux/README.md)
