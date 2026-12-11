# Windows Sysclean Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

File hygiene utilities to surface clutter, stale data, and risky leftovers across Windows hosts. Outputs are tuned for CSV review and cleanup planning.

## Tools

| Tool                     | Purpose                                            | Key Parameters                                     | Inputs                    | Outputs                          |
| ------------------------ | -------------------------------------------------- | -------------------------------------------------- | ------------------------- | -------------------------------- |
| Find Broken Shortcuts    | Locate `.lnk` files that point to missing targets. | `RootPath`, `OutputCsv`                            | Filesystem scan.          | CSV of broken shortcuts.         |
| Find Duplicate Files     | Identify duplicates by hash within a path.         | `RootPath`, `OutputCsv`                            | Files under root.         | CSV duplicate groups.            |
| Find Empty Folders       | List empty directories for cleanup.                | `RootPath`, `OutputCsv`                            | Directory tree.           | CSV empty folder list.           |
| Find Large Files By Type | Show the largest files filtered by extension.      | `RootPath`, `Extensions`, `MinSizeMB`, `OutputCsv` | Files under root.         | CSV of large files by type.      |
| Find Large Folders       | Summarize folders exceeding a size threshold.      | `RootPath`, `MinSizeMB`, `OutputCsv`               | Directory tree.           | CSV folder sizes.                |
| Find Old Files           | Flag files older than a threshold.                 | `RootPath`, `DaysOld`, `OutputCsv`                 | Filesystem timestamps.    | CSV aging files.                 |
| Find Unused AppData      | Surface stale AppData content.                     | `DaysOld`, `OutputCsv`                             | User AppData directories. | CSV stale items.                 |
| Scan Recycle Bin         | Enumerate recycle bin contents for review.         | `OutputCsv`                                        | Recycle Bin entries.      | CSV recycle bin listing.         |
| Scan Temp Folders        | Inventory temp directories for cleanup.            | `OutputCsv`                                        | %TEMP% locations.         | CSV temp files.                  |
| Sysclean Report          | Build a consolidated sysclean report.              | `OutputReport`                                     | Prior sysclean outputs.   | Markdown/HTML-style report file. |

## Examples

### Find Empty Folders

Choose a specific directory to keep the scan bounded. From the repository root, for example:

```powershell
pwsh ./windows/sysclean/find-empty-folders.ps1 -RootPath "$HOME\Documents" -OutputCsv empty-folders.csv
```

The command prints matching paths, the total and the CSV location. A completed scan with zero matches writes a CSV containing only the `FullName` header. If entries could not be read, the warning identifies the scan as incomplete.

### Find Duplicate Files
Quickly spot duplicate content under a user profile.

```powershell
pwsh ./windows/sysclean/find-duplicate-files.ps1 -RootPath "C:\Users\Alice" -OutputCsv duplicates.csv
```

```
GroupId,Hash,Path
1,ABCD1234,...,C:\Users\Alice\Pictures\photo1.jpg
1,ABCD1234,...,C:\Users\Alice\OneDrive\photo1.jpg
```

### Find Large Folders
Summarize space-heavy folders above 500 MB.

```powershell
pwsh ./windows/sysclean/find-large-folders.ps1 -RootPath "C:\Users\Alice" -MinSizeMB 500 -OutputCsv big-folders.csv
```

```
Folder,SizeMB
C:\Users\Alice\Videos,12450
C:\Users\Alice\Downloads,2150
```

### Sysclean Report
Combine findings into a single review artifact.

```powershell
pwsh ./windows/sysclean/sysclean-report.ps1 -OutputReport sysclean-summary.md
```

```
Report written: sysclean-summary.md
Sections: duplicates, large files, temp, recycle bin
```

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Linux Toolkit Modules](../../linux/README.md)
