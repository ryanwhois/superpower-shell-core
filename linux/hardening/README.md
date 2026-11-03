# Linux Hardening Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Quick posture checks for SSH exposure, sudo configuration, and filesystem permissions on Linux.

## Tools

| Tool                         | Purpose                                        | Key Parameters                                    | Inputs                           | Outputs                       |
| ---------------------------- | ---------------------------------------------- | ------------------------------------------------- | -------------------------------- | ----------------------------- |
| Audit Filesystem Permissions | Flag world-writable or risky permissions.      | `--max-findings`, `--output-json`, `--output-csv` | Filesystem ACLs and modes.       | JSON/CSV permission findings. |
| Audit SSH Exposure           | Review SSH configuration and listener posture. | `--output-json`, `--output-csv`                   | sshd_config, socket info.        | JSON/CSV SSH posture.         |
| Audit Sudoers Posture        | Summarize sudoers rules and risky grants.      | `--output-json`, `--output-csv`                   | /etc/sudoers and included files. | JSON/CSV sudo posture.        |

## Examples

### Audit SSH Exposure
Check SSH configuration and allowed authentication.

```bash
bash ./linux/hardening/audit-ssh-exposure.sh --output-csv ssh-posture.csv
```

```
Setting,Value,Risk
PermitRootLogin,no,Low
PasswordAuthentication,yes,Medium
```

### Audit Filesystem Permissions
Limit to the top 50 findings for triage.

```bash
bash ./linux/hardening/audit-filesystem-permissions.sh --max-findings 50 --output-json fs-findings.json
```

```
{"path":"/tmp/world.sh","mode":"0777","owner":"root","risk":"world-writable"}
```

## Navigation

- [Linux Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Windows Toolkit Modules](../../windows/README.md)
