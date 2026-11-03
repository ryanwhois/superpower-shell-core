# Windows Defender Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Single script to manage Microsoft Defender posture and exclusions.

## Tools

| Tool                    | Purpose                                        | Key Parameters                                 | Inputs                        | Outputs                          |
| ----------------------- | ---------------------------------------------- | ---------------------------------------------- | ----------------------------- | -------------------------------- |
| Manage Windows Defender | Query status, run scans, or manage exclusions. | `Action`, `Path`, `ExclusionType`, `OutputCsv` | Local Defender configuration. | Console output and optional CSV. |

## Examples

### Check Defender Status
Confirm protection state and signature freshness.

```powershell
pwsh ./windows/defender/manage-windows-defender.ps1 -Action Status
```

```
Defender status: Enabled
Signatures last updated: <varies by machine>
```

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Linux Toolkit Modules](../../linux/README.md)
