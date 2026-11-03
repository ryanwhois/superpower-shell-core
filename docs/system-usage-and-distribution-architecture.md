# System Usage and Distribution Architecture

This guide explains how to run Superpower Shell (SPS), how its operational methods relate to one another, and how the private companion fits into the distribution boundary. It is an architectural map, not a substitute for command help, the [responsible-use policy](./responsible-use.md), or explicit authorisation.

## Operating Model

SPS is a cross-platform collection of PowerShell and Bash workflows. Every supported interface ultimately dispatches to the same core scripts and retains their parameter validation, permissions, confirmations, and output conventions. A different interface improves discovery or portability; it does not change a command's authority or safety requirements.

Generated evidence normally belongs under `./output/<tool-name>/`. Treat it as operational data: review, retain, share, and delete it according to the rules applicable to the environment.

## Invocation Methods

Choose the smallest interface that meets the task. Direct scripts are clearest for automation and review; the CLI is the default Windows discovery interface; the workbench is best for interactive, typed configuration; and standalone tools suit portable Windows use.

| Method | Best For | Entry Point | Important Boundary |
| --- | --- | --- | --- |
| Direct Script | Reviewable automation, CI, and a known command. | `pwsh ./windows/<category>/<command>.ps1` or `bash ./linux/<category>/<command>.sh` | The operator owns parameter selection, prerequisites, and authentication context. |
| SPS CLI | Windows command discovery and repeatable interactive execution. | Install with `pwsh ./windows/cli/install-sps.ps1`, then use `sps list`, `sps search <term>`, and `sps help <command>`. | The ordinary catalog exposes core commands only. |
| WinUI Workbench | Searchable commands, typed inputs, invocation previews, history, and JSON export. | Build or run `windows/ui/winui3/SuperpowerShell.UI`. | It uses the SPS backend; it is not a separate execution or permission model. |
| Standalone Windows Tools | Portable/offline Windows execution with a bundled PowerShell runtime. | Build with `windows/cli/build-windows-standalone-tools.ps1`; retain the extracted package layout. | Use an inspected release archive; do not mix in unreviewed extensions. |
| Cross-Platform Installer | Standardised Windows, Linux, or WSL installation. | `pwsh ./windows/cli/install-toolkit.ps1`. | Interactive use requires `ACCEPT`; non-interactive use requires `-AcceptDisclaimer`. |
| Private Companion Extension | Approved private validation work in a separate checkout. | Follow the companion setup and explicitly configure `SPS_EXTENSION_ROOT`. | Trusted executable source; opt in only on an approved workstation and scope. |

```mermaid
flowchart TD
    Operator["Operator"] --> Direct["Direct Scripts"]
    Operator --> Cli["SPS CLI"]
    Operator --> Workbench["WinUI Workbench"]
    Operator --> Portable["Standalone Windows Tools"]

    Direct --> Core["Core Script Catalog"]
    Cli --> Core
    Workbench --> Core
    Portable --> Core

    Core --> Controls["Parameters, Permissions, And Confirmation Controls"]
    Controls --> Evidence["JSON, CSV, And Report Artifacts"]
```

The diagram deliberately shows one core catalog. The interfaces are alternate invocation paths, not separate implementations of the operational logic.

## Workflow Methods

Most core work follows one of four patterns. Use the narrowest pattern that answers the question; do not begin with a broad collection or an active probe merely because it is available.

| Workflow | Use When | Typical Output | Default Risk |
| --- | --- | --- | --- |
| Targeted Inspection | You have a defined question about one host, service, package, network setting, or log source. | Command output or a small JSON/CSV artifact. | Usually observational; inspect command-specific behaviour. |
| Bounded Triage | You need a rapid, repeatable host posture snapshot. | A named output directory with bounded artifacts. | Observational collection can still include sensitive host data. |
| Security Suite | You need a broader, repeatable collection for review or incident hand-off. | Suite manifest plus component artifacts. | More data collection and longer runtime; validate disk, privacy, and operational constraints. |
| Reporting And Comparison | You already have compatible artifacts and need a readable summary, drift view, or hand-off. | Report, summary, or comparison result. | Results can expose sensitive operational details; share deliberately. |

```mermaid
flowchart TD
    Question["Operational Question"] --> Choice{"Smallest Suitable Workflow"}
    Choice --> Targeted["Targeted Inspection"]
    Choice --> Triage["Bounded Triage"]
    Choice --> Suite["Security Suite"]
    Targeted --> Artifacts["Evidence Artifacts"]
    Triage --> Artifacts
    Suite --> Artifacts
    Artifacts --> Report["Reporting Or Comparison"]
    Report --> Review["Operator Review And Follow-Up"]
```

Windows and Linux have analogous workflow concepts but do not promise identical commands, operating-system APIs, hardware access, or output schemas. Consult the [Windows Toolkit Modules](../windows/README.md), [Linux Toolkit Modules](../linux/README.md), and [Toolbox Catalog](./toolbox-catalog.md) for command-level detail.

## Core Capability Categories

The public core is organised around administration, defensive assessment, explicitly scoped reconnaissance, and the systems that make those workflows discoverable and distributable.

| Category | Core Examples | Intended Use |
| --- | --- | --- |
| Host And Service Posture | System facts, startup persistence, service state, updates, backup readiness, peripherals, and performance. | Establish and compare an authorised host baseline. |
| Network And Exposure Review | DNS, socket exposure, firewall posture, resolver configuration, and authorised surface mapping. | Identify configuration and exposure questions in an approved scope. |
| Software And Package Review | Installed-program inventory, package sources, upgrade review, and cleanup planning. | Make package and lifecycle decisions from evidence. |
| Detection, Forensics, And Incident Collection | IOC-oriented checks, anomaly hunting, event inspection, incident bundles, and suite manifests. | Assemble defensible diagnostic evidence and review it. |
| Hardening And Managed Operations | Permission, privilege, remote-management, service, firewall, update, backup, and device actions. | Plan or perform authorised changes with explicit controls. |
| Orchestration, Reporting, And Delivery | Task runners, report generators, the CLI, installers, portable tools, and the WinUI workbench. | Make the underlying command set repeatable and easier to operate. |

```mermaid
flowchart TD
    Core["Public Core"]
    Core --> Posture["Host And Service Posture"]
    Core --> Exposure["Network And Exposure Review"]
    Core --> Software["Software And Package Review"]
    Core --> Evidence["Detection, Forensics, And Incident Collection"]
    Core --> Operations["Hardening And Managed Operations"]
    Core --> Delivery["Orchestration, Reporting, And Delivery"]

    Operations --> Intent["Explicit Operator Intent"]
    Exposure --> Scope["Authorised Scope"]
    Evidence --> Handling["Evidence Handling Controls"]
```

The categories describe purpose, not a blanket risk rating. In particular, reconnaissance and change-oriented core commands can generate traffic or modify state. Read each command's help and honour its confirmation, `-WhatIf`, `-Force`, and acknowledgement requirements.

## Private Companion Boundary

The private companion is an independent checkout named `superpower-shell-private`, conventionally placed beside `superpower-shell-core`. It has separate Git history and a private remote. It is neither a Git submodule nor a nested checkout or symlink inside the core tree.

| Area | Private Companion Contents | Relationship To Core |
| --- | --- | --- |
| Purple-Team Validation | Windows and Linux telemetry-validation workflows. | Developed and run separately; core triage and Linux suites do not call them. |
| Restricted-Red Workflows | Authorised simulations, controlled probes, and related workflows. | Not distributed in core packages or exposed in the ordinary core catalog. |
| Evidence Helpers | Private evidence and manifest helpers supporting the restricted workflows. | Their source and run evidence must not be copied into the core repository. |
| Development Adapters | Companion workspace configuration and runtime adapters. | Core discovery can opt in only with an explicit, trusted `SPS_EXTENSION_ROOT`. |

```mermaid
flowchart TD
    Core["SPS Core Checkout"]
    Companion["Private Companion Checkout"]

    Core --> CoreCatalog["Core Catalog And Packages"]
    Companion --> PrivateCatalog["Private Validation Metadata"]
    Companion --> PrivateTools["Purple Validation And Restricted-Red Tools"]

    CoreCatalog --> CoreOnly["Default Core-Only Operation"]
    PrivateCatalog --> OptIn["Explicit Extension Opt-In"]
    OptIn --> PrivateTools

    PrivateTools --> Auth["Separate Authorisation, Scope, And Confirmation Requirements"]
    CoreOnly --> Auth
```

Private discovery reads metadata without executing the underlying tool. It becomes available only when `SPS_EXTENSION_ROOT` points to a trusted companion checkout; `SPS_CORE_ROOT` identifies the core checkout used by companion adapters. Returning to core-only operation means clearing those variables and starting a fresh SPS process:

```powershell
Remove-Item Env:SPS_EXTENSION_ROOT -ErrorAction SilentlyContinue
Remove-Item Env:SPS_CORE_ROOT -ErrorAction SilentlyContinue
pwsh ./windows/cli/sps.ps1 list
```

## Why The Boundary Exists

The boundary is a distribution and review control, not a moral or legal classification of code.

1. **Scope and operational limits require stricter review.** Purple validation, simulations, controlled probes, and their supporting evidence helpers need clearer intended-use definitions and review before any public distribution decision.
2. **Core packages must avoid accidental exposure.** The ordinary catalog, installers, and release packages exclude the private categories so routine installation does not silently deliver them.
3. **Private experiments need separate operational evidence.** Source, manifests, and run evidence from restricted validation should not be mixed with a broadly distributed administration toolkit.
4. **Git history is itself a distribution risk.** Deleting a current file does not remove it from earlier commits, tags, packages, logs, or artifacts. The public core therefore starts from a reviewed snapshot with no legacy Git objects. The independent legacy repository and any earlier copies retain their separate history.

Private status does not confer permission to execute a tool. Conversely, inclusion in the core does not mean a command is harmless or automatically suitable for production. The [responsible-use policy](./responsible-use.md) still applies to every command.

## Current Extraction Status

The November 2026 integration uses separate cleaned repositories. The extraction record remains immutable in the private companion, with an additive ledger for intentional repairs.

| Status | Evidence |
| --- | --- |
| Private copies exist. | On 4 October 2026, 30 source files were SHA-256 verified as copied to the companion. |
| Core discovery and packages exclude the private categories. | The ordinary core catalog and packaged surfaces use the distribution boundary. |
| Core workflow dependencies were removed. | Windows quick triage and the Linux security suite no longer call purple validation. |
| Legacy current-tree removal was completed. | On 23 October 2026, the 30 retained originals were deleted after explicit authorisation. |
| Public source starts without legacy history. | The cleaned `superpower-shell-core` receives a source-only snapshot; the private companion has a separate private remote. |
| Binary release acceptance remains separate. | Signed packages, clean-machine/MSIX deployment and dependency redistribution review still require release-specific evidence. No new binary release is published by the integration review. |

```mermaid
flowchart TD
    CurrentCore["Legacy Core Source Snapshot"]
    Companion["Private Companion With Verified Copies"]
    CurrentCore --> CoreOnly["Core-Only Source Tree"]
    CurrentCore --> Exclusions["Catalog And Package Exclusions"]
    Companion --> Verified["SHA-256 Verified Private Copies"]

    Verified --> Removal["Authorised Source Removal"]
    Removal --> CoreOnly
    CoreOnly --> Validation["Fresh Core-Only Validation"]
    Exclusions --> PackageReview["Inspect New Packages And Documentation"]
    Validation --> NewRepo["Cleaned Public Core Repository"]
    PackageReview --> NewRepo
```

The cleaned core contains no imported legacy Git objects. This does not erase historical source elsewhere or establish binary release readiness. Inspect newly built archives, signatures and deployment behaviour for each intended release; do not reuse historical build output as evidence for the reviewed source.

## Practical Decision Rules

- **Known command, automation, or repeatability requirement:** use the direct script.
- **Windows command discovery or a normal shell workflow:** use the SPS CLI.
- **Interactive Windows configuration or result review:** use the WinUI workbench.
- **Portable/offline Windows deployment:** use an inspected standalone-tools package.
- **Cross-platform installation:** use the installer with the required disclaimer acknowledgement.
- **Private validation or simulation:** use only the companion's approved entry points, with explicit extension opt-in and authorisation.
- **Potentially host-changing action:** inspect command help, use `-WhatIf` when offered, and supply the required acknowledgement deliberately.

## Related Documentation

- [Toolbox Catalog](./toolbox-catalog.md)
- [Guided Command Workbench](./command-workbench.md)
- [Installer And Packaging](./installer-packaging.md)
- [Responsible Use And Safety](./responsible-use.md)
- [Private Tools Boundary And Development Setup](./private-tools.md)
- [Public-Release Review](./public-release-review.md)
- [Generated Output Conventions](./output-conventions.md)

## Integration And Evidence Contracts

Use the [installation and release guide](../INSTALLATION.md) for the independent CLI, completion, aliases, UI, standalone and Linux products. The public repository is `superpower-shell-core`; the companion is an explicitly activated sibling source repository. A normal package rejects that extension path even when development environment variables remain set.

Observation can write reports and may include active queries. In particular, the Windows security suite's default DNS step generates resolver traffic; an empty `DnsHosts` array skips it. Network reconnaissance produces traffic even when it changes no target configuration. Host changes require the command-specific gates described by command help. A wrapper does not widen authorization.

Step reports, observed telemetry and observed alerts are separate evidence classes. A successful process or completed suite is not a detection assertion. Export coverage, run/host identity, timestamps and provenance are needed before absence can be interpreted. Missing coverage remains unknown. Use fresh run directories for evidence workflows because existing output paths are reused.

Child exceptions, nonzero exits and missing declared artifacts now produce failed workflow rows with partial artifacts retained. Missing dependencies can be resolved with the shared runtime's `AllowMissing` option so a workflow can report a failed step; ambiguous names still fail closed. No whole-workflow deadline or rollback mechanism is promised. Native UI output buffering, cancellation history and signed-package/clean-machine acceptance remain explicit limits.
