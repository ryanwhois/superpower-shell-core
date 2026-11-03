# Repository Review

This review records the 3 October 2026 development milestone, before the private-tool extraction. See the [public-release review](./public-release-review.md) for the current distribution boundary. It covers the command catalog, native workbench, documentation, deterministic tests, and packaging contracts. Counts exclude generated build output. Installer and package-builder entry points are not counted as SPS operational commands.

## Historical Inventory Before Private-Tool Extraction

| Repository Area | Verified Count | Documentation | Notes |
| --- | ---: | ---: | --- |
| Windows operational commands | 139 PowerShell scripts in 22 categories | Platform and category READMEs | Includes performance evidence, guarded operations, encryption, generators, and peripheral workflows. |
| Linux operational tools | 38 Bash scripts in 11 categories | 12 authored READMEs | Triage, package posture, system auditing, detection, hardening, forensics, purple validation, authorized recon, and Kali support. |
| Installation and packaging | CLI, standalone tools, WinUI, and Linux package families | Packaging guides | Independent build and acceptance requirements. |
| Authored documentation | 25 top-level Markdown pages | Generated static site | Includes the guided workbench and prioritized project roadmap. |
| Test suite | 22 deterministic suites in the manifest | Test README | Separate environment and package-acceptance tiers remain opt-in. |

## Findings and Implemented Improvements

The initial deterministic run passed 14 of 20 suites. The failures were traceable to performance-tool startup contracts, stale catalog counts and test expectations, missing parameter documentation, and an unclassified existing test. These findings motivated the current milestone alongside the operator-facing changes.

| Finding | Improvement |
| --- | --- |
| Parameter names alone forced every input into a text field. | Static descriptors drive required labels, switch/Boolean choices, allowed values, descriptions, and default-expression hints. |
| Literal `true`/`false`, empty values, and trailing-backslash paths could change meaning or fail during dispatch. | Typed argument construction, explicit token grammar, and actual child-process regression tests. |
| Cancel was initialized before its token source; asynchronous completion used mutable selection. | Initialize run context first, freeze inputs, retain original identity, and drain process streams during cancellation. |
| CLI banners contaminated JSON output used by the desktop app. | JSON discovery suppresses decorative output while retaining runtime initialization. |
| Dense filters displaced the command list in narrow windows. | Compact always-visible search/category controls and collapsible quick access. |
| Advanced arguments inherited a read-only output style. | An explicitly editable single-line argument field with inline validation. |
| History lacked a reusable configuration and portable result handoff. | Restore a prior form without executing it; export the displayed completed run as JSON. |
| Fixed light colors conflicted with native theme expectations. | Native color resources for light, dark, and Windows contrast themes. |
| Performance scripts calculated output paths before package-aware initialization. | Shared runtime startup and output resolution for source and packaged execution. |

See the [guided command workbench](./command-workbench.md) for usage and the [project roadmap](./project-roadmap.md) for prioritized follow-up work. Compilation, deterministic tests, native UI checks, and release acceptance are reported separately; passing one is not evidence for all four.

## Windows and Linux Capability Parity

| Capability | Windows | Linux | Status |
| --- | --- | --- | --- |
| Quick triage | `run-windows-quick-triage.ps1` | `run-linux-quick-triage.sh` | Matched concept. |
| Suite orchestration | `run-windows-security-suite.ps1` | `run-linux-security-suite.sh` | Matched concept. |
| Report generation | `generate-windows-security-report.ps1` | `generate-linux-security-report.sh` | Matched concept. |
| Host facts | `system/collect-host-facts.ps1` | `utils/collect-host-facts.sh` | Matched capability, different category. |
| Incident bundle | `utils/collect-incident-bundle.ps1` | `forensics/collect-incident-bundle.sh` | Matched capability, different category. |
| Socket exposure | `network/snapshot-socket-exposure.ps1` | `network/snapshot-socket-exposure.sh` | Matched concept. |
| DNS posture | `audit-dns-client.ps1` and `test-dns.ps1` | `audit-dns-resolver.sh` | Windows adds a separate reachability test. |
| Network anomaly hunt | `system/hunt-network-anomalies.ps1` | `detection/hunt-network-anomalies.sh` | Matched capability, different category. |
| Recent executable scan | `system/scan-recent-executables.ps1` | `detection/scan-recent-executables.sh` | Matched capability, different category. |
| Software inventory and upgrade audit | PowerShell software module | Bash software module | Matched workflow. |
| Cleanup planning and guarded execution | PowerShell software module | Bash software module | Matched workflow. |
| Package-source posture | `audit-package-sources.ps1` | `audit-third-party-repos.sh` | Matched platform-native concept. |
| Purple validation | Private companion | Private companion | Withheld from core after this milestone. |
| Authorized recon | `windows/recon/` | `linux/recon/` | Matched category with different runtime implementations. |

## Intentional Platform Differences

- Windows has broader host-management coverage: cloud inventory, backup, Defender, Registry, Windows Update, Bluetooth, services, performance, and cleanup are Windows-specific surfaces.
- Linux adds Kali bootstrap and package-profile workflows that do not have a direct Windows equivalent.
- Scheduled-task handling is management and reliability oriented on Windows; Linux scheduled-activity coverage is audit oriented.
- Equivalent capabilities sometimes live in different categories because the native operating-system concepts differ.

These differences should remain visible rather than being presented as full parity.

## Documentation Findings Addressed

- Replaced the manually duplicated HTML/JSON portal with a Markdown-driven static generator.
- Removed stale inventory counts and statements tied to an older execution environment.
- Consolidated installation and packaging guidance after removing the top-level `installer/` folder.
- Replaced broken and overly broad PowerToys and Windows integration examples with focused SPS-first guidance.
- Added a locked documentation dependency model, a static build, local search, dead-link checking, and a Pages workflow.
- Documented the private-repository/public-Pages visibility boundary.

## Remaining Operational Boundaries

- Windows runtime checks do not prove Linux host behavior; Bash syntax and package-build checks should run through WSL or Linux CI.
- WinUI compilation and packaging require the Windows/.NET toolchain; signing and real deployment remain separate gates.
- A local static build does not prove GitHub Pages settings, account-plan eligibility, DNS, or deployed-site behavior.
- Documentation inventory counts are snapshots. Recalculate them when commands or categories change.
