# Cross-Platform Toolbox

This repository now exposes paired Windows and Linux security toolboxes. Both sides emphasize read-only collection first, structured JSON and CSV artifacts, and a short path from a fast triage pass into deeper investigation.

## Fast Entry Points

- [Windows Security Toolkit](./windows-security-toolkit.md)
- Windows quick triage — `windows/tasks/run-windows-quick-triage.ps1`
- Windows security suite — `windows/tasks/run-windows-security-suite.ps1`
- Windows security report — `windows/tasks/generate-windows-security-report.ps1`
- [Linux Security Toolkit](./linux-security-toolkit.md)
- Linux quick triage — `linux/tasks/run-linux-quick-triage.sh`
- Linux security suite — `linux/tasks/run-linux-security-suite.sh`
- Linux security report — `linux/tasks/generate-linux-security-report.sh`

## Shared Working Pattern

1. Start with the suite or quick-triage entry point for the target host.
2. Review the generated report before diving into individual artifacts.
3. Pivot into host facts, recent executables, network exposure, software posture, and persistence checks.
4. Run authorized recon helpers only within explicitly approved scopes. Private validation tools are described in the [private tools boundary](./private-tools.md).
5. Use bundle-style collection only when you need a broader handoff package.

## Practical Commands

```powershell
pwsh ./windows/tasks/run-windows-quick-triage.ps1 -OutputDirectory output/run-windows-quick-triage
pwsh ./windows/tasks/run-windows-security-suite.ps1 -OutputDirectory output/run-windows-security-suite
pwsh ./windows/tasks/generate-windows-security-report.ps1 -InputDirectory output/run-windows-security-suite
```

```bash
bash ./linux/tasks/run-linux-quick-triage.sh --output-dir output/run-linux-quick-triage
bash ./linux/tasks/run-linux-security-suite.sh --output-dir output/run-linux-security-suite
bash ./linux/tasks/generate-linux-security-report.sh --input-dir output/run-linux-security-suite
```

## Remarks
- Windows scripts are PowerShell-first and fit best on native Windows hosts.
- Linux scripts are Bash-first and remain read-only unless a dedicated action script explicitly changes state.
- The README links the Windows and Linux toolboxes together so both tracks stay discoverable from the repo root.
