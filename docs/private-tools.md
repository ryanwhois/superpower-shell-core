# Public Core and Private Tools

## Distribution Decision

Superpower Shell separates its administration, defensive assessment, and authorized reconnaissance core from private purple-team validation and restricted-red development tooling.

**Until the scope and limits of those tools are clearly defined and reviewed, I cannot responsibly risk releasing them publicly.** Their development repository remains private. There is no promised public release date or commitment to release every capability.

This boundary is a maintainer distribution decision. It does not certify the remaining core as harmless, grant authorization to operate tools, or replace the [responsible-use policy](./responsible-use.md).

## What Is Separated

| Area | Location | Core Distribution |
| --- | --- | --- |
| Windows purple-team telemetry validation | Private companion | Excluded. |
| Linux purple-team telemetry validation | Private companion | Excluded. |
| Windows restricted-red workflows, simulations, and evidence helpers | Private companion | Excluded. |
| Administration, defensive assessment, and explicitly scoped reconnaissance | Core | Included, subject to command-specific controls. |

The private companion is an independent checkout called `superpower-shell-private`, conventionally placed beside `superpower-shell-core`. It has its own Git history and has its own private remote. It is not a Git submodule, a nested checkout, or a symlink inside the public core. Its source and run evidence must not be copied into core.

## Development Setup

The companion supplies its own multi-root VS Code workspace and runtime adapters. Opening both folders in one workspace gives editing and navigation across the boundary without combining their Git repositories. Merely opening a workspace does not grant permission to execute security tests.

Private command discovery requires an explicit `SPS_EXTENSION_ROOT` pointing at a trusted companion checkout. `SPS_CORE_ROOT` identifies the core checkout used by the companion runtime adapters. Use the companion's setup instructions and workspace terminal configuration; do not add personal absolute paths to core configuration.

The ordinary core catalog and packages work without the companion. An enabled development extension is trusted executable source: inspect its manifest and source before opting in. Catalog discovery reads metadata without running its tools. Runtime execution retains each tool's own authorization and confirmation requirements.

To return to core-only operation, close the configured terminal or clear these variables and start a fresh SPS process:

```powershell
Remove-Item Env:SPS_EXTENSION_ROOT -ErrorAction SilentlyContinue
Remove-Item Env:SPS_CORE_ROOT -ErrorAction SilentlyContinue
pwsh ./windows/cli/sps.ps1 list
```

## Workflow Migration

Core Windows quick triage and the Linux security suite no longer call purple validation, even when a private extension is enabled. The former `ActivePurpleValidation` and `SkipPurpleValidation` Windows quick-triage switches have been removed. Run any approved private validation separately through the companion's documented entry points. Linux readiness checks require only core commands.

Keep core release builds and testing separate from private-tool experiments. Shared runtime changes should be checked against both a clean core-only environment and inert companion fixtures; tests must not run live simulations simply to prove that discovery works.

## Before Public Release

Extraction status on 23 October 2026: all 30 source files have SHA-256-verified copies in the companion, and the authorised source-removal change deletes the retained originals from the core tree. Discovery and package exclusions are implemented. Run the source-boundary gate against the intended merge commit before any release decision; removing current files does not make this repository a public-release snapshot.

Separating the current source does not remove prior copies from Git commits, tags, branches, old packages, build logs, or hosted artifacts. Follow the [public-release review](./public-release-review.md). The existing private repository must remain private while its history contains withheld source. A new repository initialized from an approved core snapshot avoids carrying that history into a public release.

## Clean Core Repository

The maintained public source is now the separate superpower-shell-core repository. It was seeded from a reviewed current-tree snapshot, without the legacy repository history. The companion retains the immutable extraction manifest and an additive reviewed-change ledger for intentionally repaired files. This does not erase copies from the separate legacy repository or old artifacts. The historical checklist above remains relevant to those copies.
