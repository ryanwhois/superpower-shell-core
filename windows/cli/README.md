# Superpower Shell CLI

`sps` is the branded PowerShell command interface for every script in the Windows toolkit. It discovers commands dynamically, so a newly added script becomes available without maintaining a separate registry.

For portable no-install EXE entrypoints, use the independent [Standalone Windows Tools](../../docs/standalone-tools.md) distribution. It does not replace or modify an installed SPS CLI.

## Install

Run the current-user installer from the repository root:

```powershell
pwsh ./windows/cli/install-sps.ps1
```

Open a new PowerShell 7 session, then verify the installation:

```powershell
sps doctor
```

Use `-Scope AllUsers` from an elevated session for a machine-wide installation. `-ToolkitRoot` and `-ModuleRoot` support custom or portable layouts, while `-PlanOnly` previews the destinations.

## Commands

```powershell
sps                              # Branded dashboard and quick reference
sps list                         # All Windows tools
sps list firewall                # One category
sps search inventory             # Search names and descriptions
sps help get-system-info         # Native PowerShell help
sps status                       # Version, update, and installation status
sps update                       # Refresh the release check
sps get-system-info              # Short execution form
sps run get-system-info          # Explicit execution form
sps system/get-system-info       # Category-qualified form
```

All arguments after the tool name are forwarded unchanged:

```powershell
sps test-dns -Hosts about.whoisryan.chatgpt.site
sps manage-windows-defender -Action Status
sps run-windows-security-suite -OutputDirectory ./output/run-windows-security-suite
```

Use `--no-animation` or `--no-color` for simple terminals. `sps list --json`, `sps categories --json`, `sps search <text> --json`, and `sps status --json` provide machine-readable discovery and status output.

## Dashboard and Navigation

Run `sps` without a command to open the dashboard. It shows:

- the installed version and cached release status
- command and category counts
- every available category with its tool count
- direct commands for browsing, searching, reading help, and running tools
- common starting points for inventory and triage

Use `sps list <category>` to narrow the catalog before reviewing a tool with `sps help <command>`. Commands can then be invoked by short name or as `<category>/<command>`.

## Version and Updates

`sps status` reports the installed version, update state, toolkit location, module location, and catalog size. `sps update` forces a fresh release check. Release results are cached for 24 hours; unavailable checks are cached for one hour so offline use remains responsive.

When a newer GitHub release exists, the dashboard and status command display its version and release URL. Update failures never block local command discovery or execution.

For controlled environments:

- Set `SPS_DISABLE_UPDATE_CHECK=1` to disable release checks.
- Set `SPS_UPDATE_CACHE_PATH` to relocate the status cache.
- Set `SPS_UPDATE_API_URI` to use an internal GitHub-compatible release endpoint.

## Uninstall

Remove the installed module and its installer-managed toolkit payload:

```powershell
sps uninstall
```

The command asks for explicit confirmation. Use `sps uninstall --what-if` to preview, `--keep-toolkit` to retain the deployed scripts, or `--yes` for an unattended uninstall. The installer records hashes for the files it owns. Uninstall preserves modified or unrelated files and toolkit roots registered with `-SkipToolkitCopy`. The [installation guide](../../INSTALLATION.md#upgrade-and-uninstall) covers version-specific roots and migration from earlier installers.

## Architecture

- `SuperpowerShell.psd1` and `SuperpowerShell.psm1` provide the installable module and `sps` dispatcher.
- `SuperpowerShellConsole.psm1` contains dependency-free branding, color, status, and task-backed progress utilities that can be extracted for other Superpower Shell tools.
- `sps.ps1` and `sps.cmd` provide a self-contained launcher for installed and portable layouts.

### Progress reporting

Use `Invoke-SpsProgressBar` for a bounded task. The action receives a progress object and reports completed work with `Update-SpsProgress`:

```powershell
Invoke-SpsProgressBar -Message 'Processing files' -TotalProgress $files.Count -Action {
	param($progress)

	for ($index = 0; $index -lt $files.Count; $index++) {
		# Perform work on $files[$index].
		Update-SpsProgress -Progress $progress -CurrentProgress ($index + 1) -Status $files[$index].Name
	}
}
```

For lifecycle control across multiple functions, use `Start-SpsProgress`, `Update-SpsProgress`, and `Complete-SpsProgress` directly. `Invoke-SpsSpinner` provides the same lifecycle for work without a measurable total. The helpers use PowerShell's standard progress stream, preserve action output, clear completed records, render success or failure, and rethrow task errors.

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Installer and Packaging](../../docs/installer-packaging.md)
- [Standalone Windows Tools](../../docs/standalone-tools.md)
- [Repository README](../../README.md)
