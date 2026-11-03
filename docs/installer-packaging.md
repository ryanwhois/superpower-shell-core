# Installer and Packaging

Superpower Shell keeps three independent Windows products: the script-installable SPS CLI, the shared-runtime standalone EXE distribution, and the WinUI 3 application. They are generated from the same repository version and commit without depending on one another being installed globally.

## SPS CLI Package

```powershell
pwsh ./windows/cli/build-windows-cli-package.ps1 `
    -OutputDirectory ./output/release/1.2.0/windows
```

The package contains the Windows toolkit, `sps` launcher and module, shared runtime, documentation, and installer scripts. After extracting it, install for the current user with:

```powershell
pwsh ./windows/cli/install-sps.ps1
sps doctor
```

Use `-Scope AllUsers` from an elevated session for a machine-wide installation. `-ToolkitRoot` and `-ModuleRoot` support managed or portable layouts, `-PlanOnly` previews changes, and `-Force` replaces the installed module version. `sps uninstall --what-if` previews removal. Installing the CLI does not install, update, or remove the WinUI application.

## Standalone Windows Tools

```powershell
pwsh ./windows/cli/build-windows-standalone-tools.ps1 `
    -OutputDirectory ./output/release/1.2.0/windows
```

The resulting `superpower-shell-tools-1.2.0-windows-x64.zip` contains a native EXE entrypoint for each discovered command, its scripts, one portable PowerShell 7.6.5 runtime, and a file catalog. Extract and retain the full folder. Omitted outputs use `%LOCALAPPDATA%\SuperpowerShell\output`; an absolute `SPS_OUTPUT_ROOT` overrides that root, while explicit command parameters win. See [Standalone Windows Tools](./standalone-tools.md) for diagnostics, aliases, and signing behavior.

## WinUI 3 Package

```powershell
pwsh ./windows/ui/winui3/build-winui3.ps1 -Publish -Zip
```

The package places the executable, Windows App SDK runtime, and a private SPS backend in one directory tree. The UI resolves `windows/cli/sps.ps1` relative to its executable, so it does not depend on the repository checkout, `PATH`, or a globally installed SPS version.

The WinUI project may also produce an MSIX package with `-Package`. That is an optional UI distribution concern and requires a trusted signing and deployment strategy. It is not needed for the portable release artifact.

### Optional WinUI monitoring

The portable and MSIX variants include the reusable `SuperpowerShell.Monitoring` assembly. Local monitoring is always written asynchronously to `%LocalAppData%\SuperpowerShell\ui\superpowershell-ui-debug.log`; remote Sentry delivery is disabled unless a DSN is supplied at runtime.

```powershell
$env:SPS_SENTRY_DSN = "https://public-key@your-sentry-host/project-id"
$env:SPS_SENTRY_ENVIRONMENT = "production"
./SuperpowerShell.UI.exe
```

Package-specific variables take precedence over the standard `SENTRY_DSN`, `SENTRY_ENVIRONMENT`, and `SENTRY_RELEASE` fallbacks. Set `SPS_SENTRY_ENABLED=false` for an explicit remote-monitoring opt-out. Do not commit a DSN or other deployment configuration into the repository or release ZIP.

The Sentry sink disables default PII collection. It sends actionable exception data, sanitized operation/category tags, and breadcrumbs containing command names, counts, and exit codes; it does not attach SPS command arguments, stdout, stderr, or the local log file. Performance traces are off unless `SPS_SENTRY_TRACES_SAMPLE_RATE` is set to a value greater than `0` and at most `1`.

## Automated Windows Builds

Every push to `main`, and every manual dispatch of **Build Main Windows Artifacts**, produces:

- `superpower-shell-cli-<version>-windows-x64.zip`
- `superpower-shell-cli-<version>-windows-x64.zip.sha256`
- `superpower-shell-tools-<version>-windows-x64.zip`
- `superpower-shell-tools-<version>-windows-x64.zip.sha256`
- `superpower-shell-ui-<version>-windows-x64-portable.zip`
- `superpower-shell-ui-<version>-windows-x64-portable.zip.sha256`
- `build-manifest.json`

The manifest records the source commit, workflow run, version, filenames, and hashes. GitHub Actions stores these files together as `superpower-shell-<version>-main-<run-number>`.

## Cross-Platform Installer

`windows/cli/install-toolkit.ps1` supports Windows, Linux, and WSL; interactive feature selection; non-interactive automation; logging; and dry runs. It reads the canonical [responsible-use disclaimer](./disclaimer.md).

```powershell
pwsh ./windows/cli/install-toolkit.ps1 -Platform Windows -PlanOnly -AcceptDisclaimer -NonInteractive
```

## Linux Package

```bash
OUTPUT_DIR=output/release/1.2.0/linux bash ./linux/build-linux-package.sh
```

This creates `superpower-shell-1.2.0-linux.tar.gz` and its SHA-256 checksum. All builders read the top-level `VERSION`; both Windows CLI builders reject a mismatch with the PowerShell module manifest.
