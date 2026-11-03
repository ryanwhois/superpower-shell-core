# BitLocker Tools

This folder contains BitLocker diagnostics and a separately guarded management
tool for Windows. Diagnostics are read-only. Management actions are explicit,
elevated, previewable, and never record recovery passwords or protector IDs.

## Commands

```powershell
# Inspect all BitLocker volumes, or provide one or more mount points.
pwsh .\windows\encryption\get-bitlocker-status.ps1
pwsh .\windows\encryption\get-bitlocker-status.ps1 -MountPoint C:, D:

# Check whether specific folders live on fully protected local volumes.
pwsh .\windows\encryption\test-bitlocker-folder-status.ps1 -FolderPath C:\Users\Public, D:\Backups

# Test the supported BitLocker query path for one local volume.
pwsh .\windows\encryption\test-bitlocker-readiness.ps1 -MountPoint C:

# Preview a management action before execution.
pwsh .\windows\encryption\manage-bitlocker.ps1 -Action Suspend -MountPoint C: -WhatIf
```

All reports use the repository `output/` directory by default. Custom report
paths can be provided through the documented `OutputJson` and `OutputCsv`
parameters where available.

## Interpreting Results

BitLocker protects volumes, not individual folders. A folder result of
`ProtectedByBitLocker` means its containing volume is fully encrypted and has
BitLocker protection enabled. Network folders are reported as
`RemoteOrUnknownVolume`, because their server-side encryption cannot be
determined from the local computer.

`Get-BitLockerVolume` commonly requires an elevated PowerShell session. If a
report shows `Access denied` or `CannotAssess`, reopen PowerShell as an
administrator and rerun the same read-only command. A Windows edition without
BitLocker support is reported as unavailable rather than treated as encrypted.

## Guarded Management

`manage-bitlocker.ps1` supports these native actions: TPM-only enablement for
an operating-system volume, disable/decryption, suspend/resume protection,
data-volume auto-unlock changes, and removal of a non-final protector. It does
not create, display, export, or back up recovery passwords. Use Windows
BitLocker management to create and securely store recovery material first.

All actual changes require an elevated PowerShell session, `-Execute`,
`-ConfirmationToken MANAGE_BITLOCKER`, and PowerShell's normal high-impact
confirmation. Start with `-WhatIf`, then run one reviewed action at a time:

```powershell
# Temporarily suspend protection for one restart.
pwsh .\windows\encryption\manage-bitlocker.ps1 -Action Suspend -MountPoint C: -WhatIf
pwsh .\windows\encryption\manage-bitlocker.ps1 -Action Suspend -MountPoint C: -Execute -ConfirmationToken MANAGE_BITLOCKER

# Resume protection after the maintenance window.
pwsh .\windows\encryption\manage-bitlocker.ps1 -Action Resume -MountPoint C: -Execute -ConfirmationToken MANAGE_BITLOCKER

# Begin decryption only after confirming the recovery path and business impact.
pwsh .\windows\encryption\manage-bitlocker.ps1 -Action Disable -MountPoint C: -WhatIf
```

Encryption and decryption may continue in the background. Rerun
`get-bitlocker-status.ps1` to confirm the terminal state. Do not remove a
protector unless a securely backed-up replacement exists.
