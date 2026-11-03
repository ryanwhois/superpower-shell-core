# Linux Forensics Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Forensic triage scripts that gather artifacts, build timeline seeds, and audit persistence across Linux hosts.

## Tools

| Tool                    | Purpose                                                       | Key Parameters                                                                                       | Inputs                                      | Outputs                               |
| ----------------------- | ------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------- | ------------------------------------------- | ------------------------------------- |
| Build Timeline Seed     | Generate timeline-ready CSV/JSON from filesystem and journal. | `--lookback-hours`, `--since`, `--sort`, `--max-rows`, `--output-json`, `--output-csv`, `--no-pager` | File timestamps, journalctl.                | JSON/CSV timeline seed.               |
| Collect Incident Bundle | Package key forensic artifacts for offline review.            | `--output-dir`, `--manifest-json`, `--limit-lines`, `--no-pager`                                     | System logs, configs, process/network info. | Structured incident bundle directory. |
| Persistence Audit       | Enumerate autoruns and service persistence.                   | `--output-json`, `--output-csv`                                                                      | Systemd units, cron, rc scripts.            | JSON/CSV persistence findings.        |

## Examples

### Collect Incident Bundle
Capture triage artifacts into a dated folder.

```bash
bash ./linux/forensics/collect-incident-bundle.sh --output-dir output/collect-incident-bundle --limit-lines 200
```

```
Bundle directory: output/collect-incident-bundle
Included: journal excerpts, processes, listeners, autoruns
```

### Build Timeline Seed
Create a sortable timeline for the last 48 hours.

```bash
bash ./linux/forensics/build-timeline-seed.sh --lookback-hours 48 --max-rows 500 --output-csv timeline.csv
```

```
timestamp,source,type,path,user
2024-10-15T05:10:22Z,fs,mtime,/usr/local/bin/custom.sh,root
```

### Run Persistence Audit
List autoruns and service-level persistence.

```bash
bash ./linux/forensics/persistence-audit.sh --output-json persistence.json
```

```
{"type":"systemd","name":"weird-agent.service","status":"enabled","path":"/etc/systemd/system/weird-agent.service"}
```

## Navigation

- [Linux Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Windows Toolkit Modules](../../windows/README.md)
