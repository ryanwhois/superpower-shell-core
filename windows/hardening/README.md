# Windows Hardening Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Windows hardening-focused audits for filesystem permissions, privilege assignment posture, and remote management exposure.

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)

## Tools

| Tool                               | Purpose                                                            |
| ---------------------------------- | ------------------------------------------------------------------ |
| Audit Filesystem Permissions       | Review critical path ACL posture and highlight permissive entries. |
| Audit Privilege Assignment Posture | Review user rights assignments for high-risk privileges.           |
| Audit Remote Management Exposure   | Check WinRM, RDP, and management plane exposure posture.           |

## Script Entry Points

- `pwsh ./windows/hardening/audit-filesystem-permissions.ps1`
- `pwsh ./windows/hardening/audit-privilege-assignment-posture.ps1`
- `pwsh ./windows/hardening/audit-remote-management-exposure.ps1`
