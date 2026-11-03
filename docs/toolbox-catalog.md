# Toolbox Catalog

This catalog gives a category-level view of the major tool surfaces in the repository so people can find the right entry point without scanning the tree manually.

## Windows Core Operations

- `windows/tasks/run-windows-security-suite.ps1`: main bounded Windows collection entry point.
- `windows/tasks/generate-windows-security-report.ps1`: produces a readable summary over suite artifacts.
- `windows/tasks/export-windows-suite-manifest-summary.ps1`: compact status and duration summary over suite manifest output.
- `windows/tasks/export-scheduled-task-inventory.ps1`: scheduled-task posture snapshot with state and principal context.
- `windows/tasks/compare-scheduled-task-inventory.ps1`: drift comparison for scheduled-task inventory snapshots.
- `windows/tasks/test-task-runtime-dependencies.ps1`: validates runtime command/module prerequisites for task scripts.
- `windows/tasks/assert-task-baseline.ps1`: baseline-compliance assertions for scheduled-task posture drift.
- `windows/tasks/schedule-suite-runbook.ps1`: standardized weekly suite and daily triage runbook scheduler.
- `windows/tasks/export-task-execution-health.ps1`: scored task-execution health model for scheduled-task reliability.
- `windows/tasks/export-task-failure-timeline.ps1`: operational timeline of Task Scheduler warning/error events.
- `windows/tasks/plan-task-reliability-remediation.ps1`: prioritized remediation queue built from health and failure telemetry.
- `windows/utils/collect-incident-bundle.ps1`: collects a broader read-only handoff bundle for investigations.

## Windows Host and Persistence

- `windows/system/collect-host-facts.ps1`: compact host inventory and baseline facts.
- `windows/system/audit-startup-persistence.ps1`: Run keys, startup folders, services, and scheduled tasks.
- `windows/system/scan-recent-executables.ps1`: recent binaries and scripts in bounded writable paths.
- `windows/system/hunt-network-anomalies.ps1`: socket-to-process correlation for suspicious activity review.
- `windows/system/system-security-baseline.ps1`: compact host security baseline with firewall and service posture.
- `windows/system/audit-service-startup-posture.ps1`: startup mode and suspicious service executable path review.
- `windows/bluetooth/map-bluetooth-surface.ps1`: read-only Bluetooth graph inventory from PnP/CIM data.
- `windows/bluetooth/export-bluetooth-posture-summary.ps1`: compact Bluetooth posture breakdown for reporting.
- `windows/bluetooth/compare-bluetooth-surface-reports.ps1`: drift detection across Bluetooth inventory snapshots.
- `windows/bluetooth/test-bluetooth-surface-report-integrity.ps1`: schema and graph-integrity validation for Bluetooth artifacts.
- `windows/bluetooth/reset-bluetooth-adapter.ps1`: elevated physical-adapter disable/reenable troubleshooting with `-WhatIf` preview.
- `windows/peripherals/get-peripheral-diagnostics.ps1`: read-only PnP, driver, service, and event correlation for keyboards, mice, HID, USB, Bluetooth, and other peripherals.
- `windows/peripherals/repair-peripheral-device.ps1`: exact-target reset/enable, hardware rescan, and HID-service recovery protected by `WhatIf`, confirmation, elevation, and input-device safeguards.

## Windows Network and Firewall

- `windows/network/test-dns.ps1`: quick DNS reachability check.
- `windows/network/audit-dns-client.ps1`: resolver configuration and suffix posture.
- `windows/network/snapshot-socket-exposure.ps1`: TCP and UDP exposure inventory.
- `windows/firewall/audit-firewall-profile.ps1`: profile settings and logging posture.
- `windows/firewall/manage-windows-firewall.ps1`: change-oriented firewall management.

## Windows Software and Service Posture

- `windows/software/invest-installed-programs.ps1`: uninstall-entry and installed-program review.
- `windows/software/audit-package-upgrades.ps1`: upgrade candidate audit.
- `windows/software/audit-package-sources.ps1`: package source and package-manager posture.
- `windows/software/plan-software-cleanup.ps1`: review-oriented cleanup and upgrade plan.
- `windows/updates/manage-windows-updates.ps1`: update scan, list, download, install, and settings/history review.
- `windows/updates/export-windows-update-history-summary.ps1`: compact update-history posture summary for reporting.
- `windows/updates/export-windows-update-pending-summary.ps1`: grouped snapshot of pending updates by severity and mandatory posture.
- `windows/updates/export-windows-update-policy-posture.ps1`: policy registry posture snapshot for Windows Update configuration governance.
- `windows/updates/test-windows-update-service-posture.ps1`: key update-service readiness and startup posture validation.
- `windows/updates/compare-windows-update-history.ps1`: drift comparison between update-history CSV snapshots.
- `windows/updates/compare-windows-update-service-posture.ps1`: drift comparison between service-posture CSV snapshots.
- `windows/services/manage-windows-services.ps1`: service management operations.
- `windows/services/monitor-critical-services.ps1`: critical-service health view.
- `windows/backup/manage-windows-backup.ps1`: backup creation, verification, retention, and scheduling guidance.
- `windows/backup/export-backup-inventory.ps1`: backup estate inventory with manifest coverage and size metadata.
- `windows/backup/test-backup-storage-readiness.ps1`: destination-drive readiness and free-space threshold validation.
- `windows/backup/compare-backup-manifests.ps1`: source-level drift comparison between backup manifests.
- `windows/hardening/audit-filesystem-permissions.ps1`: ACL and writable-path posture sampling.
- `windows/hardening/audit-privilege-assignment-posture.ps1`: local admin and local-account privilege posture.
- `windows/hardening/audit-remote-management-exposure.ps1`: RDP/SSH/WinRM service and listener exposure review.

## Linux Core Operations

- `linux/tasks/run-linux-quick-triage.sh`: fast bounded Linux triage path.
- `linux/tasks/run-linux-security-suite.sh`: broader Linux collection flow.
- `linux/tasks/generate-linux-security-report.sh`: Linux suite report generation.
- `linux/forensics/collect-incident-bundle.sh`: Linux investigation bundle.

## Linux System, Detection, and Hardening

- `linux/system/system-security-baseline.sh`: baseline system posture.
- `linux/system/audit-systemd-units.sh`: service and unit review.
- `linux/detection/process-ioc-scan.sh`: process IOC sweep.
- `linux/detection/scan-recent-executables.sh`: recent executable and script review.
- `linux/detection/hunt-network-anomalies.sh`: socket and process anomaly hunting.
- `linux/hardening/audit-ssh-exposure.sh`: SSH exposure review.
- `linux/hardening/audit-filesystem-permissions.sh`: permission posture review.
- `linux/hardening/audit-sudoers-posture.sh`: sudo posture audit.

## Linux Networking and Recon

- `linux/network/network-triage.sh`: quick Linux network posture view.
- `linux/network/snapshot-socket-exposure.sh`: socket exposure snapshot.
- `linux/network/audit-dns-resolver.sh`: resolver posture review.
- `linux/recon/authorized-surface-map.sh`: tightly scoped authorized recon.

## Delivery and Documentation

- `docs/cross-platform-toolbox.md`: shared Windows and Linux navigation.
- `docs/windows-security-toolkit.md`: Windows-focused guide.
- `docs/linux-security-toolkit.md`: Linux-focused guide.
- `docs/toolbox-documentation-portal.md`: documentation architecture and strategy.
- `docs/github-pages-deployment.md`: static publishing guidance.
