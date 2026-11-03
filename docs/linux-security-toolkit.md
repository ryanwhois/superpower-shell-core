# Linux Security Toolkit

This repository now includes a broader Kali-friendly Linux security toolkit with commented Bash scripts, console-readable output, and JSON/CSV artifacts.

## Categories

### Utilities

- `linux/utils/check-tool-prereqs.sh`
- `linux/utils/collect-host-facts.sh`
- `linux/utils/common.sh`

### Software Posture

- `linux/software/audit-third-party-repos.sh`
- `linux/software/snapshot-package-state.sh`
- `linux/software/invest-installed-programs.sh`
- `linux/software/audit-package-upgrades.sh`
- `linux/software/plan-software-cleanup.sh`
- `linux/software/execute-software-cleanup.sh`

### System and Network

- `linux/system/system-security-baseline.sh`
- `linux/system/audit-systemd-units.sh`
- `linux/system/audit-scheduled-activity.sh`
- `linux/network/network-triage.sh`
- `linux/network/audit-dns-resolver.sh`
- `linux/network/snapshot-socket-exposure.sh`
- `linux/network/smoke-wsl-network.sh`

### Detection, Hardening, and Forensics

- `linux/detection/process-ioc-scan.sh`
- `linux/detection/scan-recent-executables.sh`
- `linux/detection/hunt-network-anomalies.sh`
- `linux/hardening/audit-ssh-exposure.sh`
- `linux/hardening/audit-sudoers-posture.sh`
- `linux/hardening/audit-filesystem-permissions.sh`
- `linux/forensics/persistence-audit.sh`
- `linux/forensics/collect-incident-bundle.sh`
- `linux/forensics/build-timeline-seed.sh`

### Authorized Recon

- `linux/recon/authorized-surface-map.sh`
- `linux/recon/authorized-dns-enum.sh`
- `linux/recon/authorized-http-fingerprint.sh`
- `linux/recon/authorized-tls-review.sh`

### Kali Runtime and Orchestration

- `linux/kali/bootstrap-kali-toolkit.sh`
- `linux/kali/toolkit-self-check.sh`
- `linux/kali/list-package-profiles.sh`
- `linux/kali/Dockerfile`
- `linux/tasks/run-linux-security-suite.sh`
- `linux/tasks/generate-linux-security-report.sh`

## Guardrails

- Blue-team, hardening, and forensic scripts are read-only by default.
- Package installation requires `--install --confirm-token I_UNDERSTAND_THE_RISK`.
- Authorized recon stays limited to explicit-target metadata collection unless the operator opts into the small-scope gated scan modes.
- The suite runner writes all artifacts to a local output directory.

## Suggested Flow

```bash
bash ./linux/utils/check-tool-prereqs.sh
bash ./linux/utils/collect-host-facts.sh
bash ./linux/system/system-security-baseline.sh
bash ./linux/network/snapshot-socket-exposure.sh
bash ./linux/detection/hunt-network-anomalies.sh
bash ./linux/hardening/audit-filesystem-permissions.sh
bash ./linux/forensics/build-timeline-seed.sh
bash ./linux/kali/toolkit-self-check.sh --script-root ./linux
bash ./linux/tasks/run-linux-security-suite.sh --output-dir output/run-linux-security-suite
```
