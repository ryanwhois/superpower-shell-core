# Windows Toolkit Modules

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

This index links Windows toolkit modules and connects back to the repository and documentation hub.

## Navigation

- [Repository README](../README.md)
- [Documentation Index](../docs/README.md)
- [Windows Security Toolkit Guide](../docs/windows-security-toolkit.md)
- [Linux Toolkit Modules](../linux/README.md)

## Module READMEs

- [Superpower Shell CLI](./cli/README.md)
- [Backup](./backup/README.md)
- [Bluetooth](./bluetooth/README.md)
- [Cloud](./cloud/README.md)
- [Defender](./defender/README.md)
- [Events](./events/README.md)
- [Firewall](./firewall/README.md)
- [Hardening](./hardening/README.md)
- [Network](./network/README.md)
- [Peripherals](./peripherals/README.md)
- [Performance](./performance/README.md)
- [Recon](./recon/README.md)
- [Registry](./registry/README.md)
- [Services](./services/README.md)
- [Software](./software/README.md)
- [Sysclean](./sysclean/README.md)
- [System](./system/README.md)
- [Tasks](./tasks/README.md)
- [Updates](./updates/README.md)
- [Utils](./utils/README.md)
- [WinUI 3 Frontend](./ui/winui3/SuperpowerShell.UI/README.md)

## Optional UI projects

- `windows/ui/winui3/SuperpowerShell.UI` - optional WinUI 3 desktop client that executes existing `sps` commands.
- `windows/ui/winui3/build-winui3.ps1` - local build/publish helper for the same project.
- Package outputs are written under `windows/ui/winui3/artifacts/`; use `-Package` for MSIX output and `-Zip` for a portable redistributable.
