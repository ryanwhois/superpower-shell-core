# Linux Recon Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Authorized recon utilities for controlled surface mapping, HTTP/TLS review, and DNS enumeration. All tools assume explicit authorization tokens when scanning.

## Tools

| Tool                        | Purpose                                   | Key Parameters                                                                                                                                                   | Inputs                    | Outputs                 |
| --------------------------- | ----------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------- | ----------------------- |
| Authorized DNS Enum         | Enumerate DNS records with optional AXFR. | `--target`, `--record-types`, `--allow-axfr`, `--acknowledge-authorized-use`, `--output-json`, `--output-csv`                                                    | Authorized domain target. | JSON/CSV DNS findings.  |
| Authorized HTTP Fingerprint | Collect HTTP response fingerprints.       | `--target`, `--scheme`, `--path`, `--max-time`, `--follow-redirects`, `--output-json`, `--output-csv`                                                            | Authorized host/URL.      | JSON/CSV HTTP metadata. |
| Authorized Surface Map      | Combined recon with optional port scan.   | `--target`/`--targets-file`, `--enable-port-scan`, `--top-ports`, `--open`, `--timeout-seconds`, `--acknowledge-authorized-use`, `--output-json`, `--output-csv` | Authorized hosts list.    | JSON/CSV surface map.   |
| Authorized TLS Review       | Capture TLS cert and cipher details.      | `--target`, `--port`, `--server-name`, `--output-json`, `--output-csv`                                                                                           | Authorized TLS endpoint.  | JSON/CSV TLS metadata.  |

## Examples

### Authorized Surface Map
Run a constrained surface scan with port scanning enabled.

```bash
bash ./linux/recon/authorized-surface-map.sh --target demo.lab.internal --enable-port-scan --top-ports 50 --acknowledge-authorized-use AUTHORIZED_LAB_USE --output-csv surface.csv
```

```
host,port,service,status
demo.lab.internal,443,https,open
```

### Authorized HTTP Fingerprint
Collect headers and TLS info for an authorized host.

```bash
bash ./linux/recon/authorized-http-fingerprint.sh --target demo.lab.internal --scheme https --path /health --max-time 5 --output-json http-fp.json
```

```
{"target":"demo.lab.internal","status":200,"server":"nginx","title":"OK"}
```

### Authorized DNS Enum
Enumerate key records while asserting authorization.

```bash
bash ./linux/recon/authorized-dns-enum.sh --target demo.lab.internal --record-types A,MX,TXT --acknowledge-authorized-use AUTHORIZED_LAB_USE --output-csv dns.csv
```

```
Type,Name,Value
A,api.demo.lab.internal,10.10.10.5
```

## Navigation

- [Linux Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Windows Toolkit Modules](../../windows/README.md)
