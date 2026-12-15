# Release Process

Superpower Shell uses one three-part version from the top-level `VERSION` file. The same value must be present in `windows/cli/SuperpowerShell/SuperpowerShell.psd1`; tests and both Windows CLI builders reject mismatches.

## Automatic Versioning

Run `git config --local core.hooksPath .githooks` once per clone with PowerShell 7 on PATH. The pre-commit hook advances the patch for staged product changes in Windows, Linux, packaging, shared runtime or OS detection. Documentation and test-only changes keep their version. For a feature release, run `pwsh ./packaging/update-version.ps1 -Minor` before committing. A higher staged version takes precedence over the default patch. The hook synchronizes the module and MSIX identity. The desktop assembly reads VERSION directly.

A push to main from a checkout without hooks triggers a fallback workflow. Wait for it to finish and pull main before packaging. The app title shows the installed desktop version. The status area reports the connected backend version. Published release checks use GitHub releases.

## Prepare the Release

The public core is a reviewed snapshot with independent history. Keep the legacy repository, private companion and their build artifacts separate. Build packages from a selected public core commit and inspect the resulting archives. See the [historical release review](./public-release-review.md) for the source split.

1. Verify the automatically assigned version before packaging.
2. Update `CHANGELOG.md` and affected user documentation.
3. Restore the documentation toolchain with `npm.cmd ci`.
4. Run `npm.cmd audit --audit-level=moderate`, `npm.cmd run docs:build`, and `npm.cmd run test:docs`.
5. Run `pwsh ./tests/test-ci-smoke.ps1`.
6. Confirm PowerShell and Bash syntax, static analysis, archive contents, and repository diff hygiene before publishing.

## Build an unsigned candidate

From a core checkout, run `pwsh ./packaging/build-candidate.ps1 -Revision HEAD`. Select individual products with `-Product Cli,Portable,Standalone,Linux`. Windows products require their normal Windows SDK and toolchain. Supply a verified local runtime ZIP with `-PowerShellArchivePath` when available. Windows hosts build the Linux package through WSL. Use `-LinuxDistribution` to select the distribution.

The candidate exports the selected commit through Git, ignoring working-tree changes and untracked files. Each attempt writes a new directory under `output/candidates/<commit>/`. `candidate.json` records each product outcome and the SHA-256 of every verified archive. The CLI and Linux checks compare the complete file lists. The portable check covers the bundled source backend. Standalone acceptance checks the catalog, launchers, runtime, support-file hashes and tamper rejection. A candidate remains unsigned and requires separate clean-machine acceptance and release signoff.

## Automated Windows Artifacts

A manual dispatch on `main` of **Build Superpower Shell Windows Release Artifacts** runs tests and uploads one GitHub Actions artifact named `superpower-shell-<version>-main-<run-number>`.

It contains a script-installable Windows SPS CLI ZIP, the shared-runtime standalone-tools ZIP, a self-contained WinUI 3 portable ZIP with a private SPS backend, checksums, and schema-2 `build-manifest.json` provenance.

The UI does not inspect, uninstall, or replace a separately installed CLI. The CLI is installed explicitly with `windows/cli/install-sps.ps1`, which supports current-user, all-users, preview, replacement, and custom-root modes.

## Build Windows Locally

```powershell
pwsh ./windows/cli/build-windows-cli-package.ps1 `
    -OutputDirectory ./output/release/1.3.0/windows
pwsh ./windows/cli/build-windows-standalone-tools.ps1 `
    -OutputDirectory ./output/release/1.3.0/windows
pwsh ./windows/ui/winui3/build-winui3.ps1 -Publish -Zip
```

Expected release files:

- `superpower-shell-cli-1.3.0-windows-x64.zip`
- `superpower-shell-cli-1.3.0-windows-x64.zip.sha256`
- `superpower-shell-tools-1.3.0-windows-x64.zip`
- `superpower-shell-tools-1.3.0-windows-x64.zip.sha256`
- `superpower-shell-ui-1.3.0-windows-x64-portable.zip`
- `superpower-shell-ui-1.3.0-windows-x64-portable.zip.sha256`

## Build Linux

```bash
OUTPUT_DIR=output/release/1.3.0/linux bash ./linux/build-linux-package.sh
```

## Verify Artifacts

- Recalculate SHA-256 hashes and compare them with the checksum files.
- Inspect archive listings and confirm required scripts, runtime files, documentation, and `VERSION` are present.
- Extract the CLI package in a disposable environment, preview installation, install it, and exercise `sps doctor`, `sps status`, `sps list`, upgrade, and uninstall.
- Extract the standalone-tools ZIP to a path containing spaces, run every launcher diagnostic, exercise safe representative EXEs, and verify catalog, Authenticode, timestamp, and Microsoft runtime signatures.
- Extract the UI package on a machine without the repository checkout and confirm it connects to the bundled backend and runs a read-only command.
- Treat optional signed WinUI packaging as a separate concern. The standalone-tools release is gated on the PFX-backed signed launcher and catalog; unsigned local builds are never release-ready.

Generated artifacts belong under `output/`; that directory is ignored by Git.

See [Installation, Builds, and Releases](../INSTALLATION.md) for package-specific setup, local build commands, checksum generation, independent upgrades and remaining acceptance gates. Source synchronization does not publish binaries.
