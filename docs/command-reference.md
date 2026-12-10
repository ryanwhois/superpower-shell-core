# Windows command reference

Generated from public command metadata. Select a command to inspect its implementation and comment-based help.

## backup

- [compare-backup-manifests](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/backup/compare-backup-manifests.ps1) — Compare two backup manifests to identify source-level drift.
- [export-backup-inventory](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/backup/export-backup-inventory.ps1) — Export a structured inventory of backup folders and manifests.
- [manage-windows-backup](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/backup/manage-windows-backup.ps1) — Create, inspect, verify and retain Windows file backups.
- [test-backup-storage-readiness](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/backup/test-backup-storage-readiness.ps1) — Validate backup destination storage readiness before running backups.

## bluetooth

- [compare-bluetooth-surface-reports](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/bluetooth/compare-bluetooth-surface-reports.ps1) — Compare two Bluetooth surface reports for drift.
- [export-bluetooth-posture-summary](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/bluetooth/export-bluetooth-posture-summary.ps1) — Export a posture summary from a Bluetooth surface report.
- [map-bluetooth-surface](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/bluetooth/map-bluetooth-surface.ps1) — Map the local Windows Bluetooth device surface.
- [reset-bluetooth-adapter](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/bluetooth/reset-bluetooth-adapter.ps1) — Reset one or more Windows Bluetooth adapters.
- [test-bluetooth-surface-report-integrity](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/bluetooth/test-bluetooth-surface-report-integrity.ps1) — Validate integrity of a Bluetooth surface report artifact.

## cloud

- [aws-ec2-inventory](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cloud/aws-ec2-inventory.ps1) — Inventory AWS EC2 instances and their properties.
- [aws-iam-user-audit](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cloud/aws-iam-user-audit.ps1) — Audit AWS IAM users for MFA and last activity.
- [aws-s3-bucket-audit](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cloud/aws-s3-bucket-audit.ps1) — Audit AWS S3 buckets for public access and encryption.
- [azure-ad-user-audit](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cloud/azure-ad-user-audit.ps1) — Audit Azure AD users for MFA and last login.
- [azure-resource-inventory](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cloud/azure-resource-inventory.ps1) — Inventory Azure resources in a subscription or resource group.
- [azure-storage-inventory](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cloud/azure-storage-inventory.ps1) — Inventory Azure Storage accounts and containers.
- [azure-vm-inventory](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cloud/azure-vm-inventory.ps1) — Inventory Azure VMs and their properties.
- [cloud-backup-status](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cloud/cloud-backup-status.ps1) — Check backup status for resources across Azure, AWS, and GCP.
- [cloud-cost-summary](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cloud/cloud-cost-summary.ps1) — Summarize cloud costs for Azure, AWS, and GCP.
- [cloud-dns-inventory](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cloud/cloud-dns-inventory.ps1) — Inventory DNS zones and records across Azure, AWS, and GCP.
- [cloud-inventory-quickstart](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cloud/cloud-inventory-quickstart.ps1) — Export selected provider inventories into a new run directory.
- [cloud-inventory-suite](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cloud/cloud-inventory-suite.ps1) — Export selected provider inventories into a new run directory.
- [cloud-logs-export](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cloud/cloud-logs-export.ps1) — Export logs from Azure, AWS, and GCP to CSV.
- [cloud-security-group-audit](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cloud/cloud-security-group-audit.ps1) — Audit security groups/firewall rules across Azure, AWS, and GCP.
- [cloud-tag-audit](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cloud/cloud-tag-audit.ps1) — Audit resource tags/labels across Azure, AWS, and GCP.
- [cloud-vulnerability-scan](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cloud/cloud-vulnerability-scan.ps1) — Scan cloud resources for vulnerabilities using native tools.
- [gcp-iam-user-audit](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cloud/gcp-iam-user-audit.ps1) — Audit GCP IAM users and their roles.
- [gcp-list-vms](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cloud/gcp-list-vms.ps1) — List Google Cloud VMs in a project.
- [gcp-storage-bucket-audit](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cloud/gcp-storage-bucket-audit.ps1) — Audit GCP storage buckets for public access and encryption.

## defender

- [manage-windows-defender](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/defender/manage-windows-defender.ps1) — Windows Defender management and monitoring utility.

## encryption

- [get-bitlocker-status](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/encryption/get-bitlocker-status.ps1) — Reports whether local volumes are BitLocker-capable and whether protection is enabled.
- [manage-bitlocker](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/encryption/manage-bitlocker.ps1) — Preview or apply a guarded standard BitLocker management action.
- [test-bitlocker-folder-status](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/encryption/test-bitlocker-folder-status.ps1) — Determine whether folders reside on BitLocker-protected volumes.
- [test-bitlocker-readiness](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/encryption/test-bitlocker-readiness.ps1) — Run a non-destructive BitLocker readiness check for a local volume.

## events

- [audit-logon-failures](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/events/audit-logon-failures.ps1) — Summarize recent failed logon and security events.
- [monitor-event-logs](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/events/monitor-event-logs.ps1) — Advanced Windows Event Log monitoring with real-time alerts and pattern detection.

## firewall

- [audit-firewall-profile](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/firewall/audit-firewall-profile.ps1) — Audit Windows Firewall profile posture.
- [manage-windows-firewall](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/firewall/manage-windows-firewall.ps1) — Comprehensive Windows Firewall management utility.

## hardening

- [audit-filesystem-permissions](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/hardening/audit-filesystem-permissions.ps1) — Audit Windows filesystem permission posture.
- [audit-privilege-assignment-posture](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/hardening/audit-privilege-assignment-posture.ps1) — Audit Windows privilege assignment posture.
- [audit-remote-management-exposure](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/hardening/audit-remote-management-exposure.ps1) — Audit remote-management exposure on Windows hosts.

## network

- [audit-dns-client](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/network/audit-dns-client.ps1) — Audit DNS client configuration and resolver posture.
- [manage-vpn-connections](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/network/manage-vpn-connections.ps1) — Comprehensive VPN Connection Manager for Windows with automation and monitoring.
- [monitor-bandwidth-usage](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/network/monitor-bandwidth-usage.ps1) — Monitor network bandwidth usage per adapter over time.
- [scan-open-ports](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/network/scan-open-ports.ps1) — Scan a host or bounded IPv4 CIDR range for open TCP ports.
- [snapshot-socket-exposure](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/network/snapshot-socket-exposure.ps1) — Snapshot listener and socket exposure on Windows.
- [test-dns](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/network/test-dns.ps1) — Test DNS resolution for a list of hostnames.
- [test-http-endpoints](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/network/test-http-endpoints.ps1) — Test HTTP/HTTPS endpoints for status, latency, and SSL details.
- [test-vpn-connectivity](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/network/test-vpn-connectivity.ps1) — Test VPN connectivity: ping, DNS resolution, TCP port checks, TLS handshake, and timing.
- [test-website-php-usage](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/network/test-website-php-usage.ps1) — Passively identify observable PHP indicators for a list of websites.
- [trace-multi-hop](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/network/trace-multi-hop.ps1) — Perform a traceroute to multiple hosts and summarize hop statistics.

## performance

- [collect-performance-evidence](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/performance/collect-performance-evidence.ps1) — Collect bounded Windows system and process performance evidence.
- [compare-performance-evidence](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/performance/compare-performance-evidence.ps1) — Compare two Windows performance evidence windows.
- [invoke-performance-operation](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/performance/invoke-performance-operation.ps1) — Preview or execute one guarded Windows performance operation.
- [monitor-performance-dashboard](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/performance/monitor-performance-dashboard.ps1) — Real-time Windows Performance Monitoring Dashboard with multi-metric tracking and alerts.
- [new-performance-operation-plan](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/performance/new-performance-operation-plan.ps1) — Convert Windows performance evidence into a prioritized operation plan.

## peripherals

- [get-peripheral-diagnostics](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/peripherals/get-peripheral-diagnostics.ps1) — Diagnose Windows keyboards, mice, HID, USB, Bluetooth, and other peripherals.
- [repair-peripheral-device](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/peripherals/repair-peripheral-device.ps1) — Run one guarded repair for an exact Windows peripheral or support component.

## recon

- [authorized-dns-enum](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/recon/authorized-dns-enum.ps1) — Enumerate DNS records for authorized targets.
- [authorized-http-fingerprint](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/recon/authorized-http-fingerprint.ps1) — Collect authorized HTTP response fingerprints for a target host.
- [authorized-surface-map](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/recon/authorized-surface-map.ps1) — Run an authorized multi-signal surface map for one or more targets.
- [authorized-tls-review](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/recon/authorized-tls-review.ps1) — Capture TLS certificate details for authorized endpoints.

## registry

- [manage-windows-registry](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/registry/manage-windows-registry.ps1) — Windows Registry monitoring and management utility.

## services

- [manage-windows-services](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/services/manage-windows-services.ps1) — Comprehensive Windows Services management utility.
- [monitor-critical-services](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/services/monitor-critical-services.ps1) — Monitor critical Windows services and auto-restart if stopped.

## software

- [audit-package-sources](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/software/audit-package-sources.ps1) — Inventory package-manager source posture on Windows.
- [audit-package-upgrades](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/software/audit-package-upgrades.ps1) — Audit available package upgrades using Winget.
- [execute-software-cleanup](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/software/execute-software-cleanup.ps1) — Execute approved remediation actions from a Windows software cleanup plan.
- [invest-installed-programs](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/software/invest-installed-programs.ps1) — Investigate installed program entries and detect stale Add/Remove Programs records.
- [plan-software-cleanup](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/software/plan-software-cleanup.ps1) — Build a remediation plan for stale program entries and package upgrades.

## sysclean

- [find-broken-shortcuts](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/sysclean/find-broken-shortcuts.ps1) — Find broken shortcut (.lnk) files under a given path.
- [find-duplicate-files](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/sysclean/find-duplicate-files.ps1) — Find duplicate files by hash under a given path.
- [find-empty-folders](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/sysclean/find-empty-folders.ps1) — Find empty folders under a given path.
- [find-large-files-by-type](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/sysclean/find-large-files-by-type.ps1) — Find large files of specific types under a given path.
- [find-large-folders](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/sysclean/find-large-folders.ps1) — Find large folders under a given path.
- [find-old-files](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/sysclean/find-old-files.ps1) — Find files older than a specified age.
- [find-unused-appdata](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/sysclean/find-unused-appdata.ps1) — Find unused folders in AppData (not accessed in N days).
- [scan-recycle-bin](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/sysclean/scan-recycle-bin.ps1) — Scan the Windows Recycle Bin for file count and size.
- [scan-temp-folders](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/sysclean/scan-temp-folders.ps1) — Scan system and user temp folders for files and size.
- [sysclean-report](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/sysclean/sysclean-report.ps1) — Generate a summary report of system cleaning opportunities.

## system

- [audit-installed-software](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/system/audit-installed-software.ps1) — Audit installed software and versions on Windows.
- [audit-service-startup-posture](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/system/audit-service-startup-posture.ps1) — Audit Windows service startup posture.
- [audit-startup-persistence](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/system/audit-startup-persistence.ps1) — Audit common Windows startup persistence locations.
- [collect-host-facts](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/system/collect-host-facts.ps1) — Gather a compact Windows host fact snapshot.
- [detect-suspicious-processes](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/system/detect-suspicious-processes.ps1) — Detect suspicious or potentially malicious processes.
- [get-system-info](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/system/get-system-info.ps1) — Gather basic system information.
- [hunt-network-anomalies](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/system/hunt-network-anomalies.ps1) — Correlate Windows network sockets with process context for triage.
- [monitor-cpu-memory](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/system/monitor-cpu-memory.ps1) — Monitor CPU and memory usage over time.
- [monitor-process-tree](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/system/monitor-process-tree.ps1) — Monitor a process and its child processes for resource usage and events.
- [scan-recent-executables](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/system/scan-recent-executables.ps1) — Surface recently modified executables and scripts from bounded Windows paths.
- [system-security-baseline](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/system/system-security-baseline.ps1) — Collect a compact Windows system security baseline.

## tasks

- [assert-task-baseline](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/tasks/assert-task-baseline.ps1) — Assert current scheduled tasks against a baseline snapshot.
- [compare-investigations](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/tasks/compare-investigations.ps1) — Compare locally saved investigation manifests and their collected evidence.
- [compare-scheduled-task-inventory](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/tasks/compare-scheduled-task-inventory.ps1) — Compare two scheduled-task inventory CSV snapshots for drift.
- [export-scheduled-task-inventory](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/tasks/export-scheduled-task-inventory.ps1) — Export scheduled task inventory as JSON and CSV artifacts.
- [export-task-execution-health](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/tasks/export-task-execution-health.ps1) — Export scheduled-task execution health with per-task risk scoring.
- [export-task-failure-timeline](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/tasks/export-task-failure-timeline.ps1) — Export a recent timeline of Task Scheduler warning/error events.
- [export-windows-suite-manifest-summary](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/tasks/export-windows-suite-manifest-summary.ps1) — Export a compact summary from a Windows security suite manifest.
- [generate-windows-security-report](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/tasks/generate-windows-security-report.ps1) — Generate a markdown report from Windows security suite artifacts.
- [manage-scheduled-tasks](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/tasks/manage-scheduled-tasks.ps1) — Create and manage Windows Scheduled Tasks for PowerShell scripts.
- [plan-task-reliability-remediation](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/tasks/plan-task-reliability-remediation.ps1) — Build a prioritized remediation plan from task health and timeline artifacts.
- [run-windows-quick-triage](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/tasks/run-windows-quick-triage.ps1) — Run a compact Windows quick-triage workflow.
- [run-windows-security-suite](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/tasks/run-windows-security-suite.ps1) — Run a safe Windows security suite and collect artifacts.
- [schedule-suite-runbook](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/tasks/schedule-suite-runbook.ps1) — Create or update a standardized Windows security runbook schedule.
- [test-task-runtime-dependencies](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/tasks/test-task-runtime-dependencies.ps1) — Validate runtime dependencies for scheduled tasks.

## updates

- [compare-windows-update-history](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/updates/compare-windows-update-history.ps1) — Compare two Windows Update history CSV snapshots.
- [compare-windows-update-service-posture](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/updates/compare-windows-update-service-posture.ps1) — Compare two Windows Update service-posture snapshots.
- [export-windows-update-history-summary](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/updates/export-windows-update-history-summary.ps1) — Export a compact Windows Update history posture summary.
- [export-windows-update-pending-summary](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/updates/export-windows-update-pending-summary.ps1) — Export a compact summary of currently pending Windows updates.
- [export-windows-update-policy-posture](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/updates/export-windows-update-policy-posture.ps1) — Export Windows Update policy posture from registry.
- [manage-windows-updates](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/updates/manage-windows-updates.ps1) — Windows Update management and monitoring utility.
- [test-windows-update-service-posture](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/updates/test-windows-update-service-posture.ps1) — Validate Windows Update service posture and readiness.

## utils

- [collect-incident-bundle](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/utils/collect-incident-bundle.ps1) — Collect a read-only incident bundle for Windows triage.
- [compare-directory-hash](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/utils/compare-directory-hash.ps1) — Compare file hashes between two directories.
- [extract-zip-advanced](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/utils/extract-zip-advanced.ps1) — Extract ZIP archives with filtering, flattening, and logging.
- [find-large-files](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/utils/find-large-files.ps1) — Find large files in a directory tree.
- [generators](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/utils/generators.ps1) — Load GUID and random test-data generators into the current session.
- [parse-windows-eventlog](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/utils/parse-windows-eventlog.ps1) — Parse Windows Event Logs for specific event IDs and export results.
- [register-windows-command-aliases](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/utils/register-windows-command-aliases.ps1) — Registers shortcut aliases for common Windows security tools.
- [stamp-codebase-headers](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/utils/stamp-codebase-headers.ps1) — Remove obsolete per-file branding from repository scripts.
- [system-health-check](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/utils/system-health-check.ps1) — Comprehensive system health check utility for Windows systems.
- [windows-output](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/utils/windows-output.ps1) — Shared Windows console formatting and header-stamping helpers.
