# Windows Firewall Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Audit and manage Windows Firewall profiles and rules with quick CSV exports.

## Tools

| Tool                    | Purpose                                                 | Key Parameters                                                                           | Inputs                        | Outputs                      |
| ----------------------- | ------------------------------------------------------- | ---------------------------------------------------------------------------------------- | ----------------------------- | ---------------------------- |
| Audit Firewall Profile  | Capture current firewall profile state and rule counts. | `OutputJson`, `OutputCsv`                                                                | Local firewall configuration. | JSON/CSV firewall posture.   |
| Manage Windows Firewall | Create, enable, disable, or remove firewall rules.      | `Action`, `RuleName`, `Port`, `Protocol`, `Direction`, `AppPath`, `Profile`, `OutputCsv` | Local firewall rule store.    | CSV log plus console status. |

## Examples

### Audit Firewall Profile
Export a quick firewall posture snapshot.

```powershell
pwsh ./windows/firewall/audit-firewall-profile.ps1 -OutputCsv firewall.csv
```

```
Profile,State,InboundDefault,OutboundDefault
Domain,On,Block,Allow
```

### Add Firewall Rule
Allow HTTPS inbound for a specific application.

```powershell
pwsh ./windows/firewall/manage-windows-firewall.ps1 -Action AddRule -RuleName \"App HTTPS\" -Port 443 -Protocol TCP -Direction Inbound -AppPath \"C:\\Apps\\web\\app.exe\" -Profile Any -OutputCsv firewall-rules.csv
```

```
Rule 'App HTTPS' added (Inbound TCP 443 Any).
```

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Linux Toolkit Modules](../../linux/README.md)
