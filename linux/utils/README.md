# Linux Utils Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Shared utilities and helpers used across Linux scripts, including prerequisite checks and host fact collection.

## Tools

| Tool               | Purpose                                         | Key Parameters                               | Inputs                                   | Outputs                 |
| ------------------ | ----------------------------------------------- | -------------------------------------------- | ---------------------------------------- | ----------------------- |
| Check Tool Prereqs | Verify required tools are present.              | `--require`, `--output-json`, `--output-csv` | Local binaries.                          | JSON/CSV prereq status. |
| Collect Host Facts | Gather host metadata for merging into reports.  | `--static`, `--output-json`, `--output-csv`  | System metadata (OS, hardware, network). | JSON/CSV fact bundle.   |
| Common Library     | Shared Bash helpers for logging and formatting. | *(n/a)*                                      | Sourced by other scripts.                | Reusable functions.     |

## Examples

### Check Tool Prereqs
Confirm dependencies before running the suite.

```bash
bash ./linux/utils/check-tool-prereqs.sh --require pwsh,nmap,jq --output-csv prereqs.csv
```

```
tool,status,details
pwsh,ok,7.4.0
nmap,missing,please install
```

### Collect Host Facts
Export host facts for later reporting.

```bash
bash ./linux/utils/collect-host-facts.sh --static --output-json linux-host-facts.json
```

```
{"hostname":"lin-host","os":"Ubuntu 22.04","kernel":"6.5.0","ip_addresses":["10.0.0.15"]}
```

## Navigation

- [Linux Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Windows Toolkit Modules](../../windows/README.md)
