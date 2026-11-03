# Linux Tasks Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Automation wrappers for running the Linux security suite, quick triage, and report generation.

## Tools

| Tool                           | Purpose                                      | Key Parameters                                                                                                                                                                                                                                                                                                                                                          | Inputs                                      | Outputs                                       |
| ------------------------------ | -------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------- | --------------------------------------------- |
| Generate Linux Security Report | Convert suite outputs into Markdown.         | `--input-dir`, `--output-markdown`                                                                                                                                                                                                                                                                                                                                      | Directory of suite artifacts.               | Markdown report.                              |
| Run Linux Quick Triage         | Run a pared-down triage sweep.               | `--output-dir`, `--lookback-hours`, `--max-rows`, `--output-json`, `--output-csv`                                                                                                                                                                                                                                                                                       | Live host telemetry.                        | Triage output directory + JSON/CSV summaries. |
| Run Linux Security Suite       | Full suite orchestrator with optional recon. | `--output-dir`, `--output-json`, `--output-csv`, `--output-markdown`, `--input-dir`, `--manifest-json`, `--output-plan-json`, `--output-plan-csv`, `--program-inventory-json`, `--upgrades-json`, `--read-only`, `--include-recon`, `--enable-port-scan`, `--target`, `--targets-file`, `--recon-token`, `--acknowledge-authorized-use`, `--no-report`, `--limit-lines` | Host telemetry plus optional recon targets. | Suite directory with artifacts and reports.   |

## Examples

### Run Linux Security Suite
Execute the full suite and include recon scans.

```bash
bash ./linux/tasks/run-linux-security-suite.sh --output-dir reports/linux-suite --include-recon --target demo.lab.internal --acknowledge-authorized-use AUTHORIZED_LAB_USE
```

```
Writing outputs to reports/linux-suite
Recon enabled for demo.lab.internal
```

### Run Linux Quick Triage
Fast collection with 24-hour lookback.

```bash
bash ./linux/tasks/run-linux-quick-triage.sh --lookback-hours 24 --max-rows 200 --output-dir triage-output
```

```
Collected processes, sockets, recent binaries
Artifacts saved under triage-output
```

### Generate Linux Security Report
Build Markdown from a prior suite run.

```bash
bash ./linux/tasks/generate-linux-security-report.sh --input-dir reports/linux-suite --output-markdown linux-report.md
```

```
Report written: linux-report.md
Sections: system, network, software, recon
```

## Navigation

- [Linux Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Windows Toolkit Modules](../../windows/README.md)
