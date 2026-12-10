# Linux Software Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Linux package hygiene scripts covering inventory, repo audits, upgrade planning, and cleanup execution.

## Saved software reviews

Run `invest-installed-programs.sh` and `audit-package-upgrades.sh` to capture inventory. Pass the resulting JSON files to the planner. Bash and Python 3 with its standard library are required for planning and execution.

```bash
bash ./linux/software/plan-software-cleanup.sh \
  --program-inventory-json linux-program-inventory.json --upgrades-json linux-package-upgrades.json \
  --output-plan-json cleanup-plan.json --output-plan-csv cleanup-plan.csv
bash ./linux/software/execute-software-cleanup.sh --plan-json cleanup-plan.json
```

The planner reads only those files. It emits versioned apt and dnf upgrade actions and Debian residual-configuration actions. A major-version change, unknown major version or residual purge requires an explicit action ID for execution. CSV and older JSON plans can be previewed. Use a newly generated schema 2 JSON plan to apply changes.

```bash
bash ./linux/software/execute-software-cleanup.sh --plan-json cleanup-plan.json \
  --action-ids LIN-ACT-1 --execute --confirm-token I_UNDERSTAND_THE_RISK
```

The companion JSON receipt records the outcome of each action and the overall run. A failed operation produces a nonzero process exit.


## Navigation

- [Linux Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Windows Toolkit Modules](../../windows/README.md)
