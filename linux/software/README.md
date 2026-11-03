# Linux Software Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Linux package hygiene scripts covering inventory, repo audits, upgrade planning, and cleanup execution.

## Tools

| Tool                      | Purpose                                             | Key Parameters                                                                                                             | Inputs                         | Outputs                             |
| ------------------------- | --------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------- | ------------------------------ | ----------------------------------- |
| Audit Package Upgrades    | List available upgrades from package manager.       | `--updates`, `--upgradable`, `--columns`, `--qf`, `--output-json`, `--output-csv`                                          | apt/dpkg package state.        | JSON/CSV upgrade candidates.        |
| Audit Third-Party Repos   | Identify non-default repositories and keys.         | `--output-json`, `--output-csv`                                                                                            | apt sources and keys.          | JSON/CSV repo posture.              |
| Execute Software Cleanup  | Apply cleanup actions from a plan.                  | `--plan-csv`, `--action-ids`, `--execute`, `--confirm-token`                                                               | Cleanup plan CSV.              | Console results of applied actions. |
| Invest Installed Programs | Export installed package inventory.                 | `--columns`, `--qf`, `--output-json`, `--output-csv`                                                                       | apt/dpkg inventory.            | JSON/CSV package list.              |
| Plan Software Cleanup     | Build cleanup plan from inventory and upgrade data. | `--program-inventory-json`, `--upgrades-json`, `--only-upgrade`, `--upgradable`, `--output-plan-json`, `--output-plan-csv` | Inventory and upgrade outputs. | JSON/CSV cleanup plan.              |
| Snapshot Package State    | Snapshot package lists and optional audit detail.   | `--output-json`, `--output-csv`, `--audit`, `--help`                                                                       | Package manager state.         | JSON/CSV snapshot.                  |

## Examples

### Inventory Installed Packages
Export the current package set for later comparison.

```bash
bash ./linux/software/invest-installed-programs.sh --output-json linux-program-inventory.json --output-csv linux-program-inventory.csv
```

```
Package,Version,Architecture,Status
curl,8.5.0-1,amd64,install ok installed
```

### Plan Software Cleanup
Combine inventory and upgrade data into a plan.

```bash
bash ./linux/software/plan-software-cleanup.sh --program-inventory-json linux-program-inventory.json --upgrades-json linux-package-upgrades.json --output-plan-csv cleanup-plan.csv
```

```
ActionId,Package,Action,Reason
42,old-agent,Remove,Unsupported and unused
```

### Execute Cleanup Plan
Apply selected cleanup actions with confirmation.

```bash
bash ./linux/software/execute-software-cleanup.sh --plan-csv cleanup-plan.csv --action-ids 42 --execute --confirm-token I_UNDERSTAND_THE_RISK
```

```
Completed actions: 1
Skipped actions: 0
```

## Navigation

- [Linux Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Windows Toolkit Modules](../../windows/README.md)
