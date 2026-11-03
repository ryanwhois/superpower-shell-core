# PowerToys Run and Command Palette Integration

Microsoft PowerToys provides two launcher surfaces that can start Superpower Shell commands: PowerToys Run and the newer Command Palette. Both can invoke shell commands with the `>` activation command. This guide assumes the SPS CLI is already installed and `sps doctor` passes in a normal PowerShell 7 session.

## Prerequisites

1. Install PowerToys from Microsoft Store, WinGet, or the official PowerToys release page.
2. Install SPS with `pwsh ./windows/cli/install-sps.ps1`.
3. Open a new PowerShell 7 session and run `sps doctor`.
4. Confirm PowerToys Run or Command Palette is enabled in PowerToys Settings.

The launcher does not replace SPS installation and should not point directly at a source checkout that may move.

## PowerToys Run

PowerToys Run opens with `Alt+Space` by default. Its Shell plugin uses `>` as the default direct activation command. Verify that the Shell plugin is enabled in the PowerToys Run plugin manager, then use commands such as:

```text
> pwsh -NoProfile -Command "sps status"
> pwsh -NoProfile -Command "sps search firewall"
> pwsh -NoProfile -Command "sps list network"
> pwsh -NoProfile -Command "sps help test-dns"
```

Commands that emit substantial output are usually easier to review in Windows Terminal than in a transient launcher window.

## PowerToys Command Palette

Command Palette is the newer extensible PowerToys launcher. Open it with the shortcut configured in PowerToys Settings, choose **Run commands**, or type `>` followed by the command:

```text
> pwsh -NoProfile -Command "sps status"
```

PowerToys is actively evolving these launcher surfaces, so labels and default shortcuts may differ by installed version. The stable integration contract is the installed `sps` command, not a particular PowerToys plugin layout.

## Prefer Read-Only Launcher Commands

Good launcher candidates are discovery and posture commands:

- `sps status`
- `sps doctor`
- `sps categories`
- `sps list <category>`
- `sps search <text>`
- `sps help <command>`

Run state-changing tools in a visible PowerShell session where you can inspect parameters, confirmation prompts, output, and elevation. Do not add `-ExecutionPolicy Bypass`, suppress prompts, or create hidden launcher wrappers for administrative operations.

## Optional Windows Terminal Shortcut

For repeat use, create a normal Windows shortcut or Terminal profile that launches a visible shell:

```text
pwsh.exe -NoExit -NoProfile -Command "sps"
```

PowerToys can discover the shortcut through the Program plugin. This is more reviewable than maintaining many aliases that duplicate script paths and parameters.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| `sps` is not recognized | Open a new PowerShell 7 session and run `sps doctor`; reinstall if the module path is missing. |
| The shell command closes immediately | Use a Windows Terminal shortcut with `-NoExit` for commands that need inspection. |
| A command needs elevation | Open PowerShell or Windows Terminal explicitly as administrator, then review and run the command there. |
| PowerToys does not show shell results | Confirm the Shell or Run commands provider is enabled and check its configured activation command. |
| The launcher UI differs from this guide | Consult the documentation for the installed PowerToys version; Command Palette is replacing parts of the older Run experience. |

## Authoritative References

- [PowerToys Run](https://learn.microsoft.com/windows/powertoys/run)
- [PowerToys Command Palette](https://learn.microsoft.com/windows/powertoys/command-palette/overview)
- [PowerToys administrator mode](https://learn.microsoft.com/windows/powertoys/administrator)
- [SPS CLI reference](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cli/README.md)
