# Windows Tasks Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Task automation for running the Windows security suite, generating reports, and orchestrating scheduled jobs.

## Tools

| Tool                                  | Purpose                                                                       | Key Parameters                                                                                                                                  | Inputs                                              | Outputs                                               |
| ------------------------------------- | ----------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------- | ----------------------------------------------------- |
| Generate Windows Security Report      | Convert suite outputs into Markdown/JSON/CSV reports.                         | `InputDirectory`, `OutputMarkdown`, `OutputJson`, `OutputCsv`                                                                                   | Directory containing suite artifacts.               | Markdown, JSON, and CSV reports.                      |
| Manage Scheduled Tasks                | Create/list/run/remove scheduled tasks for scripts.                           | `Action`, `TaskName`, `ScriptPath`, `Trigger`, `Time`, `DaysOfWeek`, `RunAsUser`, `RunElevated`, `OutputCsv`                                    | Task Scheduler on the host.                         | CSV task status/results.                              |
| Export Scheduled Task Inventory       | Export scheduled-task state and principal posture snapshots.                  | `TaskNamePattern`, `IncludeDisabled`, `OutputJson`, `OutputCsv`                                                                                 | Task Scheduler task metadata.                       | JSON/CSV inventory snapshot.                          |
| Compare Scheduled Task Inventory      | Compare baseline/current task inventory snapshots for drift.                  | `BaselineCsv`, `CurrentCsv`, `OutputJson`, `OutputCsv`                                                                                          | Two task inventory CSV snapshots.                   | JSON/CSV drift findings.                              |
| Export Windows Suite Manifest Summary | Summarize suite manifest status and duration hotspots.                        | `SuiteJson`, `OutputJson`, `OutputCsv`                                                                                                          | windows-security-suite manifest JSON.               | JSON/CSV suite summary.                               |
| Test Task Runtime Dependencies        | Validate scheduled-task runtime dependencies before relying on automation.    | `TaskNamePattern`, `IncludeDisabled`, `OutputJson`, `OutputCsv`                                                                                 | Task Scheduler task actions and host runtime paths. | JSON/CSV dependency readiness findings.               |
| Assert Task Baseline                  | Enforce scheduled-task posture against a baseline inventory snapshot.         | `BaselineJson`, `FailOnExtraTasks`, `OutputJson`, `OutputCsv`                                                                                   | Baseline JSON and live scheduled-task state.        | JSON/CSV compliance violations (non-zero on failure). |
| Schedule Suite Runbook                | Create or update standardized weekly suite and daily triage scheduled tasks.  | `TaskPrefix`, `SuiteOutputDirectory`, `WeeklyDay`, `WeeklyTime`, `DailyTime`, `RunAsUser`, `RunElevated`, `PlanOnly`, `OutputJson`, `OutputCsv` | Local task scripts and Task Scheduler.              | JSON/CSV runbook plan or registration results.        |
| Export Task Execution Health          | Score scheduled-task reliability posture with issue-aware health metrics.     | `TaskNamePattern`, `IncludeDisabled`, `StaleRunDays`, `OutputJson`, `OutputCsv`                                                                 | Task Scheduler state and runtime metadata.          | JSON/CSV health posture findings.                     |
| Export Task Failure Timeline          | Extract warning/error Task Scheduler events into a triage timeline.           | `DaysBack`, `TaskNamePattern`, `MaxEvents`, `OutputJson`, `OutputCsv`                                                                           | Task Scheduler Operational event log.               | JSON/CSV failure timeline findings.                   |
| Plan Task Reliability Remediation     | Correlate health and timeline artifacts into prioritized remediation actions. | `HealthJson`, `FailureTimelineJson`, `OutputJson`, `OutputCsv`                                                                                  | Health and timeline JSON outputs.                   | JSON/CSV prioritized remediation plan.                |
| Run Windows Quick Triage              | Run a compact core-only triage sweep.                                         | `OutputDirectory`, `DaysBack`, `MaxItems`, `OutputJson`, `OutputCsv`                          | Live host telemetry.                                | Triage output directory and JSON/CSV summaries.       |
| Run Windows Security Suite            | Execute the bundled security checks end-to-end.                               | `OutputDirectory`, `ReportMarkdown`, `LookbackHours`, `MaxLogonEvents`, `MaxItems`, `DaysBack`, `DnsHosts`, `NoReport`, `SkipIncidentBundle`    | Local system telemetry and network checks.          | Directory of suite outputs plus optional report.      |

## Examples

### Run Windows Security Suite
Execute the full suite and store results in a dated folder.

```powershell
pwsh ./windows/tasks/run-windows-security-suite.ps1 -OutputDirectory reports/windows-suite -ReportMarkdown suite-report.md
```

```
Writing suite outputs to reports/windows-suite
Security report saved: suite-report.md
```

### Run Windows Quick Triage
Run a fast triage pass using core host, network, and persistence checks. Private validation is invoked separately.

```powershell
pwsh ./windows/tasks/run-windows-quick-triage.ps1 -OutputDirectory reports/windows-quick-triage -DaysBack 2 -MaxItems 120
```

```
Windows quick triage completed with artifacts in reports/windows-quick-triage
```

### Generate Windows Security Report
Turn a prior suite run into Markdown and CSV summaries.

```powershell
pwsh ./windows/tasks/generate-windows-security-report.ps1 -InputDirectory reports/windows-suite -OutputMarkdown windows-report.md -OutputCsv windows-report.csv
```

```
Report sections: system, network, software, timeline
Artifacts: windows-report.md, windows-report.csv
```

### Manage Scheduled Tasks
Create a scheduled run of the suite every Sunday at 2 AM.

```powershell
pwsh ./windows/tasks/manage-scheduled-tasks.ps1 -Action Create -TaskName WeeklySecuritySuite -ScriptPath \"$(Resolve-Path ./windows/tasks/run-windows-security-suite.ps1)\" -Trigger Weekly -DaysOfWeek Sunday -Time 2am -RunElevated
```

```
Task 'WeeklySecuritySuite' created and ready.
```

### Export Scheduled Task Inventory
Capture a machine-readable snapshot of current task posture.

```powershell
pwsh ./windows/tasks/export-scheduled-task-inventory.ps1 -TaskNamePattern "*" -IncludeDisabled
```

```
windows-scheduled-task-inventory.json — task posture object
windows-scheduled-task-inventory.csv  — flattened task rows
```

### Compare Scheduled Task Inventory
Detect added/removed tasks and state/principal drift.

```powershell
pwsh ./windows/tasks/compare-scheduled-task-inventory.ps1 -BaselineCsv tasks-day1.csv -CurrentCsv tasks-day2.csv
```

```
windows-scheduled-task-inventory-drift.json — drift summary and findings
windows-scheduled-task-inventory-drift.csv  — flattened drift rows
```

### Export Windows Suite Manifest Summary
Create compact status and duration summaries from suite output.

```powershell
pwsh ./windows/tasks/export-windows-suite-manifest-summary.ps1 -SuiteJson output/run-windows-security-suite/windows-security-suite.json
```

```
windows-suite-manifest-summary.json — status and duration insights
windows-suite-manifest-summary.csv  — grouped summary rows
```

### Test Task Runtime Dependencies
Validate prerequisites for task scripts before creating schedules.

```powershell
pwsh ./windows/tasks/test-task-runtime-dependencies.ps1 -TaskNamePattern "Sps*" -IncludeDisabled
```

```
windows-task-runtime-dependencies.json — dependency check findings
windows-task-runtime-dependencies.csv  — flattened dependency rows
```

### Assert Task Baseline
Fail fast when scheduled-task posture drifts from an approved baseline.

```powershell
pwsh ./windows/tasks/assert-task-baseline.ps1 -BaselineJson baseline/windows-scheduled-task-inventory.json -FailOnExtraTasks
```

```
windows-task-baseline-assertion.json — violation summary and details
windows-task-baseline-assertion.csv  — flattened violation rows
```

### Schedule Suite Runbook
Plan or register a standardized weekly suite + daily triage runbook.

```powershell
pwsh ./windows/tasks/schedule-suite-runbook.ps1 -TaskPrefix "SuperpowerShellWindowsSecurity" -PlanOnly
```

```
windows-suite-runbook-plan.json — planned or applied schedule definitions
windows-suite-runbook-plan.csv  — flattened task registration status
```

### Export Task Execution Health
Generate per-task health scores and reliability posture.

```powershell
pwsh ./windows/tasks/export-task-execution-health.ps1 -TaskNamePattern "Sps*" -StaleRunDays 7
```

```
windows-task-execution-health.json — scored task posture with issue tags
windows-task-execution-health.csv  — flattened health findings
```

### Export Task Failure Timeline
Capture recent warning/error Task Scheduler events for triage.

```powershell
pwsh ./windows/tasks/export-task-failure-timeline.ps1 -DaysBack 3 -TaskNamePattern "Sps*" -MaxEvents 300
```

```
windows-task-failure-timeline.json — timeline and risk summary
windows-task-failure-timeline.csv  — flattened timeline rows
```

### Plan Task Reliability Remediation
Create a prioritized remediation queue from health and event timelines.

```powershell
pwsh ./windows/tasks/plan-task-reliability-remediation.ps1
```

```
windows-task-reliability-remediation-plan.json — prioritized plan output
windows-task-reliability-remediation-plan.csv  — flattened plan rows
```

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Linux Toolkit Modules](../../linux/README.md)
