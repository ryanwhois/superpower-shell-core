# Project Roadmap

Updated 11 December 2026. The current Windows milestone is a local investigation that can be previewed, cancelled, reopened and compared. The October verification results below describe that earlier checkout.

## Windows investigation candidate

The current workbench adds a guided local investigation, retained partial output, offline artifact previews and comparisons. The PowerShell entry point is `sps run-windows-quick-triage -Profile InvestigateThisPC`. The [workbench guide](./command-workbench.md) describes the operator journey. The [release process](./release-process.md) describes how to build a candidate from a selected commit.

The catalog now exposes display titles alongside stable CLI identifiers. Typed forms support parameter sets, arrays and filename completion. The desktop records selections, runs, outcomes and elapsed times in a local usage journal. The generated command reference is checked against the public catalog during documentation validation.

Release qualification tracks the CLI, portable desktop, standalone tools and Linux archive separately. The desktop gate includes a clean standard-user Windows machine, cancellation and offline reopen/export. Signing and MSIX lifecycle testing are separate milestones.

## Previous milestone: guided command execution

The implementation scope for this milestone is:

1. Extend the catalog with static parameter descriptors while retaining existing `Parameters` consumers.
2. Build native forms for switches and constrained choices, with required-field feedback and a copyable invocation preview.
3. Preserve literal argument values, empty tokens, and Windows paths from configuration through process execution.
4. Correct cancellation setup, capture immutable run inputs, and restore history configurations without executing them.
5. Simplify the adaptive browser, support native themes, and export completed results as JSON.
6. Repair the baseline deterministic-suite failures and document the new operator workflow.

Acceptance requires focused argument and metadata regression tests, the deterministic suite, a WinUI build and launch, and a documentation production build with link checks. Live administration, device mutation, installer trust changes, and a signed release are separate activities.

### Milestone Verification

The implemented milestone passed the following local checks on 3 October 2026:

- **Deterministic Suite.** 22 of 22 suites passed, with no failures or timeouts; the starting checkout passed 14 of 20.
- **CI Smoke.** All 19 smoke suites passed, including the newly registered workbench and performance checks.
- **Command Workbench.** 59 behavioral assertions passed through inert fixtures and real PowerShell child processes, including exact exit-code propagation.
- **Native App.** The x64 unpackaged build passed with zero warnings/errors and opened a responsive window with the real 139-command catalog. Twelve native UI checks covered validation, successive runs, history restoration, refresh consistency, and cancellation; wide and narrow layouts were visually inspected.
- **Documentation.** The production build and all 25 authored-page checks passed; the dependency audit reported no vulnerabilities.

The full standalone-package acceptance tier, live administration tests, signed MSIX installation, and deployed documentation were not part of these checks. Numeric conversion and parameter-set-specific validation remain owned by PowerShell. The legacy PATH-only executable fallback still depends on the argument behavior of the installed shim; the literal transport tests cover the normal script/toolkit backend.

## Private-Tool Distribution Boundary

The next completed source-separation milestone is documented in the [private tools guide](./private-tools.md). Public release remains gated by the [release review](./public-release-review.md), including the existing private Git history and prior artifacts. The original counts above are historical milestone evidence.

## October milestone backlog (historical)

| Priority | Improvement | User Benefit | Completion Evidence |
| --- | --- | --- | --- |
| Next | Stream bounded stdout and stderr during long runs, with elapsed-time and cancellation status. | Operators can distinguish progress from a stalled process. | Delayed-output fixtures, bounded-memory checks, and cancellation after partial output. |
| Next | Curated workflow launchers for host triage, performance comparison, package review, and incident collection. | A task guides users through input selection, evidence collection, and results. | Every step declares prerequisites, outputs, and whether it changes the host; fixture-backed workflow tests. |
| Next | Parameter-set-aware forms and structured array/path inputs. | Complex commands need fewer advanced arguments and show valid input combinations. | End-to-end binding tests for arrays, alternate parameter sets, and custom validation. |
| Soon | Evidence viewer for JSON/CSV artifacts, comparison summaries, and report navigation. | Results become easier to interpret and hand off. | Schema-version handling, malformed-file fixtures, and large-file usability checks. |
| Soon | Native UI automation in CI for discovery, configuration, execution, cancellation, themes, and narrow layouts. | UI regressions become visible before a release. | Repeatable smoke journeys against inert fixtures; no host-changing commands. |
| Soon | Generate catalog documentation and inventory counts from discovery metadata. | Reference documentation stays aligned with shipped commands. | Build-time drift detection and source links for every entry. |
| Later | Split the growing window controller into view models and focused services. | New workflows and automated tests become cheaper to maintain. | Preserve observable behavior while reducing UI-specific orchestration. |
| Release | Revalidate portable and signed MSIX packages on a clean Windows VM. | Distribution quality matches the development experience. | Package integrity checks, install/upgrade/uninstall evidence, launch checks, and verified signing. |

## Decisions

- **Keep One Execution Backend.** The app continues to dispatch through SPS, preserving the scripts' validation and explicit operator controls.
- **Keep Metadata Passive.** Discovery reads syntax and help text; it must never evaluate defaults merely to draw a form.
- **Keep Results Inspectable.** Exported results preserve the command, inputs, and outcome together. Automatic persistence of potentially sensitive arguments is outside this milestone.
- **Keep Platform Differences Visible.** Linux and Windows share workflow concepts but do not claim identical runtime or hardware capabilities.
- **Separate Validation Levels.** Deterministic tests, native UI checks, live administration, and release acceptance each prove different things.

See the [repository review](./repository-review.md) for the starting findings and the [command workbench guide](./command-workbench.md) for the implemented operator experience.
