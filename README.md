# Superpower Shell

See [Installation, Builds, and Releases](INSTALLATION.md) for independent CLI, autocomplete, UI, standalone and Linux setup. Linux investigation entry points include `run-linux-security-suite`, `run-linux-quick-triage`, `generate-linux-security-report`, `bootstrap-kali-toolkit`, and `authorized-surface-map`.

[![Validate PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run CI Smoke Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)
[![Check Documentation](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/docs-check.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/docs-check.yml)

**Inspect systems, investigate problems, review evidence, and carry out deliberate maintenance across Windows and Linux.**

Superpower Shell (SPS) combines PowerShell 7+ and Bash tools for host inventory, software and package review, network diagnostics, defensive assessment, incident collection, and authorised reconnaissance. Run a single script for a specific question, use a task runner for repeatable collection, or explore the Windows command catalog through the `sps` CLI or WinUI desktop workbench.

The toolkit connects inspection with follow-up: collect structured evidence, compare snapshots, build a plan, review the proposed actions, and explicitly execute supported changes. JSON and CSV outputs make the results usable outside the terminal; report generators turn suite artifacts into readable summaries.

The source version is **1.2.0**, defined in [`VERSION`](./VERSION). Windows CLI, standalone EXE, WinUI 3, and Linux packages have separate builders. See the [changelog](./CHANGELOG.md) and [release process](./docs/release-process.md); a package builder in this repository does not imply a published, signed release is available.

[Quick Start](#quick-start) · [Capabilities](#what-you-can-do) · [Usage Methods](#choose-how-to-use-it) · [Workflow Examples](#workflow-examples) · [Documentation](#documentation)

## What You Can Do

| Area | Functionality | Typical Question | Guide |
| --- | --- | --- | --- |
| Host And Service Posture | Host facts, installed software, startup persistence, suspicious-process checks, service state, and security baselines. | What is running, what starts automatically, and what changed? | [Windows System](./windows/system/README.md) · [Linux System](./linux/system/README.md) |
| Software And Packages | Installed-program inventory, package source audits, upgrade candidates, cleanup plans, and selected cleanup execution. | Which software needs attention, and what would an upgrade or cleanup involve? | [Windows Software](./windows/software/README.md) · [Linux Software](./linux/software/README.md) |
| Network And Web Diagnostics | DNS, HTTP endpoint tests, socket exposure, bandwidth, VPN checks, route tracing, and website PHP indicators. | Why is connectivity failing, what is listening, and what does a website expose? | [Windows Network](./windows/network/README.md) · [Linux Network](./linux/network/README.md) |
| Defensive Assessment And Hardening | Firewall posture, Defender management, permissions, privilege assignments, remote-management exposure, and encryption readiness. | Where are the configuration gaps, and which changes need review? | [Windows Security](./docs/windows-security-toolkit.md) · [Linux Security](./docs/linux-security-toolkit.md) |
| Detection And Incident Collection | Event and failed-logon review, recent executable checks, network anomaly hunting, incident bundles, Linux persistence audits, and timeline seeds. | What evidence can I collect for troubleshooting or incident review? | [Windows Events](./windows/events/README.md) · [Linux Detection](./linux/detection/README.md) · [Linux Forensics](./linux/forensics/README.md) |
| Performance Investigation | Bounded system/process sampling, a live dashboard, ranked operation plans, guarded actions, and before/after comparisons. | What is causing pressure, and did a chosen intervention improve it? | [Performance Workflow](./docs/windows-performance-investigation.md) |
| Windows Operations | Backup readiness and inventory, update history and policy, scheduled-task health and drift, Bluetooth posture, and peripheral diagnostics. | Are backups, updates, scheduled jobs, and devices behaving as expected? | [Windows Modules](./windows/README.md) |
| Cloud Review | AWS, Azure, and GCP inventory and audit helpers, plus cross-provider collection workflows. | Which resources, identities, storage settings, and tags should I review? | [Cloud Module](./windows/cloud/README.md) |
| Authorised Reconnaissance | DNS enumeration, HTTP fingerprinting, TLS review, and scoped surface mapping; optional active probes require the tool's explicit controls. | What can be observed about an approved target? | [Windows Recon](./windows/recon/README.md) · [Linux Recon](./linux/recon/README.md) |
| Orchestration And Reporting | Quick triage, broader security suites, task scheduling, artifact manifests, reports, and snapshot comparisons. | How do I repeat a collection and hand over the results? | [Windows Tasks](./windows/tasks/README.md) · [Linux Tasks](./linux/tasks/README.md) |

Windows and Linux share workflow concepts, but their tools, dependencies, privileges, and output schemas differ. Hardware, registry, Defender, WinUI, and Windows task features are Windows-specific. Linux collectors use Linux facilities and should run in a suitable Linux or WSL environment.

## Choose How To Use It

| Method | Use It For | Start Here |
| --- | --- | --- |
| Direct PowerShell Or Bash Script | A known task, automation, or close review of the exact implementation and parameters. | `pwsh ./windows/<category>/<tool>.ps1` or `bash ./linux/<category>/<tool>.sh` |
| SPS CLI | Discovering and running Windows tools from a shell, with search, help, category browsing, and JSON catalog output. | [CLI Guide](./windows/cli/README.md) |
| WinUI Desktop Workbench | Searching commands, completing typed forms, previewing invocations, and reviewing run history and results. | [Workbench Guide](./docs/command-workbench.md) |
| Standalone Windows EXEs | Portable Windows use with a bundled PowerShell runtime and package integrity checks. Keep the extracted folder intact. | [Standalone Tools](./docs/standalone-tools.md) |
| Task Runners | Bounded triage or broader collections that coordinate multiple commands and record their outcomes. | [Cross-Platform Workflows](./docs/cross-platform-toolbox.md) |

The installer deploys the toolkit and selected integrations. It is a setup method; the CLI, workbench, EXEs, and direct scripts are ways to operate it.

```mermaid
flowchart TD
    Direct["Direct PowerShell Scripts"] --> Scripts["Windows Core Scripts"]
    CLI["SPS CLI"] --> Catalog["Discovered Windows Catalog"]
    UI["WinUI Workbench"] --> Backend["SPS Backend"]
    Backend --> Catalog
    Catalog --> Scripts
    EXE["Standalone EXE Launchers"] --> Bundled["Bundled Scripts And Runtime"]
    Scripts --> Output["Command Results And Artifacts"]
    Bundled --> Output
    Bash["Direct Bash Scripts"] --> Linux["Linux Core Scripts"]
    Linux --> Output
```

The Windows interfaces reuse the underlying command implementations. They retain the scripts' parameter validation, required privileges, prerequisites, and confirmation controls. The workbench makes configuration easier; the standalone package supplies a portable runtime.

## Quick Start

From a checkout of this repository, use PowerShell 7 to browse the Windows catalog without installing it:

```powershell
pwsh ./windows/cli/sps.ps1 list
pwsh ./windows/cli/sps.ps1 search inventory
pwsh ./windows/cli/sps.ps1 help collect-host-facts
```

For regular shell use, install the current-user CLI:

```powershell
pwsh ./windows/cli/install-sps.ps1
```

Open a new PowerShell 7 session, then:

```powershell
sps doctor
sps list network
sps help collect-host-facts
sps collect-host-facts
```

Run `sps` alone for the dashboard. Short names and category-qualified names are supported, for example `sps system/collect-host-facts`. Tool parameters are forwarded to the selected script.

`sps status` shows version, installation, and cached release information. `sps update` refreshes the release check; it does not install an upgrade. Use `sps list --json` or `sps status --json` when another program needs structured discovery output.

On Linux or WSL, start with Bash:

```bash
bash ./linux/tasks/run-linux-quick-triage.sh --output-dir output/run-linux-quick-triage
```

Review the [canonical disclaimer](./docs/disclaimer.md) and each command's help before collecting operational data or making changes. Platform tools can require additional utilities, cloud authentication, or elevated privileges; see the module guides.

## Workflow Examples

### Collect Evidence And Produce A Report

Use a targeted command for one question, quick triage for a bounded snapshot, or the security suite for a broader collection. Suite manifests record completed, failed, and skipped steps so a report can be interpreted alongside collection status.

```mermaid
flowchart TD
    Question["Operational Question"] --> Choice{"Collection Scope"}
    Choice --> Focus["One Targeted Tool"]
    Choice --> Quick["Quick Triage"]
    Choice --> Suite["Security Suite"]
    Focus --> Evidence["JSON And CSV Evidence"]
    Quick --> Evidence
    Suite --> Evidence
    Suite --> Manifest["Step Status Manifest"]
    Evidence --> Review["Operator Review Or Compatible Comparison"]
    Evidence --> Report["Suite Report Generator"]
    Manifest --> Report
    Report --> Review
```

The report generator consumes compatible suite artifacts. Individual commands and quick triage can be reviewed directly; their files are not automatically interchangeable with every report or comparison tool.

```powershell
# Windows: collect the suite, then summarise its artifacts.
pwsh ./windows/tasks/run-windows-security-suite.ps1 -OutputDirectory ./output/run-windows-security-suite
pwsh ./windows/tasks/generate-windows-security-report.ps1 -InputDirectory ./output/run-windows-security-suite
```

```bash
# Linux: collect the suite, then summarise its artifacts.
bash ./linux/tasks/run-linux-security-suite.sh --output-dir output/run-linux-security-suite
bash ./linux/tasks/generate-linux-security-report.sh --input-dir output/run-linux-security-suite
```

Reports are generated operational output. The documentation portal is a separate website built from authored guides; collection results are not automatically published to it.

### Review Software Before Applying Cleanup

The Windows workflow combines installed-program inventory and package-upgrade findings into a plan containing action IDs, risk labels, reasons, and command previews. Review those actions before invoking the separate execution tool.

```mermaid
flowchart TD
    Inventory["Installed-Program Inventory"] --> Plan["Cleanup Plan"]
    Upgrades["Package Upgrade Audit"] --> Plan
    Sources["Package Source Audit"] --> Review["Operator Review"]
    Plan --> Review
    Review --> Decision{"Action Selected?"}
    Decision -->|No| Keep["Retain Findings"]
    Decision -->|Yes| Execute["Explicit Cleanup Execution"]
    Execute --> Verify["Repeat Relevant Inventory Or Audit"]
    Verify --> Inventory
```

```powershell
pwsh ./windows/software/invest-installed-programs.ps1
pwsh ./windows/software/audit-package-sources.ps1
pwsh ./windows/software/audit-package-upgrades.ps1
pwsh ./windows/software/plan-software-cleanup.ps1
```

These commands collect findings and create a plan using the standard output locations. Planning does not apply the proposed actions. See the [software module](./windows/software/README.md) for execution parameters, action selection, and registry-change controls.

### Investigate Performance And Compare Results

The performance tools connect system/process measurements with ranked operation proposals and subsequent measurement. The comparison reports metric deltas; workload and sampling conditions still matter when interpreting improvement.

```mermaid
flowchart TD
    Before["Baseline Evidence"] --> Plan["Ranked Operation Plan"]
    Plan --> Review{"Review A Proposed Action"}
    Review -->|Defer| Observe["Collect More Evidence"]
    Observe --> Before
    Review -->|Preview| Preview["WhatIf Invocation"]
    Preview --> Decision{"Proceed?"}
    Decision -->|No| Observe
    Decision -->|Explicit Execution| Action["Guarded Operation"]
    Action --> After["New Evidence Window"]
    Before --> Compare["Before And After Comparison"]
    After --> Compare
```

```powershell
pwsh ./windows/performance/collect-performance-evidence.ps1 -DurationSeconds 180 -IntervalSeconds 3
pwsh ./windows/performance/new-performance-operation-plan.ps1
pwsh ./windows/performance/monitor-performance-dashboard.ps1 -IntervalSeconds 5 -DurationSeconds 180
```

These examples collect evidence, create a plan, and show live metrics. The separate operation tool provides preview and execution controls. See the [performance workflow](./docs/windows-performance-investigation.md) for action selection and compatible before/after inputs.

### Inspect Website PHP Indicators

Supply URLs directly, a text file with one URL per line, or a CSV containing a `Url` column:

```powershell
pwsh ./windows/network/test-website-php-usage.ps1 -InputFile ./sites.csv
```

The tool requests the supplied HTTP(S) URLs, follows configured redirects, and looks for PHP-related headers, cookies, URL paths, error text, and CMS markers. It writes CSV and JSON with verdicts, evidence, HTTP status, and errors. It does not enumerate hidden application paths. `NotObserved` means no tested indicator was seen; it cannot establish the server-side implementation.

### Configure Commands In The Desktop Workbench

Extract the complete portable Windows x64 ZIP and open `SuperpowerShell.UI.exe` with PowerShell 7 installed. Choose **Investigate This PC** for a guided local collection, or search for a single command by its display title or script name. For example, **Find Empty Folders** runs `find-empty-folders`. The workbench shows the script path and a copyable PowerShell invocation before execution. It includes required-field feedback, constrained choices, invocation preview, pins, session history, cancellation, and JSON result export. Commands supporting PowerShell's `ShouldProcess` expose a `-WhatIf` preview option.

```mermaid
stateDiagram-v2
    [*] --> Browse
    Browse --> Configure: Select Command
    Configure --> Configure: Edit Parameters
    Configure --> Preview: Inspect Invocation
    Preview --> Configure: Revise Inputs
    Preview --> Running: Choose Run
    Running --> Results: Process Completes
    Running --> Results: Process Stops After Cancel
    Results --> Configure: Restore Configuration
    Results --> Exported: Save JSON
    Exported --> Browse: Choose Another Command
```

Selecting or double-clicking a command opens its configuration. Running it requires the Run action. Cancellation requests process termination and cannot undo changes already made by the script. Follow the [workbench guide](./docs/command-workbench.md) for launch instructions, prerequisites, and keyboard navigation.

## Outputs And Integration

| Output Or Interface | Use |
| --- | --- |
| JSON | Structured findings, report envelopes, suite manifests, plans, and comparisons. Schemas are command-specific. |
| CSV | Tabular inventories, metrics, findings, and comparisons for spreadsheet or data-processing workflows. |
| Markdown Reports | Readable summaries generated from supported suite artifacts. |
| CLI JSON Discovery | Command/category listings and status for tooling that needs the Windows catalog. |
| Explicit Output Parameters | Select a destination or pass compatible artifacts between separate workflow stages. |

Source-checkout tools normally write beneath `./output/<tool-name>/`. Standalone Windows EXEs default to `%LOCALAPPDATA%\SuperpowerShell\output\<tool-name>\`. An absolute `SPS_OUTPUT_ROOT` can select another root, while explicit output parameters take precedence. See [Generated Output Conventions](./docs/output-conventions.md).

Operational artifacts can contain hostnames, accounts, paths, network details, and collected logs. Review them before sharing. The source checkout's `output/` directory is ignored by Git.

## Public Core And Private Tools

This is the original **private development repository**. Its current tree contains the administration, defensive assessment, and authorised reconnaissance core. Earlier Git history also contains tooling and generated material withheld from public distribution.

A separate public destination, [superpower-shell-core](https://github.com/ryanwhois/superpower-shell-core), has been created. Creating that repository does not complete the source migration or establish release readiness. Publication requires an approved snapshot, fresh validation, and new Git history.

| Component | Role | Distribution Boundary |
| --- | --- | --- |
| Core Toolkit | Administration, diagnostics, defensive assessment, reporting, and scoped reconnaissance. | Ordinary catalog and core package builders. |
| Private Companion | Windows/Linux purple-team telemetry validation, restricted-red workflows, and supporting evidence helpers. | Separate private checkout; excluded from the ordinary core catalog and packages. |
| Development Adapters | Explicitly connect a trusted companion checkout to a source-mode SPS environment. | Requires extension opt-in; packaged core distributions disable private extensions. |

The private tools were separated because their intended scope, operational limits, and distribution controls require further review. They are optional development capabilities; core triage and security-suite workflows do not depend on them. Their separation also prevents routine core installation from accidentally including private source or evidence.

The companion has its own repository and history. It is not a submodule or nested checkout inside the core. Private discovery requires an explicit `SPS_EXTENSION_ROOT`; the companion adapters use `SPS_CORE_ROOT`. See [Private Tools And Development Setup](./docs/private-tools.md) for the contract.

**Keep this original repository private.** Removing current files does not remove historical copies. Follow the [public-release review](./docs/public-release-review.md) when preparing the successor.

## Responsible Use And Change Controls

Read the complete [Responsible Use, Authorization, Warranty, And Liability Disclaimer](./docs/disclaimer.md) and [Responsible Use And Safety Policy](./docs/responsible-use.md).

Many tools inspect and report; others can generate network traffic, change configuration, remove data, or affect running services and devices. Use command help to establish the behaviour and requirements of the specific operation. Supported controls include `-PlanOnly`, `-WhatIf`, `-Execute`, `-Force`, and command-specific confirmation tokens; these flags have different meanings and are not universally available.

Cloud tools use the operator's configured provider authentication and permissions. The CLI, desktop app, and portable launchers do not grant additional privileges.

## Installation

See the [complete installation, build, and release guide](./INSTALLATION.md) for package selection, autocomplete, independent UI installation, upgrades, signing, and verification.

For a focused current-user CLI installation, use the dedicated SPS installer. It deploys the Windows toolkit and registers the `SuperpowerShell` module in the standard PowerShell module path:

```powershell
pwsh ./windows/cli/install-sps.ps1

# Preview or install for every user from an elevated session.
pwsh ./windows/cli/install-sps.ps1 -PlanOnly
pwsh ./windows/cli/install-sps.ps1 -Scope AllUsers
```

To inspect removal without changing the installation, run `sps uninstall --what-if`. `sps uninstall` removes the installer-managed CLI and toolkit after confirmation; `--keep-toolkit` retains the toolkit scripts.

The broader cross-platform installer supports interactive use, non-interactive automation, dry runs, feature selection, logging, and a mandatory responsible-use acknowledgement. Its default Windows feature set includes `windows-cli`, so `sps` is registered during installation. It renders the [canonical responsible-use disclaimer](./docs/disclaimer.md): non-interactive installation requires `-AcceptDisclaimer`, interactive installation requires the operator to type `ACCEPT`, and `-Force` is required to deliberately reuse an existing installation root.

```powershell
# Windows interactive install. Defaults to C:\Superpower Shell\Admin Toolkit.
pwsh ./windows/cli/install-toolkit.ps1

# Windows dry-run with explicit operator intent.
pwsh ./windows/cli/install-toolkit.ps1 -Platform Windows -PlanOnly -AcceptDisclaimer -NonInteractive

# Linux non-interactive install.
pwsh ./windows/cli/install-toolkit.ps1 `
    -Platform Linux `
    -Features linux-toolkit,linux-aliases,docs-bundle `
    -InstallRoot ~/.local/share/superpower-shell/admin-toolkit `
    -AcceptDisclaimer -NonInteractive
```

Build distributable packages:

```powershell
# The CLI package requires PowerShell 7 only.
pwsh ./windows/cli/build-windows-cli-package.ps1 -OutputDirectory output/release/1.2.0/windows
pwsh ./windows/cli/build-windows-standalone-tools.ps1 -OutputDirectory output/release/1.2.0/windows

# The self-contained UI package owns and bundles its SPS backend.
pwsh ./windows/ui/winui3/build-winui3.ps1 -Publish -Zip
```

```bash
OUTPUT_DIR=output/release/1.2.0/linux bash ./linux/build-linux-package.sh
```

These commands create `superpower-shell-cli-1.2.0-windows-x64.zip`, `superpower-shell-tools-1.2.0-windows-x64.zip`, a self-contained WinUI 3 ZIP with its own bundled SPS backend, and `superpower-shell-1.2.0-linux.tar.gz`. The CLI ZIP remains script-installable. Standalone development builds can be unsigned; release-ready standalone packages require a trusted, timestamped catalog signature. The standalone-tools ZIP exposes the discovered SPS command catalog as EXEs sharing a package catalog and portable PowerShell 7.6.5 runtime; keep its extracted folder intact. Release packages include adjacent SHA-256 checksums, and the top-level `VERSION` must match the `SuperpowerShell` module manifest. See [Standalone Windows Tools](./docs/standalone-tools.md) and [Installer and Packaging](./docs/installer-packaging.md).

## Source Organisation

| Location | Contents |
| --- | --- |
| [`windows/`](./windows/README.md) | Windows command modules, task runners, CLI, installers, standalone launchers, and WinUI projects. |
| [`linux/`](./linux/README.md) | Bash modules, triage/suite runners, Kali setup, and Linux packaging. |
| [`script-style/`](./script-style/README.md) | Shared PowerShell runtime, branding, extension support, and analysis settings. |
| [`docs/`](./docs/README.md) | Authored guides, capability catalog, architecture, release review, and documentation-site source. |
| [`tests/`](./tests/README.md) | Smoke, fixture, contract, platform, and package-boundary checks. |
| `.github/` | CI workflows and repository instructions. |
| `.vscode/` | Portable editor configuration and minimal extension recommendations. |

For the complete module indexes, browse [Windows](./windows/README.md), [Linux](./linux/README.md), or the [Toolbox Catalog](./docs/toolbox-catalog.md). The [System Usage And Distribution Architecture](./docs/system-usage-and-distribution-architecture.md) describes the invocation and private-extension boundaries in more depth.

## Documentation

Browse the full [documentation index](./docs/README.md) for an interlinked overview of all guides, module READMEs, and portal assets.

Core docs:

- [Responsible Use and Safety](./docs/responsible-use.md)
- [System Usage And Distribution Architecture](./docs/system-usage-and-distribution-architecture.md)
- [Cross-Platform Toolbox](./docs/cross-platform-toolbox.md)
- [Windows Security Toolkit](./docs/windows-security-toolkit.md)
- [Linux Security Toolkit](./docs/linux-security-toolkit.md)
- [Linux Security Summary](./docs/linux-security-summary.md)
- [Software/Package Parity Runbook](./docs/software-package-parity.md)
- [Installer and Packaging](./docs/installer-packaging.md)
- [Release Process](./docs/release-process.md)
- [Windows Integration Guide](./docs/windows-integration.md)
- [Kali Container Quickstart](./docs/kali-container-quickstart.md)

Platform module indexes:

- [Windows Toolkit Modules](./windows/README.md)
- [Linux Toolkit Modules](./linux/README.md)

Documentation portal:

- [Toolbox Catalog](./docs/toolbox-catalog.md)
- [Documentation System](./docs/toolbox-documentation-portal.md)
- [GitHub Pages Deployment](./docs/github-pages-deployment.md)
- [Repository Review](./docs/repository-review.md)

Build the static documentation and local search index directly from the Markdown source with `npm.cmd run docs:build` on Windows, or `npm run docs:build` on Linux.

Planning and reference:

- [PowerToys Setup Guide](./docs/powertoys-integration.md)

## Testing

Run focused validation scripts from the repository root:

```powershell
pwsh ./tests/test-ci-smoke.ps1
pwsh ./tests/test-windows-security-toolkit.ps1
pwsh ./tests/test-linux-security-toolkit.ps1
pwsh ./tests/test-software-package-investigation.ps1
pwsh ./tests/test-installer-simulation.ps1
```

Some Linux runtime checks are intentionally skipped on Windows hosts when Bash or Linux-specific tools are unavailable.

## Project Conventions

- Target PowerShell 7+ for PowerShell scripts unless a file states otherwise.
- Use Bash with `set -euo pipefail` for Linux scripts.
- Keep runnable code in `windows/` or `linux/` according to the host it targets.
- Keep authored docs in `docs/`; keep installer and packaging scripts in `windows/` or `linux/` according to their host runtime.
- Use comment-based help and the Sps file header for project-authored executable scripts.
- Prefer JSON/CSV artifacts for repeatable review and reporting.
- Do not commit generated run outputs, incident bundles, secrets, credentials, or host-specific exports.

## Contributing

See [CONTRIBUTING.md](./CONTRIBUTING.md) for guidelines on code style, running tests, and the pull request process.

## License

This project is licensed under the [Apache License 2.0](./LICENSE). By contributing, you agree that your contributions will be licensed under the same terms.

## Maintainer

Created and maintained by [Ryan Hughes](https://github.com/ryanwhois). See [about.whoisryan.chatgpt.site](https://about.whoisryan.chatgpt.site/) for further work and contact details.
