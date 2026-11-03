# Contributing to Superpower Shell

Thank you for your interest in contributing!

## Guidelines

- Use PowerShell 7+ syntax and features.
- Follow the script header/comment style as in `windows/network/test-vpn-connectivity.ps1`, and use `windows/utils/windows-output.ps1` when you need shared console formatting or header stamping.
- Place scripts in the appropriate folder (`windows/`, `linux/`, or `tests/`). Keep platform-specific installers and package builders with their host platform.
- Test scripts before submitting a PR.
- Document parameters and outputs clearly.

## Folder Structure

- `windows/network/` — Windows PowerShell network-related scripts
- `windows/system/` — Windows PowerShell system info and automation
- `windows/utils/` — Windows PowerShell utilities and helpers
- `windows/sysclean/` — Windows PowerShell cleanup and storage analysis
- `windows/cloud/` — Windows PowerShell cloud and infrastructure tooling
- `linux/` — Linux and WSL Bash tooling grouped by operational category
- `tests/` — Test scripts
- `docs/` — Documentation

---

Superpower Shell · <https://about.whoisryan.chatgpt.site/>
