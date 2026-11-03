# Windows Utils Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Helper utilities that support incident collection, logging, compression, and shortcut registration for the broader toolkit.

## Tools

| Tool                             | Purpose                                                                                 | Key Parameters                                                                                                                                                                               | Inputs                                     | Outputs                                          |
| -------------------------------- | --------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------ | ------------------------------------------------ |
| Collect Incident Bundle          | Package host artifacts for investigation.                                               | `OutputDirectory`, `ManifestJson`, `ManifestCsv`, `LookbackHours`, `MaxItems`                                                                                                                | Local logs, system data.                   | Directory of collected evidence.                 |
| Compare Directory Hash           | Compare hashes between two directories.                                                 | *(none)*                                                                                                                                                                                     | Two directory paths (interactive prompts). | Console diff summary.                            |
| Extract Zip Advanced             | Extract ZIPs with filtering/flattening options.                                         | `ZipPath`, `Destination`, `Filter`, `Flatten`, `LogFile`                                                                                                                                     | ZIP archive.                               | Extracted files and optional log.                |
| Find Large Files                 | List files above a size threshold.                                                      | `Path`, `MinSizeMB`, `OutputCsv`                                                                                                                                                             | Files under a path.                        | CSV large file list.                             |
| Parse Windows EventLog           | Parse specific Event Logs and IDs.                                                      | `LogName`, `EventIds`, `OutputCsv`                                                                                                                                                           | Windows Event Logs.                        | CSV parsed events.                               |
| Stamp Codebase Headers           | Rewrite supported script headers with standard build metadata.                          | `RootPath`, `ToolName`, `Extensions`, `PassThru`                                                                                                                                             | PowerShell and shell scripts.              | Updated headers and optional summary.            |
| Register Windows Command Aliases | Register friendly aliases for suite scripts.                                            | `PersistProfile`, `Force`                                                                                                                                                                    | Current PowerShell session/profile.        | Aliases and optional profile update.             |
| Shared Windows Console Formatter | Standardize banners, sections, progress, timestamped log output, and header generation. | *(internal helper)*                                                                                                                                                                          | Other Windows scripts.                     | Consistent console output and metadata stamping. |
| System Health Check              | Run quick health assessment across subsystems.                                          | `CheckCpu`, `CheckMemory`, `CheckDisk`, `CheckServices`, `CheckEventLog`, `CheckNetwork`, `CheckUpdates`, `DiskSpaceThreshold`, `MemoryThreshold`, `CpuThreshold`, `OutputHtml`, `OutputCsv` | Local system counters and logs.            | HTML/CSV health report.                          |

## Examples

### GUID and Random Data Generators

Dot-source `generators.ps1` to load the functions into your PowerShell 7+ session.
Running the file with `-File` only loads functions in that child process.

```powershell
. ./windows/utils/generators.ps1
New-SpsGuid                                      # Random UUID v4
New-SpsGuid -Version 5 -Name 'www.example.com'     # Stable DNS-namespace UUID
New-SpsGuid -Seed 'test-42' -Count 3 -Format N     # Reproducible v4 fixtures
New-SpsGuid -Version 7 -Seed 42 -Timestamp '2026-01-01T00:00:00Z'
[guid]::Empty | New-SpsGuid -Format B              # Format an existing GUID
New-SpsRandomData -Kind Hex -Length 32            # 32 random bytes as 64 hex digits
New-SpsRandomData -Kind Base64Url -Length 32      # Unpadded URL-safe token
New-SpsRandomData -Kind String -Alphabet '0123456789' -Length 8 -Seed 42
New-SpsRandomData -Kind Integer -Minimum -10 -Maximum 11 -Count 20 -Seed 42
New-SpsRandomData -Kind Choice -Values 'red','green','blue' -Count 5 -Seed 42
Get-Help New-SpsGuid -Full
Get-Help New-SpsRandomData -Full
```

GUID versions 3, 4, 5, and 7 support `D`, `N`, `B`, `P`, `X`, and `URN` text
formats plus `-Uppercase`. Name-based versions use an exact UTF-8 name and a
namespace GUID; names are case-sensitive and are not Unicode-normalized. The
default namespace is DNS. UUID layouts and name hashing follow
[RFC 9562](https://www.rfc-editor.org/rfc/rfc9562.html).

Random data kinds are `Bytes`, `Hex`, `Base64`, `Base64Url`, `String`, `Integer`,
`Double`, `Boolean`, and `Choice`. Integers include `Minimum` and exclude `Maximum`;
doubles are in `[0, 1)`. Choices sample supplied objects with replacement.
`Length` measures bytes for encoded formats and characters for strings.

Omitting `Seed` uses the OS cryptographic random source. Supplying a seed (even
`0` or an empty string) starts a reproducible stream for each call. Seeded output
is intended for fixtures, not secrets. The stream uses SHA-256 over UTF-8 seed
bytes, a zero separator, and an eight-byte big-endian counter starting at zero.
Identical arguments reproduce the sequence without changing global random state.
Seeded v7 also requires a timestamp. V7 values within the same millisecond are
not guaranteed to sort by generation order. V3/v5 repeat for the same name and
namespace even when `Count` exceeds one.

### Collect Incident Bundle
Capture host artifacts into a single directory.

```powershell
pwsh ./windows/utils/collect-incident-bundle.ps1 -OutputDirectory output/collect-incident-bundle -LookbackHours 72 -MaxItems 200
```

```
Collected logs, processes, network, and autoruns into output/collect-incident-bundle
```

### Register Windows Command Aliases
Load shortcut commands for the suite and persist them.

```powershell
pwsh ./windows/utils/register-windows-command-aliases.ps1 -PersistProfile
```

```
Registered aliases: wss, wsr, wib, whf, wlogons, wdns, wsocket, wstartup
```

### Stamp Codebase Headers
Apply the standard header block and build metadata to supported scripts.

```powershell
pwsh ./windows/utils/stamp-codebase-headers.ps1 -WhatIf
```

```
Scanned repository scripts and reported pending header updates
```

### System Health Check
Run core health checks with CSV output.

```powershell
pwsh ./windows/utils/system-health-check.ps1 -OutputCsv health.csv
```

```
CPU: OK | Memory: OK | Disk: Warning (15% free)
Health report saved to health.csv
```

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Linux Toolkit Modules](../../linux/README.md)
