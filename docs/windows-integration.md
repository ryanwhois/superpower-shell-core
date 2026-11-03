# Windows Integration

Superpower Shell exposes the Windows toolkit through three supported entry paths: the installed `sps` command, the extracted shared-runtime standalone EXE distribution, and direct PowerShell script execution from a repository checkout. Prefer SPS for discovery, standalone EXEs for portable no-install use, and direct paths for development or automation that deliberately pins a repository revision.

## Requirements

- Windows 10, Windows 11, or a supported Windows Server release.
- PowerShell 7 or later (`pwsh`).
- Appropriate authorization for the target host, tenant, network, and data.
- Elevation only for commands whose help or operation requires it.

Individual integrations may require native Windows components or provider tooling. Run `sps help <command>` and inspect the relevant module README before execution.

## Install the SPS CLI

From the repository root:

```powershell
pwsh ./windows/cli/install-sps.ps1 -PlanOnly
pwsh ./windows/cli/install-sps.ps1
```

The default is a current-user installation. Use `-Scope AllUsers` only from an elevated session when a machine-wide module is actually required. Use `-Force` only when deliberately replacing an existing installed version.

Verify the installed command in a new PowerShell session:

```powershell
sps doctor
sps status
sps categories
```

## Discover and Run Commands

```powershell
# Browse or search without changing host state.
sps list network
sps search firewall
sps help test-dns

# Run a command after reviewing its help.
sps test-dns
```

Use a category-qualified name if two commands ever share a name. SPS validates command discovery and forwards supported named, switch, array, Boolean, common, and positional parameters to the underlying script.

## Direct Repository Entry Points

The primary bounded collection flows are:

```powershell
pwsh ./windows/tasks/run-windows-quick-triage.ps1 `
    -OutputDirectory ./output/run-windows-quick-triage

pwsh ./windows/tasks/run-windows-security-suite.ps1 `
    -OutputDirectory ./output/run-windows-security-suite

pwsh ./windows/tasks/generate-windows-security-report.ps1 `
    -InputDirectory ./output/run-windows-security-suite
```

Generated artifacts belong under `output/`. Treat them as potentially sensitive host data and do not commit them.

## Capability Areas

| Area | Directory | Typical Use |
| --- | --- | --- |
| Host and system posture | `windows/system/` | Host facts, startup persistence, services, processes, and baseline checks. |
| Network and firewall | `windows/network/`, `windows/firewall/` | DNS, endpoints, sockets, VPN, bandwidth, routes, ports, and firewall posture. |
| Software and cleanup | `windows/software/`, `windows/sysclean/` | Package sources, upgrades, installed software, and review-first cleanup. |
| Updates | `windows/updates/` | Update history, policy, pending state, service posture, and guarded management. |
| Backup | `windows/backup/` | Storage readiness, backup management, inventory, and manifest comparison. |
| Tasks and events | `windows/tasks/`, `windows/events/` | Suite orchestration, scheduled-task reliability, and event-log review. |
| Security controls | `windows/defender/`, `windows/hardening/` | Defender operations and posture audits. |
| Authorized recon | `windows/recon/` | Explicit-target DNS, HTTP, TLS, and bounded surface review. |
| Cloud inventory | `windows/cloud/` | AWS, Azure, and GCP inventory and posture adapters. |
| Peripheral and local configuration | `windows/peripherals/`, `windows/bluetooth/`, `windows/registry/`, `windows/services/` | Read-only posture plus explicitly named, previewable troubleshooting or management commands. |

Use the [Windows Security Toolkit](./windows-security-toolkit.md) for curated security entry points and the [Windows module index](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/README.md) for complete per-category references.

## Task Scheduler

Review the command contract before scheduling anything:

```powershell
sps help manage-scheduled-tasks
sps help test-task-runtime-dependencies
sps help schedule-suite-runbook
```

Scheduled automation should use absolute script and output paths, PowerShell 7, a deliberate service account, least privilege, and a visible artifact-retention policy. Validate runtime dependencies before registration and inspect the resulting task definition after registration.

## PowerToys and Terminal

The installed SPS command can be launched from Windows Terminal, PowerToys Run, or PowerToys Command Palette. Keep state-changing commands in a visible terminal so prompts, output, and elevation remain reviewable. See [PowerToys Integration](./powertoys-integration.md).

## Uninstall

Preview removal first:

```powershell
sps uninstall --what-if
```

Then use interactive confirmation, or `--yes` in controlled automation. `--keep-toolkit` removes the installed module while retaining an installer-managed toolkit payload. SPS preserves an external repository or toolkit root that the installer does not own.

## Safety and Troubleshooting

- Start with read-only inventory, audit, plan, or `-WhatIf` modes.
- Do not assume every Windows command requires elevation; use least privilege.
- Do not bypass execution policy as a routine installation method.
- Do not install undeclared PowerShell modules merely because an example fails; check the command help and module README for an explicit dependency contract.
- Use `sps doctor` for module, toolkit-root, catalog, release-status, and elevation diagnostics.
- Treat WinUI 3 as a separate, self-contained application surface; installing or uninstalling SPS does not manage the UI.

For authorization and data-handling requirements, read [Responsible Use and Safety](./responsible-use.md).
