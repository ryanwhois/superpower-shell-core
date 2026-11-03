# Software and Package Investigation Parity

This runbook adds cross-platform tooling for software inventory, stale entry detection, upgrade risk reporting, planning, and guarded execution.

## Goals

- Assess what is installed on Windows and Linux hosts.
- Report stale program records and duplicate entries.
- Plan cleanup and package upgrades with explicit risk labels.
- Execute approved actions only behind safety guardrails.

## Windows Workflow

1. Inventory and stale Add/Remove Programs analysis:

```powershell
pwsh ./windows/software/invest-installed-programs.ps1 -OutputJson windows-program-inventory.json -OutputCsv windows-program-inventory.csv
```

2. Winget upgrade and major-version risk audit:

```powershell
pwsh ./windows/software/audit-package-upgrades.ps1 -OutputJson windows-package-upgrades.json -OutputCsv windows-package-upgrades.csv
```

3. Build an action plan:

```powershell
pwsh ./windows/software/plan-software-cleanup.ps1 -ProgramInventoryJson windows-program-inventory.json -PackageAuditJson windows-package-upgrades.json -OutputPlanJson windows-software-cleanup-plan.json -OutputPlanCsv windows-software-cleanup-plan.csv
```

4. Simulate execution:

```powershell
pwsh ./windows/software/execute-software-cleanup.ps1 -PlanJson windows-software-cleanup-plan.json
```

5. Execute approved actions only:

```powershell
pwsh ./windows/software/execute-software-cleanup.ps1 -PlanJson windows-software-cleanup-plan.json -ActionIds WIN-ACT-2,WIN-ACT-5 -Execute -ConfirmToken I_UNDERSTAND_THE_RISK
```

For registry cleanup actions, include `-AllowRegistryChanges` after manual review.

## Linux Workflow

1. Inventory installed software/packages:

```bash
bash ./linux/software/invest-installed-programs.sh --output-json linux-program-inventory.json --output-csv linux-program-inventory.csv
```

2. Audit available package upgrades:

```bash
bash ./linux/software/audit-package-upgrades.sh --output-json linux-package-upgrades.json --output-csv linux-package-upgrades.csv
```

3. Build cleanup/upgrade plan:

```bash
bash ./linux/software/plan-software-cleanup.sh --output-plan-json linux-software-cleanup-plan.json --output-plan-csv linux-software-cleanup-plan.csv
```

4. Simulate execution:

```bash
bash ./linux/software/execute-software-cleanup.sh --plan-csv linux-software-cleanup-plan.csv
```

5. Execute approved actions only:

```bash
bash ./linux/software/execute-software-cleanup.sh --plan-csv linux-software-cleanup-plan.csv --action-ids LIN-ACT-1,LIN-ACT-4 --execute --confirm-token I_UNDERSTAND_THE_RISK
```

## Risk Model

- `Low`: routine patch/minor upgrades or residual config cleanup.
- `Medium`: potential major version changes; stage in non-prod first.
- `High`: registry-level or similarly intrusive cleanup actions.

## Guardrails

- Execution defaults to dry-run/simulated mode.
- Destructive actions require explicit confirmation token.
- Review-required actions are skipped during automatic execution.
- Every run writes machine-readable JSON outputs for audit trail.
