# Linux Detection Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Linux-focused anomaly hunting helpers that surface suspicious processes, network oddities, and newly dropped executables.

## Tools

| Tool                    | Purpose                                        | Key Parameters                                                    | Inputs               | Outputs                   |
| ----------------------- | ---------------------------------------------- | ----------------------------------------------------------------- | -------------------- | ------------------------- |
| Hunt Network Anomalies  | Flag unusual listeners and connections.        | `--output-json`, `--output-csv`, `--max-rows`                     | Netstat/socket data. | JSON/CSV anomalies.       |
| Process IOC Scan        | Score processes for IOC-like traits.           | `--output-json`, `--output-csv`                                   | Live process list.   | JSON/CSV IOC scores.      |
| Scan Recent Executables | Find recently written executables and scripts. | `--lookback-hours`, `--max-rows`, `--output-json`, `--output-csv` | Filesystem metadata. | JSON/CSV recent binaries. |

## Examples

### Process IOC Scan
Identify processes with suspicious parents or temp-path images.

```bash
bash ./linux/detection/process-ioc-scan.sh --output-json process-ioc.json --output-csv process-ioc.csv
```

```
pid,ppid,user,exe,path,score,tags
2140,1200,www-data,/tmp/sshds,3,"temp-path,hidden-args"
```

### Scan Recent Executables
Hunt for executables dropped in the last 12 hours.

```bash
bash ./linux/detection/scan-recent-executables.sh --lookback-hours 12 --max-rows 100 --output-csv recent-exes.csv
```

```
Path,Owner,Size,ModifiedUtc
/usr/local/bin/custom-agent,root,124K,2024-10-15T06:12:00Z
```

### Hunt Network Anomalies
Surface odd sockets and external connections.

```bash
bash ./linux/detection/hunt-network-anomalies.sh --max-rows 200 --output-json net-anomalies.json
```

```
{
  "listening": [{"port":8080,"process":"nc","bind":"0.0.0.0"}],
  "connections": [{"remote":"203.0.113.10:9001","process":"python"}]
}
```

## Navigation

- [Linux Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Windows Toolkit Modules](../../windows/README.md)
