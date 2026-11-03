# Windows Performance Module

Performance sampling, evidence analysis, guarded operations, and a live dashboard.

## Tools

| Tool | Purpose | Key Parameters | Outputs |
| --- | --- | --- | --- |
| Monitor Performance Dashboard | Live multi-metric dashboard with optional webhook alerts. | `IntervalSeconds`, `DurationSeconds`, thresholds, `OutputCsv` | CSV metrics. |
| Collect Performance Evidence | Bounded system and per-process time-series collection. | `IntervalSeconds`, `DurationSeconds`, `TopProcessCount`, `OutputDirectory` | Versioned JSON plus system/process CSV. |
| New Performance Operation Plan | Transparent threshold analysis and ranked action planning. | `EvidenceJson`, `IncludeStopCandidates`, `OutputDirectory` | JSON, CSV, and Markdown plan. |
| Invoke Performance Operation | Identity-validated preview or execution of one allowlisted operation. | `PlanJson`, `ActionId`, `ConfirmationToken`, `AllowStopProcess`, `WhatIf` | Structured result JSON. |
| Compare Performance Evidence | Metric-level before/after verification. | `BaselineJson`, `CurrentJson`, `OutputDirectory` | JSON and CSV comparison. |

## Evidence To Operation Workflow

```powershell
pwsh ./windows/performance/collect-performance-evidence.ps1 -DurationSeconds 180 -IntervalSeconds 3
pwsh ./windows/performance/new-performance-operation-plan.ps1
pwsh ./windows/performance/invoke-performance-operation.ps1 -ActionId PERF-ACT-002 -WhatIf
pwsh ./windows/performance/compare-performance-evidence.ps1 -BaselineJson before.json -CurrentJson after.json
```

See [Windows Performance Investigation Workflow](../../docs/windows-performance-investigation.md)
for the method, safety boundaries, execution gates, and verification loop.

## Live Dashboard

```powershell
pwsh ./windows/performance/monitor-performance-dashboard.ps1 -IntervalSeconds 5 -DurationSeconds 180
```

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
