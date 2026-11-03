# Linux Kali Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Kali-aligned bootstrap and self-check tooling for the Linux security toolkit, plus a container-friendly Dockerfile.

## Tools

| Tool                   | Purpose                                           | Key Parameters                                                                            | Inputs                          | Outputs                            |
| ---------------------- | ------------------------------------------------- | ----------------------------------------------------------------------------------------- | ------------------------------- | ---------------------------------- |
| Bootstrap Kali Toolkit | Install the toolkit on Kali with optional slices. | `--install`, `--confirm-token`, `--without-blue-team`, `--without-recon`, `--output-json` | Kali host with package manager. | Console progress and JSON summary. |
| List Package Profiles  | Show available package profile bundles.           | *(none)*                                                                                  | Static profile definitions.     | Console list of profiles.          |
| Toolkit Self Check     | Validate toolkit prerequisites and components.    | `--script-root`, `--output-json`, `--output-csv`                                          | Local toolkit installation.     | JSON/CSV self-check results.       |
| Dockerfile             | Build a container image for the toolkit.          | *(n/a)*                                                                                   | Docker build context.           | Kali-based toolkit image.          |

## Examples

### Bootstrap Kali Toolkit
Install the toolkit with blue-team and recon slices enabled.

```bash
bash ./linux/kali/bootstrap-kali-toolkit.sh --install --confirm-token I_UNDERSTAND_THE_RISK --output-json kali-bootstrap.json
```

```
Installing base packages...
Added blue-team and recon profiles
Bootstrap summary written to kali-bootstrap.json
```

### Toolkit Self Check
Verify dependencies after install.

```bash
bash ./linux/kali/toolkit-self-check.sh --output-csv kali-self-check.csv
```

```
Check,Status,Details
pwsh,pass,Version 7.4.0
nmap,pass,Found
```

## Navigation

- [Linux Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Windows Toolkit Modules](../../windows/README.md)
