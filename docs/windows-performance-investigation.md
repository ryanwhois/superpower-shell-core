# Windows Performance Investigation Workflow

This workflow turns a Task Manager observation into repeatable evidence, a
ranked operation plan, a guarded intervention, and a verification sample. It is
designed for Windows 11 and PowerShell 7+.

## Why A Screenshot Is Not A Diagnosis

A point-in-time screenshot establishes symptoms but not causality. CPU values
may be transient, cumulative process CPU time is not current utilization, and
high physical-memory use is not automatically harmful when memory is available
for reclamation. Diagnose sustained pressure and correlate it with process
behavior before changing the system.

For the example motivating this workflow, CPU is moderate while memory is the
stronger lead: physical-memory use is approximately 73–82%, committed memory is
28.8/38.3 GB, and the paged and non-paged pools are each above 1 GB. Those values
justify a sampled memory/process investigation, not immediate termination.

## Investigation Model

```mermaid
flowchart TD
    Trigger["Observed Slowdown"] --> Baseline["Collect Idle Baseline"]
    Baseline --> Workload["Collect Problem Workload"]
    Workload --> Classify["Classify System Pressure"]
    Classify --> Correlate["Correlate Process Evidence"]
    Correlate --> Plan["Generate Operation Plan"]
    Plan --> Preview["Preview One Action"]
    Preview --> Apply["Apply With Explicit Intent"]
    Apply --> Verify["Repeat Comparable Sample"]
    Verify -->|No Improvement| Correlate
```

## Method

1. Record context: power mode, foreground workload, recent resume/update, and
   whether the slowdown is interactive, compile-related, I/O-related, or idle.
2. Collect an idle baseline for two minutes after the system has settled.
3. Reproduce the problematic workload and collect a second two-to-five-minute
   window with the same sampling interval.
4. Classify the limiting resource from sustained values: CPU saturation,
   physical/committed-memory pressure and paging, disk active time plus queueing,
   or no host-level bottleneck.
5. Rank process evidence using normalized CPU deltas, working/private memory,
   memory growth, handle growth, responsiveness, executable path, and company.
6. Generate the operation plan. Treat thresholds as triage rules, not proof of
   fault. Inspect the process purpose and application state.
7. Preview exactly one executable action by `ActionId`.
8. Apply only when the expected impact and rollback are understood.
9. Repeat the workload sample and compare. Keep an intervention only when a
   comparable verification window improves the relevant metric or user symptom.

## Follow-Up Routing

| Evidence | Next Toolkit Step | Purpose |
| --- | --- | --- |
| Many persistent background processes | `sps audit-startup-persistence` | Correlate processes with Run keys, startup folders, services, and scheduled tasks. |
| Service-hosted or boot-time offender | `sps audit-service-startup-posture` | Review startup mode, account, and executable path before changing a service. |
| Unknown path, publisher, or process behavior | `sps detect-suspicious-processes` | Perform a separate security-oriented signature and process review. |
| Network activity associated with an offender | `sps hunt-network-anomalies` | Correlate sockets with process identity and exposure. |
| Unused software or duplicate installations | `sps invest-installed-programs` then `sps plan-software-cleanup` | Produce a reviewable software cleanup plan. |
| Host-level pressure without a clear process | `sps system-health-check` and Windows Performance Recorder | Broaden the health check, then collect ETW evidence where required. |

## Commands

```powershell
sps collect-performance-evidence -DurationSeconds 180 -IntervalSeconds 3 -TopProcessCount 20
sps new-performance-operation-plan

# Optional: include high-risk termination candidates.
sps new-performance-operation-plan -IncludeStopCandidates

# Preview and apply one structured action.
sps invoke-performance-operation -ActionId PERF-ACT-002 -WhatIf
sps invoke-performance-operation -ActionId PERF-ACT-002 -ConfirmationToken APPLY_PERFORMANCE_OPERATION

# Termination requires an additional explicit opt-in.
sps invoke-performance-operation -ActionId PERF-ACT-004 `
    -ConfirmationToken APPLY_PERFORMANCE_OPERATION -AllowStopProcess

# Compare like-for-like evidence after the intervention.
sps compare-performance-evidence `
    -BaselineJson ./output/before/performance-evidence.json `
    -CurrentJson ./output/after/performance-evidence.json
```

## Safety Boundaries

- Collection and planning are read-only.
- The executor accepts only fixed operation types and never evaluates command
  text from JSON.
- PID, name, start time, and executable path are revalidated to prevent acting
  on a reused PID or changed process instance.
- Windows-critical and security process names are blocked.
- `ShouldProcess` supports `-WhatIf` and confirmation.
- Stop candidates are absent by default and require two explicit execution gates.
- Normal application shutdown is preferred because forced termination can lose
  work or corrupt application state.

## Escalation

If the sampled process data does not explain sustained pressure, move to Windows
Performance Recorder/Analyzer for CPU stacks, storage latency, hard faults, DPC/
ISR activity, GPU scheduling, and thermal/power throttling. This workflow is
intended to identify the next justified investigation, not replace ETW profiling.
