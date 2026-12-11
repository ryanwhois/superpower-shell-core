# SuperpowerShell WinUI 3 UI

This optional WinUI 3 project gives the toolkit a native Windows desktop
experience while still using the existing command bridge (`sps` CLI).

See the [guided command workbench guide](../../../../docs/command-workbench.md) for typed inputs, preview/copy, advanced argument grammar, history restoration, JSON result export, and keyboard shortcuts.

## Scope

- Runs from the same repository as an optional Windows sub-project.
- Discoverable commands are loaded from the existing `sps` command catalog.
- Search by display title or script identity. The guided investigation action previews collection scope and lets operators reopen saved evidence.
- History & Diagnostics includes local usage statistics. The ordered event journal and debug log serve different purposes.
- The command browser and workbench reflow into a stacked layout below 900
  effective pixels instead of compressing the desktop columns.
- Parameters are generated from passive type/required/allowed-value/help metadata, use accessible labels, and
  remain in a scrollable configuration canvas with persistent Run/Cancel
  controls.
- Configure, Results, and History & diagnostics have separate workbench tabs so
  command output is not squeezed beside parameter fields and log panels.
- Command runs support:
  - live validation of quoted, single-line raw arguments
  - Windows and UNC paths without backslash corruption
  - separately streamed output and errors, with the last 65,536 characters retained per stream
  - exit-code display
  - cancel/in-flight cancellation
  - command history with restorable configuration and elapsed time
  - clipboard copy of a literal PowerShell invocation before execution
  - native JSON result export
  - log folder open and asynchronous local monitoring
  - optional Sentry exception monitoring through the reusable `SuperpowerShell.Monitoring` assembly

The interface uses WinUI theme resources and follows the current Windows light,
dark, and high-contrast theme. Output, errors, invocations, and debug logs remain
selectable; console surfaces use a monospace font with independent horizontal
and vertical scrolling for long lines.

## Requirements

- Windows 10/11
- PowerShell 7+ (for script mode)
- Visual Studio with the Windows App SDK workload or a working `dotnet` + WinUI 3 toolchain
- .NET SDK with `net8.0-windows10.0.19041.0` support

## Build and Run

Use the local helper:

```powershell
cd windows/ui/winui3
./build-winui3.ps1
```

Build and run the intended x64 unpackaged development model directly:

```powershell
cd windows/ui/winui3
dotnet run --project ./SuperpowerShell.UI/SuperpowerShell.UI.csproj `
    --configuration Debug `
    --runtime win-x64 `
    -p:Platform=x64 `
    -p:WindowsPackageType=None `
    -p:WindowsAppSDKSelfContained=true `
    -p:ApplicationManifest=
```

## Optional install artifact

```powershell
cd windows/ui/winui3
./build-winui3.ps1 -Publish -Zip
```

This creates:

- `windows/ui/winui3/artifacts/`
  - build output (or publish output when `-Publish` is used)
  - `superpower-shell-ui-<version>-windows-x64-portable.zip` when `-Zip` is included

MSIX install option:

```powershell
cd windows/ui/winui3
./build-winui3.ps1 -Publish -Package -Configuration Release
```

If configured, the package output is emitted under:

- `windows/ui/winui3/artifacts/package/<Configuration>/<Runtime>/`

Artifacts include `.msix`/`.msixbundle` when MSIX creation succeeds.

### Making `-Package` emit a real MSIX

To make `-Publish -Package` produce an installable `.msix`/`.msixbundle`, the project needs WinUI packaging metadata in `SuperpowerShell.UI.csproj` (publisher, package identity, and related values). A typical property block looks like:

```xml
<PropertyGroup>
  <EnableMsixTooling>true</EnableMsixTooling>
  <PackageId>com.yourorg.superpowershellui</PackageId>
  <PackageDisplayName>SuperpowerShell UI</PackageDisplayName>
  <Publisher>CN=YourCompany</Publisher>
  <PublisherDisplayName>YourCompany</PublisherDisplayName>
  <ApplicationId>SuperpowerShell.UI</ApplicationId>
  <ApplicationTitle>SuperpowerShell UI</ApplicationTitle>
  <PackageDescription>SuperpowerShell Windows desktop toolkit frontend</PackageDescription>
  <Description>SuperpowerShell Windows desktop toolkit frontend</Description>
</PropertyGroup>
```

A signing certificate is then needed for local trust/installation workflows.

The current frontend includes:
- `Package.appxmanifest` with package identity and entrypoint mapping
- `Assets` placeholders for package-required logos
- Replace placeholder logos before distributing branded builds.

If package creation still fails, use `-Publish -Zip` and share the zip temporarily while manifest/certificate details are finalized.

To install a produced package locally (only when `.msix/.msixbundle` is present):

```powershell
cd windows/ui/winui3
./build-winui3.ps1 -Publish -Package -Install -Configuration Release
```

Run from an elevated PowerShell session if local policy requires install permissions.

Artifacts are placed under:

- `windows/ui/winui3/artifacts/package/<Configuration>/<Runtime>/` for MSIX-enabled outputs
- `windows/ui/winui3/artifacts/publish/<Configuration>/<Runtime>/` for regular publish binaries

For MSIX output, `Add-AppxPackage` is used for install.

## Debugging the UI

- Open the solution in Visual Studio / Rider and run with debugger:
  - `SuperpowerShell.UI.sln`
  - Breakpoints in `MainWindow.xaml.cs` and `Services/SpsBridge.cs` are recommended first targets.
- Debug output is emitted to the WinUI debug stream and file log:
  - `%LocalAppData%\SuperpowerShell\ui\superpowershell-ui-debug.log`
- If command execution fails:
  - Check `InvocationText` for exact command line text.
  - Check `OutputTextBox`/`ErrorTextBox`.
  - Open the log folder from the UI and review for launch/bridge errors.
  - Use the new `Refresh Log Tail` control to inspect recent runtime/debug lines in-app.
  - If startup or rendering exceptions are not surfaced, check the same log for `kind="exception"` entries.
  - Records use timestamped, single-line fields so the in-app tail and external tools can read them while the application is running.
  - Command arguments, stdout, and stderr stay in the UI and are not copied into monitoring breadcrumbs.
- UI layout and argument-parser contracts can be run from the repository root:
  - `pwsh ./tests/test-winui-layout.ps1`

## Monitoring architecture and Sentry

`SuperpowerShell.Monitoring` is a UI-independent .NET library. `IMonitoringService` fans records out to isolated `IMonitoringSink` implementations, so a failed local or remote sink cannot interrupt command execution. `FileMonitoringSink` writes on a background channel to keep disk I/O off the UI thread. `SentryMonitoringSink` uses the official Sentry .NET SDK and is created only when runtime configuration supplies a DSN.

Local monitoring is always enabled. To enable Sentry for a process without rebuilding the package:

```powershell
$env:SPS_SENTRY_DSN = "https://public-key@your-sentry-host/project-id"
$env:SPS_SENTRY_ENVIRONMENT = "production"
./SuperpowerShell.UI.exe
```

| Variable | Purpose |
| --- | --- |
| `SPS_SENTRY_DSN` | Package-specific Sentry DSN; falls back to `SENTRY_DSN`. |
| `SPS_SENTRY_ENABLED` | Set to `false` to force local-only monitoring even when a DSN exists. |
| `SPS_SENTRY_ENVIRONMENT` | Environment tag; falls back to `SENTRY_ENVIRONMENT`, then `production`. |
| `SPS_SENTRY_RELEASE` | Release override; falls back to `SENTRY_RELEASE`, then the packaged `VERSION`. |
| `SPS_SENTRY_TRACES_SAMPLE_RATE` | Optional performance trace rate from greater than `0` through `1`; tracing is otherwise off. |
| `SPS_SENTRY_DEBUG` | Enables Sentry SDK diagnostic output when set to `true`. |

Do not commit deployment values into the repository. The SDK has default PII collection disabled. Sentry receives exception type/message/stack data, sanitized operation tags, and safe lifecycle breadcrumbs; it does not receive raw SPS arguments, stdout, stderr, or the local log file. The UI flushes pending monitoring for up to two seconds when its main window closes.

## Runtime diagnostics and bridge context

The UI bridge can run `sps` in two modes:

- direct `sps` executable from `PATH`
- explicit PowerShell script path when `SPS_UI_SPS_SCRIPT` resolves to `windows\cli\sps.ps1`

Resolved bridge context and local/Sentry monitoring status are shown in the UI operation bar and can be correlated to the debug log.

Environment variables used by the bridge:

- `SPS_UI_SPS_SCRIPT` - explicit path for `sps.ps1`
- `SPS_TOOLKIT_ROOT` - fallback root for `windows/cli/sps.ps1`
- `SPS_UI_POWERSHELL_EXE` - override PowerShell executable

Troubleshooting command examples:

```powershell
$env:SPS_UI_SPS_SCRIPT = "C:\\path\\to\\superpower-shell\\windows\\cli\\sps.ps1"
$env:SPS_TOOLKIT_ROOT = "C:\\path\\to\\superpower-shell"
$env:SPS_UI_POWERSHELL_EXE = "C:\\Program Files\\PowerShell\\7\\pwsh.exe"
```

- To repro CLI failures quickly outside the UI, use the same environment variables in your shell:
  - `SPS_UI_SPS_SCRIPT`
  - `SPS_TOOLKIT_ROOT`
  - `SPS_UI_POWERSHELL_EXE`

## Runtime resolution

Resolution order in `SpsBridge`:

1. `SPS_UI_SPS_SCRIPT` (explicit override)
2. `SPS_TOOLKIT_ROOT` + `windows/cli/sps.ps1`
3. parent-folder search for `windows/cli/sps.ps1`
4. fallback to `sps` command from PATH

Debug log:

- Path: `%LocalAppData%\SuperpowerShell\ui\superpowershell-ui-debug.log`
- Click `Open Log Folder` in the UI to inspect.

## Environment overrides

- `SPS_UI_SPS_SCRIPT` - explicit path for `sps.ps1`
- `SPS_TOOLKIT_ROOT` - toolkit root for discovery fallback
- `SPS_UI_POWERSHELL_EXE` - explicit PowerShell executable
- `SPS_SENTRY_*` - package-specific remote-monitoring configuration described above

### Local installability note

For MSIX installability in developer loops:

- `-Package` requires valid package metadata in the `.csproj` and a trusted certificate on the target machine.
- You may temporarily distribute ZIP output while you prepare signing/trust for release channels.
- Re-run the same command with `-Zip` after `-Package` to capture the produced install artifact.
