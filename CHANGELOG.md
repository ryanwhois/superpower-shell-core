# Changelog

Notable changes to Superpower Shell are documented here. Versions follow semantic versioning.

## Unreleased

## 1.5.1 - 2026-12-15

- Match informational icons to the Workbench blue, use amber for warnings and keep error output distinct.

## 1.5.0 - 2026-12-15

- Restore SuperPowerShell branding and add Privacy and Storage with a persistent usage recording switch.

## 1.4.2 - 2026-12-15

- Make saved local data paths clickable in completed Workbench results and history. Preserve Unicode and remove terminal formatting from both command streams.

## 1.4.1 - 2026-12-15

- Align the header with the command sidebar and guard against committing local run data.

## 1.4.0 - 2026-12-15

- Add on-demand GitHub release checks and checksum-verified portable Workbench installation.
- Give More Actions full menu labels and improve investigation, statistics and results layouts.

## 1.3.1 - 2026-12-15

- Consolidate command categories into a single two-column picker with taller, spaced tags and keep Quick Access available in narrow windows.

## 1.3.0 - 2026-12-15

- Show the installed desktop version in the title bar and synchronize product versions automatically.
- Report effective firewall and Defender state, classify optional WinRM separately, and handle PowerShell 7 ping results.

### Added

- Windows desktop local investigations with streamed progress, retained cancellation results, offline evidence previews and saved-run comparisons.
- File ownership receipts for CLI installations, content verification for file backups, and scoped cloud inventory.
- Structured software maintenance plans and commit-based package candidate verification.
- Searchable command titles, compact workbench cards, an SPS app icon and blue selection highlighting.
- Local command usage statistics and an ordered desktop event journal alongside debug logs.
- Filename extension completion in typed workbench file fields.
- A passive website PHP-usage scanner with per-URL evidence, confidence levels, CSV/JSON reports, and a loopback-only behavioural test.
- Guided WinUI parameter forms with static type, required-field, allowed-value, help, and default-expression metadata.
- Copyable PowerShell command previews and a WhatIf option for commands declaring ShouldProcess support.
- Configuration restoration from completed run history and native JSON result export.
- A command-workbench guide and prioritized product roadmap.

### Fixed

- Suppressed repeated startup banners in desktop runs and reported fresh declared output artifacts.
- Made Find Empty Folders report zero matches and incomplete scans. Added progress and a two-minute desktop deadline to Bluetooth inventory.
- Preserved literal Boolean-looking text, explicit empty arguments, and trailing-backslash Windows paths through command dispatch.
- Enabled cancellation before entering the busy state and preserved original command identity across asynchronous completion.
- Preserved exact tool exit codes through the module, CLI wrapper, and desktop process bridge.
- Made advanced arguments editable and cleared stale arguments when changing commands.
- Kept CLI discovery JSON free of terminal banners and resolved source locations against the actual toolkit.
- Reduced browser crowding, adopted native theme colors, and made double-click open configuration.
- Corrected scalar XAML spacing values that could compile but fail when the native window loaded.
- Repaired performance-tool runtime initialization, package-aware output defaults, and baseline test-suite contracts.

## 1.2.0 - 2026-08-20

### Added

- A Windows x64 standalone-tools ZIP with 113 EXE entrypoints, one pinned portable PowerShell 7.6.5 runtime, catalog integrity validation, Local AppData output defaults, and launcher diagnostics.
- A deterministic native-launcher builder with offline runtime input, release signing gates, RFC 3161 timestamping, and package provenance metadata.
- Package-aware command/output resolvers and emitted PowerShell wrappers for standalone command aliases.
- A reusable .NET monitoring library with asynchronous local logging, opt-in Sentry delivery, privacy-safe breadcrumbs, lifecycle exception capture, and behavioral tests.
- A reusable Windows peripheral module with PnP, driver, service, and event diagnostics plus guarded exact-device reset, enable, hardware-rescan, and HID-service repair commands.

### Changed

- WinUI diagnostics now use injected monitoring contracts and preserve command arguments, stdout, and stderr outside remote telemetry.
- The WinUI build helper and solution use the intended x64 target for reliable command-line builds.
- All SPS-discoverable Windows scripts establish strict, terminating startup behavior before loading the shared runtime and resolve omitted outputs after runtime initialization.

### Removed

- The ad hoc PowerShell Pro Tools package definition and committed Bluetooth reset EXE.

## 1.1.0 - 2026-08-03

### Added

- Task-backed CLI progress with determinate and indeterminate states, completion, and failure rendering.
- `sps status`, update checks, and installer-managed uninstall workflows.
- A repository-level `VERSION` source of truth and release consistency validation.
- Versioned Windows CLI, WinUI 3, and Linux packages with SHA-256 checksums.

### Changed

- Separated the script-installable Windows CLI package from the self-contained WinUI 3 application package.
- Updated installer, packaging, CLI, progress, and release documentation for version 1.1.0.
- Derived installed module test paths from the manifest version instead of hardcoding a release directory.

### Removed

- Temporary top-level spinner probe scripts that were superseded by automated progress tests.
