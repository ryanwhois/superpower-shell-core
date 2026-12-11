# WinUI 3 Toolkit Frontend

This folder contains the optional WinUI 3 frontend for SuperpowerShell.

- `SuperpowerShell.UI/` - standalone WinUI project and app source
- [`SuperpowerShell.Monitoring/`](SuperpowerShell.Monitoring/README.md) - UI-independent monitoring contracts plus local-file and Sentry sinks
- `SuperpowerShell.Monitoring.Tests/` - behavioral tests for fan-out, failure isolation, and redaction
- `build-winui3.ps1` - local build/publish helper
- `generate-app-assets.ps1` - reproducible, source-owned terminal glyph images required by the package manifest; the five PNGs are tracked so a clean clone builds without generating them
- `SuperpowerShell.UI.sln` - solution wrapper for IDE workflows

For operator instructions, see the [workbench guide](../../../docs/command-workbench.md). For keyboard, file picker and cancellation fixtures against an extracted executable, see [native acceptance](../../../tests/native/README.md).

## Optional install model

- Developers can run directly from source for development.
- Optional release artifact can be produced by the build script with `-Publish` and `-Zip`.
- `build-winui3.ps1` is the authoritative deployment entrypoint for installable artifacts.

## Typical flows

- Dev loop:
  `cd windows/ui/winui3 && ./build-winui3.ps1`
- Run the unpackaged Debug build:
  `dotnet run --project ./SuperpowerShell.UI/SuperpowerShell.UI.csproj --configuration Debug --runtime win-x64 -p:Platform=x64 -p:WindowsPackageType=None -p:WindowsAppSDKSelfContained=true -p:ApplicationManifest=`
- Monitoring tests:
  `dotnet test ./SuperpowerShell.Monitoring.Tests/SuperpowerShell.Monitoring.Tests.csproj`
- Workbench layout and input contracts:
  `pwsh ../../../tests/test-winui-layout.ps1`
- Release zip:
  `cd windows/ui/winui3 && ./build-winui3.ps1 -Publish -Zip -Configuration Release`
- MSIX package:
  `cd windows/ui/winui3 && ./build-winui3.ps1 -Publish -Package -Configuration Release`
  - Output is now under `artifacts/package/<Configuration>/<Runtime>/`.
  - If the project metadata is incomplete, packaging may fall back to framework publish.
- If packaging metadata is incomplete, use zip for temporary redistribution:
  `cd windows/ui/winui3 && ./build-winui3.ps1 -Publish -Zip -Configuration Release`
- Local install (same machine):
  `cd windows/ui/winui3 && ./build-winui3.ps1 -Publish -Package -Install -Configuration Release`
- Local installation creates or reuses a `CN=SuperpowerShell` development
  code-signing certificate in `Cert:\CurrentUser\My` and trusts its public
  certificate in `Cert:\LocalMachine\TrustedPeople`. Run the install command
  from an elevated PowerShell session. Production distribution requires a
  publisher-owned release certificate or Microsoft Store signing.
- Explicit publish/package roots are under `./artifacts/publish/...` and `./artifacts/package/...`; `build-winui3.ps1` prints the active output directory.
- `-Install` requires appropriate package-install privileges in your PowerShell session (elevated shell may be required on some machines).

## Verification playbook

Use this order for a full installability pass:

1. Validate development prerequisites
   - `dotnet --version` works.
   - Windows App SDK tooling is available in your `dotnet` workload.
   - The x64 unpackaged `dotnet run` command above opens a responsive `Superpower Shell` window.

2. Create an MSIX and inspect output
   - `./build-winui3.ps1 -Publish -Package -Configuration Release`
   - Expected: one or more files under `artifacts/package/Release/win-x64` ending in `.msix` or `.msixbundle`.

3. Install on the same machine
   - `./build-winui3.ps1 -Publish -Package -Install -Configuration Release`
   - Expected: launch succeeds and package replaces previous install with same identity.

4. Run and capture runtime evidence
   - Launch app.
   - Resize below 900 effective pixels and confirm the command browser stacks
     above the workbench while both regions remain independently scrollable.
   - Check Configure, Results, and History & diagnostics; output should receive
     the full workbench width and long lines should scroll without wrapping.
   - Enter an unmatched quote in Advanced arguments and confirm Run is disabled
     with inline feedback; close the quote and confirm Run is enabled again.
   - Use **Refresh Log Tail** and confirm entries in `%LocalAppData%\SuperpowerShell\ui\superpowershell-ui-debug.log`.
   - Confirm bridge and `Monitoring: local file` or `Monitoring: local file + Sentry` context appears in the UI operation bar on activation.

Fallback checks:

- For environments without signing/trust ready:
  - `./build-winui3.ps1 -Publish -Zip -Configuration Release`
  - This produces a redistributable folder archive for local transport/diagnostics.
- If command execution fails:
  - confirm bridge variables in shell (see project README) and check the shared debug log path above.

## Known failure signals

- `No .msix/.msixbundle produced`:
  Packaging metadata or certificate trust is incomplete. Check `SuperpowerShell.UI.csproj` and `Package.appxmanifest`.
- `Add-AppxPackage` fails with signature/trust:
  Confirm the shell is elevated so the development certificate can be trusted
  in `Cert:\LocalMachine\TrustedPeople`. Production packages must be signed by
  the matching publisher certificate or Microsoft Store.
- `sps` command cannot start:
  Check `SPS_UI_SPS_SCRIPT`, `SPS_TOOLKIT_ROOT`, or PATH resolution and inspect `%LocalAppData%\SuperpowerShell\ui\superpowershell-ui-debug.log`.

## Build script output locations

- Artifacts root: `windows/ui/winui3/artifacts/`
- Build output: `windows/ui/winui3/SuperpowerShell.UI/bin/x64/<Configuration>/net8.0-windows10.0.19041.0/<Runtime>/`
- Portable publish output: `windows/ui/winui3/artifacts/publish/<Configuration>/<Runtime>/`
- MSIX package output: `windows/ui/winui3/artifacts/package/<Configuration>/<Runtime>/`
- Zip output: `windows/ui/winui3/artifacts/superpower-shell-ui-<version>-windows-x64-portable.zip`

See [SuperpowerShell.UI/README.md](SuperpowerShell.UI/README.md) for runtime behavior, environment overrides, and logging details.
