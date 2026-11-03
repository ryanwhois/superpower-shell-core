# Windows Security Toolkit

The Windows toolkit is organized around read-only inventory, posture assessment, bounded triage, and structured reporting. Separately named `manage-*`, `schedule-*`, `execute-*`, and troubleshooting commands make state-changing intent visible. Use the SPS CLI for discovery and read the command help before execution.

## Primary Entry Points

| Purpose | Command |
| --- | --- |
| Fast bounded triage | `windows/tasks/run-windows-quick-triage.ps1` |
| Broader security suite | `windows/tasks/run-windows-security-suite.ps1` |
| Human-readable suite report | `windows/tasks/generate-windows-security-report.ps1` |
| Suite status and duration summary | `windows/tasks/export-windows-suite-manifest-summary.ps1` |
| Investigation handoff bundle | `windows/utils/collect-incident-bundle.ps1` |
| Failed-logon review | `windows/events/audit-logon-failures.ps1` |

Run the primary flows from the repository root:

```powershell
pwsh ./windows/tasks/run-windows-quick-triage.ps1 `
    -OutputDirectory ./output/run-windows-quick-triage

pwsh ./windows/tasks/run-windows-security-suite.ps1 `
    -OutputDirectory ./output/run-windows-security-suite
```

## Host and Persistence

The `windows/system/` module covers host facts, startup persistence, recent executable review, socket-to-process anomaly review, baseline posture, installed software, service startup, process trees, and CPU/memory monitoring.

Start with:

- `collect-host-facts.ps1`
- `system-security-baseline.ps1`
- `audit-startup-persistence.ps1`
- `audit-service-startup-posture.ps1`
- `scan-recent-executables.ps1`
- `hunt-network-anomalies.ps1`

## Scheduled Tasks and Reliability

The `windows/tasks/` module combines suite orchestration with scheduled-task inventory, drift detection, dependency validation, baseline assertions, execution-health scoring, failure timelines, scheduling, and remediation planning.

Inventory and reporting commands are review-oriented. `manage-scheduled-tasks.ps1` and `schedule-suite-runbook.ps1` register or change tasks and require deliberate parameter and privilege review.

## Network and Firewall

The `windows/network/` and `windows/firewall/` modules cover:

- DNS resolution and client posture.
- HTTP endpoint, VPN connectivity, and passive PHP-usage tests.
- Socket exposure and bounded port scanning.
- Route tracing, bandwidth observation, and network adapters.
- Firewall profile audit and explicit firewall management.

Representative entry points are `test-dns.ps1`, `test-website-php-usage.ps1`, `audit-dns-client.ps1`, `snapshot-socket-exposure.ps1`, `audit-firewall-profile.ps1`, and `manage-windows-firewall.ps1`.

Use `test-website-php-usage.ps1` only for sites you are authorised to assess. It requests only supplied URLs and reports observable PHP indicators; `NotObserved` does not prove PHP is absent. Use `audit-firewall-profile.ps1` for posture review; reserve `manage-windows-firewall.ps1` for approved changes.

## Software, Cleanup, and Updates

| Module | Read-Oriented Flow | Guarded Change Flow |
| --- | --- | --- |
| `windows/software/` | Installed-program, package-source, and upgrade audits; cleanup planning. | `execute-software-cleanup.ps1` with explicit actions and confirmation. |
| `windows/sysclean/` | Temp, recycle-bin, large-file, duplicate, old-file, shortcut, and AppData review. | Review each tool’s help; cleanup must be explicit. |
| `windows/updates/` | History, pending updates, policy, service posture, and comparisons. | `manage-windows-updates.ps1` for approved update operations. |

Package-source posture is provided by `audit-package-sources.ps1`.

See [Software and Package Parity](./software-package-parity.md) for the cross-platform planning model.

## Backup and Recovery

The `windows/backup/` module provides storage-readiness checks, backup creation and retention, inventory, manifest comparison, and verification. Validate the destination before creating a backup, keep recovery copies independent of the source host, and test restoration rather than assuming archive creation proves recoverability.

Key commands are:

- `test-backup-storage-readiness.ps1`
- `manage-windows-backup.ps1`
- `export-backup-inventory.ps1`
- `compare-backup-manifests.ps1`

## Windows-Specific Administration

The broader Windows surface also includes:

- `windows/cloud/` for AWS, Azure, and GCP inventory and posture adapters.
- `windows/peripherals/` for read-only PnP/driver/event diagnostics and exact-target, previewable peripheral repair actions.
- `windows/bluetooth/` for read-only surface mapping, reporting, comparison, integrity validation, and an explicitly named adapter reset.
- `windows/defender/` for Windows Defender status and approved management actions.
- `windows/registry/` for registry review and guarded management.
- `windows/services/` for monitoring and explicit service management.
- `windows/events/` for event-log monitoring and failed-logon review.
- `windows/performance/` for the performance dashboard.

These areas do not imply cross-platform parity; they represent native Windows capabilities.

## Hardening, Purple Validation, and Authorized Recon

The `windows/hardening/` module provides `audit-filesystem-permissions.ps1`, `audit-privilege-assignment-posture.ps1`, and `audit-remote-management-exposure.ps1`. The `windows/recon/` module provides explicit-target `authorized-surface-map.ps1`, `authorized-http-fingerprint.ps1`, `authorized-dns-enum.ps1`, and `authorized-tls-review.ps1` commands.

Purple and recon commands require written authorization, explicit scope, and impact monitoring. They are not general discovery shortcuts.

## Suggested Workflow

1. Run quick triage or the broader suite.
2. Review the generated report and manifest before drilling into individual artifacts.
3. Use host, persistence, network, software, update, backup, and event modules to answer a specific finding.
4. Private validation tools are described in the [private tools boundary](./private-tools.md) and are not included in core.
5. Use recon only for explicit authorized targets.
6. Use management or troubleshooting commands only after reviewing `sps help <command>`, backups, elevation, and rollback.
7. Store outputs under `output/` and treat them as sensitive host data.

## References

- [Windows Integration](./windows-integration.md)
- [Cross-Platform Toolbox](./cross-platform-toolbox.md)
- [Toolbox Catalog](./toolbox-catalog.md)
- [Windows module index](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/README.md)
- [SPS CLI reference](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cli/README.md)
