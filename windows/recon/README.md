# Windows Recon Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Authorized recon utilities for controlled DNS/HTTP/TLS metadata collection and optional bounded top-port checks.

## Tools

| Tool                        | Purpose                                       | Key Parameters                                                                                                                | Inputs                   | Outputs                        |
| --------------------------- | --------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------- | ------------------------ | ------------------------------ |
| Authorized DNS Enum         | Enumerate DNS records for approved targets.   | `Target`, `RecordTypes`, `AllowAxfr`, `AcknowledgeAuthorizedUse`, `OutputJson`, `OutputCsv`                                   | Authorized DNS target.   | JSON/CSV DNS findings.         |
| Authorized HTTP Fingerprint | Collect response and header fingerprints.     | `Target`, `Scheme`, `Path`, `MaxTimeSeconds`, `FollowRedirects`, `OutputJson`, `OutputCsv`                                    | Authorized host/URL.     | JSON/CSV HTTP metadata.        |
| Authorized Surface Map      | Combined recon with optional top-port scan.   | `Target`/`TargetsFile`, `EnablePortScan`, `TopPorts`, `TimeoutSeconds`, `AcknowledgeAuthorizedUse`, `OutputJson`, `OutputCsv` | Authorized host list.    | JSON/CSV surface map findings. |
| Authorized TLS Review       | Capture TLS certificate and protocol details. | `Target`, `Port`, `ServerName`, `TimeoutSeconds`, `OutputJson`, `OutputCsv`                                                   | Authorized TLS endpoint. | JSON/CSV TLS metadata.         |

## Examples

### Authorized Surface Map

```powershell
pwsh ./windows/recon/authorized-surface-map.ps1 -Target demo.lab.internal -EnablePortScan -AcknowledgeAuthorizedUse AUTHORIZED_LAB_USE -OutputCsv surface.csv
```

### Authorized HTTP Fingerprint

```powershell
pwsh ./windows/recon/authorized-http-fingerprint.ps1 -Target demo.lab.internal -Scheme https -Path /health -OutputJson http-fingerprint.json
```

### Authorized DNS Enum

```powershell
pwsh ./windows/recon/authorized-dns-enum.ps1 -Target demo.lab.internal -RecordTypes @('A','MX','TXT') -OutputCsv dns-enum.csv
```

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Linux Toolkit Modules](../../linux/README.md)
