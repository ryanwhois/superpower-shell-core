# Windows Network Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Network triage, connectivity validation, and socket exposure discovery for Windows endpoints. Most commands emit CSV or JSON artifacts for downstream reports.

## Tools

| Tool                     | Purpose                                                     | Key Parameters                                                                                                                          | Inputs                      | Outputs                        |
| ------------------------ | ----------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------- | --------------------------- | ------------------------------ |
| Audit DNS Client         | Capture resolver configuration and cache posture.           | `OutputJson`, `OutputCsv`                                                                                                               | DNS client settings, cache. | JSON/CSV DNS posture snapshot. |
| Manage VPN Connections   | Create, update, or remove VPN profiles and monitor tunnels. | `Action`, `ConnectionName`, `ServerAddress`, `VpnType`, `AuthMethod`, `SplitTunneling`, `MonitorInterval`, `AutoReconnect`, `OutputCsv` | VPN profile configuration.  | CSV results and status.        |
| Monitor Bandwidth Usage  | Sample interface throughput over time.                      | `IntervalSeconds`, `DurationSeconds`, `OutputCsv`                                                                                       | Network interface counters. | CSV time-series bandwidth.     |
| Scan Open Ports          | Probe target hosts and ports for exposure.                  | `Target`, `Ports`, `TimeoutMs`, `MaxHosts`, `OutputCsv`                                                                                 | Host/port list.             | CSV scan findings.             |
| Snapshot Socket Exposure | List listening sockets and owning processes.                | `IncludeTcp`, `IncludeUdp`, `OutputJson`, `OutputCsv`                                                                                   | Local netstat data.         | JSON/CSV socket map.           |
| Test DNS                 | Resolve hostnames to verify DNS reachability.               | `Hosts`, `OutputCsv`                                                                                                                    | Host list.                  | CSV resolution results.        |
| Test HTTP Endpoints      | Check HTTP/HTTPS endpoints for reachability and latency.    | `Urls`, `OutputCsv`                                                                                                                     | URL list.                   | CSV HTTP status/latency.       |
| Test VPN Connectivity    | Validate VPN tunnel reachability with ping/TCP checks.      | `Hosts`, `TcpEndpoints`, `PingCount`, `OutputCsv`                                                                                       | Target endpoints.           | CSV connectivity summary.      |
| Trace Multi Hop          | Perform multi-hop traceroute-style path checks.             | `Hosts`, `OutputCsv`                                                                                                                    | Target hosts.               | CSV hop paths.                 |

## Examples

### Test VPN Connectivity
Validate tunnel health against internal hosts and TCP endpoints.

```powershell
pwsh ./windows/network/test-vpn-connectivity.ps1 -Hosts @('10.0.0.5','10.0.1.10') -TcpEndpoints @('10.0.0.5:443') -PingCount 3 -OutputCsv vpn-health.csv
```

```
Host,Reachable,PingAvgMs,Tcp443Open
10.0.0.5,True,22,True
10.0.1.10,False,0,False
```

### Snapshot Socket Exposure
Export current listening sockets with owning processes.

```powershell
pwsh ./windows/network/snapshot-socket-exposure.ps1 -IncludeTcp -IncludeUdp -OutputCsv sockets.csv
```

```
Protocol,LocalAddress,LocalPort,ProcessName,Pid
TCP,0.0.0.0,3389,svchost.exe,1200
UDP,192.168.1.50,53,dns.exe,950
```

### Monitor Bandwidth Usage
Capture interface throughput for two minutes.

```powershell
pwsh ./windows/network/monitor-bandwidth-usage.ps1 -IntervalSeconds 5 -DurationSeconds 120 -OutputCsv bandwidth.csv
```

```
Timestamp,Interface,InboundMbps,OutboundMbps
2024-10-15T10:00:00Z,Wi-Fi,2.3,1.1
2024-10-15T10:00:05Z,Wi-Fi,8.4,3.2
```

### Test Website PHP Usage
Inspect only the URLs you provide; this command does not probe common PHP, login, or administrator paths. `NotObserved` is not proof that PHP is absent behind a cache, CDN, or suppressed header.

```powershell
pwsh ./windows/network/test-website-php-usage.ps1 -InputFile ./sites.csv
```

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Linux Toolkit Modules](../../linux/README.md)
