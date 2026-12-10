# Installation, Builds, and Releases

This guide covers installing the tools, choosing packages, building from source, and preparing a new release. Commands run from the repository root or the root of the extracted package unless stated otherwise. Package names use the value in [`VERSION`](./VERSION), currently `1.2.0`; examples read that file rather than choosing the next release number for you.

The maintained public source is [superpower-shell-core](https://github.com/ryanwhois/superpower-shell-core), initialized as a clean snapshot without legacy Git history. The separately maintained private companion is not included. See the [system usage and distribution architecture](./docs/system-usage-and-distribution-architecture.md) for invocation and workflow contracts.

Read the [responsible-use disclaimer](./docs/disclaimer.md) before installation or use. For release policy and public distribution gates, also read the [release process](./docs/release-process.md) and [public-release review](./docs/public-release-review.md).

## What needs to be installed separately?

| Component | Distribution and setup | Dependencies on the target machine | Relationship to other components |
| --- | --- | --- | --- |
| SPS CLI (`sps`) | Extract the CLI ZIP and run `windows/cli/install-sps.ps1`. | Windows and PowerShell 7+. | Installs its own Windows scripts and PowerShell module. Does not install the UI or standalone EXEs. |
| CLI autocomplete | Included in the `SuperpowerShell` module; registered when that module is imported into a PowerShell session. | The installed CLI module loaded in the current PowerShell 7 session. | No separate package or autocomplete installer. |
| Standalone Windows EXE tools | Extract the tools ZIP and retain the complete directory tree. | Windows x64; portable PowerShell 7.6.5 is included. | Independent of the installed CLI and UI. Each EXE shares the package runtime and catalog; it is not a single-file portable tool. |
| WinUI desktop workbench | Extract the portable UI ZIP and run `SuperpowerShell.UI.exe`. | Windows x64 and PowerShell 7 available as `pwsh`, or an explicit executable override. .NET and Windows App SDK runtimes are bundled in the portable publish. | Bundles its own core SPS scripts; no global CLI installation required. Does not install CLI completion or standalone EXEs. |
| Convenience aliases | Optional Windows alias helper or Linux alias file. | The corresponding toolkit and shell. | Separate convenience shortcuts, not the SPS autocomplete system. |
| Linux / WSL scripts | Extract the Linux tarball; run Bash scripts directly or use the cross-platform installer. | Bash and the utilities required by each script. PowerShell 7 is needed only if using the PowerShell installer. | No Windows WinUI or Windows `sps` module installation. WSL is a separate Linux environment. |

Install the CLI and UI separately if you want both terminal and desktop access. You do not need the EXE package as well unless you specifically want EXE entrypoints or its bundled PowerShell runtime. Updating one package does not update the others.

## Install the Windows CLI

Obtain the reviewed `superpower-shell-cli-<version>-windows-x64.zip` and its adjacent `.sha256` file from the intended release or build. Verify the checksum as described below, extract the entire ZIP, and open PowerShell 7 in that extracted root. The same commands work from a source checkout:

```powershell
pwsh -NoProfile -File ./windows/cli/install-sps.ps1 -PlanOnly
pwsh -NoProfile -File ./windows/cli/install-sps.ps1
```

Open a new PowerShell 7 session after installation. The installer's module import happens in its child process when invoked using `pwsh -File`; it does not load the module into an already-open parent shell.

```powershell
Import-Module SuperpowerShell
sps version
sps doctor
sps status
sps list
sps help get-system-info
```

Default destinations are:

| Scope | Toolkit payload | Module |
| --- | --- | --- |
| `CurrentUser` (default) | `%LOCALAPPDATA%\Superpower Shell\Superpower Shell\<version>` | The user's Windows Documents folder, then `PowerShell\Modules\SuperpowerShell\<version>` |
| `AllUsers` | `%ProgramFiles%\Superpower Shell\Superpower Shell\<version>` | `%ProgramFiles%\PowerShell\Modules\SuperpowerShell\<version>` |

The Documents folder can be redirected, for example to OneDrive. Use `-PlanOnly` to see the actual destinations. Run `-Scope AllUsers` from an elevated PowerShell session. `-ToolkitRoot` and `-ModuleRoot` override these locations; a custom module root must be discoverable through `$env:PSModulePath` or imported by its manifest path. `-SkipToolkitCopy` registers against an already-staged toolkit and preserves that toolkit on uninstall. Installing does not require adding all script directories to `PATH`.

### Autocomplete and aliases

The module registers completion candidates for SPS built-in verbs and discovered short command names. It does not implement context-aware completion for every forwarded script parameter, and there is no Bash, Zsh, or CMD completion installer supplied by this module.

Load the module before trying completion in a fresh session:

```powershell
Import-Module SuperpowerShell
# Type sps get-sys and press Tab in the interactive shell.
```

For completion immediately on shell startup, optionally add `Import-Module SuperpowerShell` to your PowerShell 7 profile (`$PROFILE`). Create the profile file if necessary, preserve its existing contents, and avoid duplicate entries. The CLI installer does not edit your profile. Normal module autoloading also loads the module when you first invoke `sps`.

Short aliases such as `wss` and `wib` are optional. To load the helper into the current shell, invoke it there rather than starting a separate `pwsh` process:

```powershell
& ./windows/utils/register-windows-command-aliases.ps1
# Optional: emit a wrapper file and register it in the profile.
& ./windows/utils/register-windows-command-aliases.ps1 `
  -EmitScriptPath "$env:LOCALAPPDATA/SuperpowerShell/aliases/windows-command-aliases.ps1" `
  -PersistProfile
```

Use a retained checkout or installed toolkit path for persistent aliases. The emitted-wrapper form prints a dot-source command to load the wrappers immediately; subsequent shells load them through the profile. The source helper's plain `-PersistProfile` path also works: it writes a dot-source entry for itself and registers aliases when that entry is loaded. In the EXE distribution, run `register-windows-command-aliases.exe` and follow the dot-source instruction it prints; see [standalone tools](./docs/standalone-tools.md).

### Upgrade and uninstall

`sps update` refreshes the GitHub release check and reports availability; it does not download or install an upgrade. Download and verify the next CLI ZIP, extract it to a fresh directory, then rerun its installer. The default toolkit and module directories are version-specific. Use a distinct custom toolkit root for each separately managed installation. For a same-version refresh, `-Force` replaces files recorded by the installer. A local edit or an existing file at a required new path stops the upgrade. Preserve or move the conflicting file and retry. A handled installation failure restores the previous files. Restart PowerShell and check `sps version` and `sps doctor` afterward.

```powershell
# From the newly extracted CLI package:
pwsh -NoProfile -File ./windows/cli/install-sps.ps1 -Force

# From an installed CLI session:
sps uninstall --what-if
sps uninstall
# Alternative: retain the deployed scripts.
sps uninstall --keep-toolkit
```

Uninstall asks for confirmation. Use `--yes` for unattended removal. Each installation records file hashes and directories created in its toolkit and module receipts. Uninstall removes matching files and empty directories created by the installer. It preserves added files, modified files and externally staged toolkits. Review custom profile entries separately.

Older installers recorded only a toolkit path and a managed flag. To migrate a legacy installation without a receipt, install the new package into fresh `-ToolkitRoot` and `-ModuleRoot` directories, import the new manifest, and verify `sps doctor` before retiring the legacy files individually. The legacy uninstaller can recursively remove its whole toolkit directory.

## Use the standalone EXE tools

Verify and extract `superpower-shell-tools-<version>-windows-x64.zip` into a retained, version-specific directory. No CLI registration or system PowerShell installation is required. Keep `runtime`, scripts, launchers, manifests, and `standalone-tools.cat` together. Do not copy individual EXEs elsewhere.

```powershell
# From the extracted tools root; diagnostics do not execute the target tool.
./windows/bluetooth/reset-bluetooth-adapter.exe --sps-launcher-diagnostics
./windows/system/get-system-info.exe
```

The builder compiles one native launcher and stages it as an EXE for each discovered core command. The launcher verifies package integrity and dispatches to that command's script using the shared portable runtime. Signed releases require trusted, timestamped launcher and catalog signatures. An unsigned development build is marked `releaseReady: false`.

Default tool output goes beneath `%LOCALAPPDATA%\SuperpowerShell\output`; an absolute `SPS_OUTPUT_ROOT` overrides it, while explicit tool output parameters take precedence. To upgrade, extract the complete new version into a fresh folder, verify it, and update your shortcuts or scheduled tasks. To remove it, retire those references and remove its extracted folder; preserve wanted output separately.

## Use the Windows UI

Verify and extract `superpower-shell-ui-<version>-windows-x64-portable.zip`, retaining its full folder tree. Launch `SuperpowerShell.UI.exe`. Install PowerShell 7 separately if `pwsh` is unavailable. The project's minimum Windows target is build 17763; clean-machine runtime acceptance is still required for supported deployment environments.

The portable UI includes its .NET and Windows App SDK runtimes plus `windows/cli/sps.ps1`, Windows scripts, and `script-style` helpers. It does **not** bundle the standalone tools package's portable PowerShell runtime. The bridge searches `PATH` for a shell; its legacy `powershell` fallback should not be treated as satisfying the toolkit's PowerShell 7 requirement.

If PowerShell 7 is installed outside `PATH`, set an explicit executable path before launching:

```powershell
$env:SPS_UI_POWERSHELL_EXE = 'C:\Program Files\PowerShell\7\pwsh.exe'
./SuperpowerShell.UI.exe
```

The bridge also supports `SPS_UI_SPS_SCRIPT` and `SPS_TOOLKIT_ROOT` overrides. Leave them unset for ordinary portable use so the app discovers its bundled backend. Confirm the command catalog loads and run a read-only command such as `get-system-info`. Diagnostics are written to `%LOCALAPPDATA%\SuperpowerShell\ui\superpowershell-ui-debug.log`. Remote monitoring is optional; see [monitoring configuration](./docs/installer-packaging.md#optional-winui-monitoring).

To upgrade the portable UI, close it and extract the new complete package into a fresh directory, then update its shortcut. To remove it, close it and remove its extracted folder. Logs and exported results are separate data. Optional MSIX installation is a separate deployment path described below.

## Cross-platform installer and Linux / WSL

`windows/cli/install-toolkit.ps1` offers feature selection, logging, interactive installation, and plan-only operation. Its Windows defaults include the toolkit, CLI, and alias helper. It does not install the WinUI application or build standalone EXEs. Use it instead of also running the dedicated CLI installer for the same payload.

```powershell
pwsh ./windows/cli/install-toolkit.ps1 -Platform Windows -PlanOnly -AcceptDisclaimer -NonInteractive
pwsh ./windows/cli/install-toolkit.ps1
```

Interactive installation requires typing `ACCEPT`; automation requires `-AcceptDisclaimer -NonInteractive`. Reusing an existing installation root requires `-Force`. This broader installer defaults to `C:\Superpower Shell\Admin Toolkit` on Windows, unlike the dedicated CLI installer's per-user payload root. Inspect its plan before choosing a layout.

On Linux / inside WSL, extract `superpower-shell-<version>-linux.tar.gz` and run the Bash tools directly, or use PowerShell 7 for the optional installer:

```bash
tar -xzf superpower-shell-1.2.0-linux.tar.gz -C /path/to/empty/destination
cd /path/to/empty/destination
bash ./linux/tasks/run-linux-quick-triage.sh --help

# Optional managed copy with shell aliases and offline documentation:
pwsh ./windows/cli/install-toolkit.ps1 \
  -Platform Linux -Features linux-toolkit,linux-aliases,docs-bundle \
  -InstallRoot ~/.local/share/superpower-shell/admin-toolkit \
  -AcceptDisclaimer -NonInteractive
```

Substitute the actual archive version and create the destination first. Follow the installer's printed instructions to source its Linux alias file. Individual tools may need additional operating-system utilities or privileges; review their help. The Windows CLI's `sps uninstall` is not a Linux uninstaller. Keep track of the Linux install root and shell references when replacing or removing a deployment.

## Build prerequisites

Building packages and installing packages are separate operations. End users do not need compilers, Node.js, or the .NET SDK for the portable distributions.

| Build | Required tooling |
| --- | --- |
| Script-installable CLI ZIP | PowerShell 7; no native compiler or .NET publish step. The package contains shared script helpers, not a PowerShell engine. |
| Standalone EXE ZIP | Windows x64, PowerShell 7, Visual Studio / Build Tools with MSBuild and the MSVC v143 x64 C++ toolchain, Windows SDK including x64 SignTool, and the pinned official PowerShell 7.6.5 archive. The builder can download the archive or accept a local copy. Release signing also needs a valid private-key Code Signing certificate and timestamp service access. |
| WinUI build / portable ZIP | Windows, PowerShell 7, .NET SDK 8.0.424 (see the UI's `global.json`, with latest-patch roll-forward), Windows SDK / WinUI build tooling, and NuGet access for restore. CI pins the SDK to 8.0.424. |
| Linux tarball | Linux / WSL with Bash, `tar`, `sha256sum`, and ordinary filesystem utilities. |
| Documentation website | Node.js >=22.12.0 and npm; use `npm.cmd ci` with the committed lockfile. Documentation CI uses Node 22.21.1. PowerShell is required for documentation contract checks. |

## Prepare a new release

1. Select the intended source commit and review its diff, branch, test results, and package boundaries. Disable private development extensions. Review [private tools](./docs/private-tools.md) and the [public-release review](./docs/public-release-review.md). That review requires a fresh reviewed core snapshot for a public repository; existing private history must not be published as part of an ordinary release.
2. Choose a three-part version and update both `VERSION` and `ModuleVersion` in `windows/cli/SuperpowerShell/SuperpowerShell.psd1`. Windows CLI builders and CI reject mismatches. Update `CHANGELOG.md`, README version text, and examples affected by the release. Do not use a builder override to disguise a different source version.
3. Restore and verify documentation, then run the repository checks:

   ```powershell
   npm.cmd ci
   npm.cmd audit --audit-level=moderate
   npm.cmd run docs:build
   npm.cmd run test:docs
   pwsh -NoProfile -File ./tests/test-ci-smoke.ps1
   pwsh -NoProfile -File ./tests/test-all.ps1
   ```

   `test-all.ps1` runs deterministic tests by default. Environment checks are opt-in; package acceptance is a separate gate. Review skips and prerequisites rather than interpreting them as successful live checks. See [test tiers](./tests/README.md).
4. Build from the reviewed source using the commands below or the Windows workflow. Keep all package families at the same version and commit. Local builders do not create CI's aggregate provenance manifest automatically.
5. Verify actual archives and perform clean-machine installation and execution acceptance. Complete signing, third-party redistribution notices, and public snapshot review before public binary distribution.
6. Prepare release notes describing changes, prerequisites, package choices, checksums, and known limitations. Publish only the reviewed artifacts to the intended release destination after those gates pass. Building a ZIP or uploading an Actions artifact is not itself a GitHub Release.

### Build the Windows CLI ZIP

```powershell
$releaseVersion = (Get-Content ./VERSION -Raw).Trim()
$windowsRelease = "./output/release/$releaseVersion/windows"
pwsh ./windows/cli/build-windows-cli-package.ps1 -OutputDirectory $windowsRelease
```

Produces `superpower-shell-cli-<version>-windows-x64.zip` and `.zip.sha256`. It stages Windows core scripts, the module, installers, shared script helpers, authored documentation, version, and notices. It excludes UI and withheld categories. This is a script package, not an EXE compilation.

### Build the standalone Windows tools ZIP

```powershell
# Unsigned development build; not suitable for release publication:
pwsh ./windows/cli/build-windows-standalone-tools.ps1 -OutputDirectory $windowsRelease

# Signed release build; replace the placeholder with your certificate thumbprint:
pwsh ./windows/cli/build-windows-standalone-tools.ps1 `
  -OutputDirectory $windowsRelease `
  -SigningCertificateThumbprint '<release-code-signing-thumbprint>' -RequireSignature
```

Use `-PlanOnly` to inspect the build plan. `-PowerShellArchivePath` accepts an already downloaded official 7.6.5 Windows x64 ZIP; the builder validates its pinned hash. It compiles and signs the launcher, stages command-specific EXEs and scripts, includes the runtime, creates the catalog and internal manifest, then writes `superpower-shell-tools-<version>-windows-x64.zip` and `.zip.sha256`. Do not hardcode a tool count: discovery determines the count for that source commit.

### Build the portable UI ZIP

```powershell
pwsh ./windows/ui/winui3/build-winui3.ps1 -Publish -Zip -Configuration Release
```

The helper restores and publishes the WinUI application, then bundles its private core backend. Output differs from the CLI builders:

- Published folder: `windows/ui/winui3/artifacts/publish/Release/win-x64/`.
- ZIP: `windows/ui/winui3/artifacts/superpower-shell-ui-<version>-windows-x64-portable.zip`.
- Adjacent SHA-256 file: the ZIP name followed by `.sha256`, generated by the helper.

Use a clean build workspace for release packaging; the helper copies into a stable publish directory, so old files must not be allowed to carry into a new release. `-Clean` invokes `dotnet clean`; it is not a guarantee that every old staged payload has been removed. A build without `-Publish` is a developer build, not the complete portable distribution.

For optional MSIX output, use `-Publish -Package`. Confirm that an actual `.msix` or `.msixbundle` was produced; the helper can warn without producing one. Local `-Publish -Package -Install` requires elevation, creates or reuses a development signing certificate, trusts it in `LocalMachine\TrustedPeople`, and can replace the existing app identity. Use that only for deliberate local deployment. Production MSIX distribution requires a publisher signing and trust strategy. The portable ZIP does not require that installation path. See [WinUI build details](./windows/ui/winui3/README.md).

### Build the Linux archive

From Linux / WSL at the repository root:

```bash
release_version="$(tr -d '[:space:]' < VERSION)"
OUTPUT_DIR="output/release/$release_version/linux" bash ./linux/build-linux-package.sh
```

Produces `superpower-shell-<version>-linux.tar.gz` and `.tar.gz.sha256`. It stages Linux core scripts, shared helpers, authored Markdown, notices, version, and the cross-platform PowerShell installer. Windows CI does not build this artifact.

## Automated Windows build versus release publication

[`Build Superpower Shell Windows Release Artifacts`](./.github/workflows/build-main-windows.yml) runs only by manual dispatch on `main`. Pushing a source branch or tag does not run this release workflow. It runs SPS smoke tests and monitoring tests, builds the CLI, builds and validates signed standalone tools, publishes the portable UI, writes checksums, and writes schema-2 `build-manifest.json` with source commit, workflow provenance, hashes, and standalone runtime/signature details.

The workflow requires repository secrets `SPS_CODE_SIGNING_PFX_BASE64` and `SPS_CODE_SIGNING_PFX_PASSWORD`. It imports the signing certificate for the build and removes temporary signing material afterward. Missing secrets fail the job; the workflow does not fall back to an unsigned release. Never place PFX files, passwords, or deployment configuration in source or release archives.

Download the artifact named `superpower-shell-<version>-main-<run-number>` from the successful Actions run. Its configured retention is 30 days. It contains three Windows ZIPs, their checksums, and `build-manifest.json`. The workflow has read-only repository contents permission and no GitHub Release creation or asset-upload step. It is not triggered by version tags. A durable GitHub Release, release notes, and asset publication are separate work; Linux packaging and docs-site deployment are separate too.

Local and CI portable UI staging both exclude `ui`, `purple` and `_restricted_red` from the backend, include license notices, and write `.sps-core-distribution`. The paths are maintained separately, so inspect the actual archives and checksums for each release. Use the generated package manifest for command counts. Optional MSIX staging and installation remain separate acceptance work.

## Verify a package before release or installation

For a Windows ZIP and its adjacent checksum, compare the first checksum token with the calculated SHA-256:

```powershell
$archive = './path/to/superpower-shell-cli-1.2.0-windows-x64.zip'
$expectedHash = ((Get-Content -LiteralPath "$archive.sha256" -Raw).Trim() -split '\s+')[0]
$actualHash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
if ($actualHash -ine $expectedHash) { throw 'Package checksum mismatch.' }
```

On Linux, calculate `sha256sum` for the downloaded archive and compare with the adjacent file. The builder can record a build-directory path in that file, so `sha256sum -c` may require the original layout. A matching hash establishes agreement with that checksum; obtain both files from the intended trusted release source. Standalone signature/catalog checks provide additional publisher and integrity checks.

Before publishing, record the source commit, artifact names, hashes, and verification results, then complete these checks:

- Inspect archive entries for expected scripts, runtime files, version, license/notices, and core-only boundaries. Exclude private categories, build logs, secrets, local configuration, caches, and prior artifacts. CLI and Linux packages explicitly include `INSTALLATION.md` and authored `docs/` guides for offline use; consult the repository guide for the independent UI and standalone packages.
- Extract the CLI in a disposable environment, preview and perform installation, check `sps doctor`, `sps status`, catalog discovery, module loading/completion, upgrade, and uninstall. Do not use an installed developer copy as proof of package completeness.
- Run `pwsh ./tests/test-standalone-tools.ps1 -PackagePath <tools-zip-path>` for launcher, manifest, output, and tamper acceptance. Verify trusted timestamped signatures and `releaseReady: true` for releases. Exercise safe representative EXEs from an extraction path containing spaces.
- Test the UI on a Windows machine without the checkout or installed CLI. Supply PowerShell 7, confirm bundled-backend discovery, and run a read-only command. A successful compilation does not prove clean-machine installation or MSIX deployment.
- Extract and exercise the Linux archive on Linux / WSL, checking dependencies, output, installer plan, and optional aliases. Windows source checks do not establish Linux runtime acceptance.

Generated output is ignored by Git. Keep CLI, standalone, Linux, and checksum artifacts under `output/`; the UI helper uses its ignored `artifacts/` directory. Commit source, version, changelog, and documentation changes, not packages or machine-specific verification output. Review the actual snapshot and destination before public publication.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| `sps` is not found | Open PowerShell 7, run `Get-Module -ListAvailable SuperpowerShell`, check the install plan and `$env:PSModulePath`, then `Import-Module SuperpowerShell`. A CMD shell does not discover a PowerShell module command. |
| Tab completion is missing | Import the module in this shell first. A previous installer's child process cannot register completion in the parent shell. Check the limited name-completion scope above. |
| UI opens but commands fail | Confirm PowerShell 7 resolution, review bridge overrides and the local debug log, and verify the extracted backend tree is intact. |
| EXE reports missing or altered files | Re-extract and verify the complete versioned package; check catalog trust and signatures. Do not mix files across releases or bypass integrity checks. |
| Signing build fails | Verify Code Signing EKU, certificate validity/private-key access, SignTool availability, and timestamp connectivity. CI also needs both signing secrets. |
| Version mismatch | Align `VERSION` and the CLI module manifest, then rebuild all intended products from the same commit. |
| New release does not appear in `sps status` | An Actions artifact alone is not a release. Check the release destination/API and cached status; `sps update` refreshes the check. Offline or unavailable checks do not block local tools. |

Further reference: [CLI guide](./windows/cli/README.md), [installer and packaging](./docs/installer-packaging.md), [standalone tools](./docs/standalone-tools.md), [release process](./docs/release-process.md), and [test tiers](./tests/README.md).

## Verified Integration Contracts

Installed CLI branding resolves the toolkit using `SPS_TOOLKIT_ROOT`, the installed module's `sps.config.psd1`, and a source-layout fallback. The branding file belongs at `<toolkit>/script-style/branding.ps1`; it does not belong beside the user's PowerShell profile. A separate module root is supported. If a stale environment override selects the wrong checkout, clear it or set it to the intended toolkit before importing the module again. The installed-branding fixture stages module and toolkit in different temporary directories and checks a fresh PowerShell process.

Default core outputs belong to the selected core `output` directory; explicitly supplied absolute output paths remain caller-controlled. The private companion uses its own default output directory and explicit development activation. Source extensions are disabled by the `.sps-core-distribution` marker in CLI, UI and Linux packages; standalone tools use the package manifest and private runtime. Installing a package never installs private commands or their source.

Workflow success means the invoked steps completed under that workflow's contract. It does not prove telemetry collection or detection. Windows security suite and private workflows preserve step errors in their reports and propagate failure. The core Windows suite normally performs DNS queries; use `-DnsHosts @()` to omit that step. The private Local base kit forwards this empty scope. Linux suite/triage return nonzero when their child-step summaries contain errors. Output directories are reused: choose a fresh run directory when stale artifact identity would matter.

WinUI requires PowerShell 7; legacy Windows PowerShell is not a fallback. `SPS_UI_POWERSHELL_EXE` is an explicit operator-controlled executable override. The portable UI includes the SPS backend but not the standalone tools' PowerShell runtime. The workbench buffers process output, and cancellation does not roll back changes or guarantee a retained partial history entry.

Standalone packaging verifies the full-file catalog at build/acceptance time. Each launch verifies its selected script, launcher, runtime executable and required support files; it does not rehash every runtime DLL before startup. Archive checksums establish byte consistency with the supplied checksum. Trusted signing supplies publisher authenticity under the configured trust policy. Neither replaces operational acceptance on the target OS.

Linux cleanup execution treats an approved plan's command column as shell source, and its CSV reader does not implement a general quoted-CSV parser. Treat the plan as executable code from a trusted operator, inspect it in full, and do not consume untrusted/imported plans. A typed, non-shell cleanup executor is tracked as separate engineering work.
