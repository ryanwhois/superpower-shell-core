# Linux Network Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Network posture, resolver auditing, and socket exposure checks for Linux and WSL environments.

## Tools

| Tool                     | Purpose                                         | Key Parameters                                       | Inputs                                           | Outputs                   |
| ------------------------ | ----------------------------------------------- | ---------------------------------------------------- | ------------------------------------------------ | ------------------------- |
| Audit DNS Resolver       | Capture resolver configuration and DNS hygiene. | `--output-json`, `--output-csv`                      | /etc/resolv.conf, systemd-resolved, dig queries. | JSON/CSV DNS posture.     |
| Network Triage           | Summarize listeners, connections, and DNS info. | `--max-connections`, `--output-json`, `--output-csv` | Netstat data and resolver info.                  | JSON/CSV triage snapshot. |
| Smoke WSL Network        | Quick connectivity smoke for WSL instances.     | *(none)*                                             | Network stack reachability.                      | Console smoke results.    |
| Snapshot Socket Exposure | Export listening sockets with owning processes. | `--max-rows`, `--output-json`, `--output-csv`        | ss/netstat outputs.                              | JSON/CSV socket list.     |

## Examples

### Network Triage
Collect a quick triage snapshot with row limits.

```bash
bash ./linux/network/network-triage.sh --max-connections 200 --output-csv network-triage.csv
```

```
hostname,iface,local,remote,process
lin-host,eth0,0.0.0.0:22,-,sshd
```

### Snapshot Socket Exposure
List listeners and write to JSON.

```bash
bash ./linux/network/snapshot-socket-exposure.sh --output-json sockets.json
```

```
{"protocol":"tcp","local":"0.0.0.0:8080","process":"python3","pid":2450}
```

### Audit DNS Resolver
Capture resolver settings for review.

```bash
bash ./linux/network/audit-dns-resolver.sh --output-csv dns-posture.csv
```

```
Resolver,Value
search_domain,lab.internal
nameserver,8.8.8.8
```

## Navigation

- [Linux Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Windows Toolkit Modules](../../windows/README.md)
