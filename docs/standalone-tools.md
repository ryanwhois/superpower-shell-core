# Standalone Windows Tools

The Windows x64 standalone distribution exposes every SPS-discoverable command
as an EXE while sharing one private PowerShell runtime. Extract the complete ZIP
before running a tool; individual EXEs are not movable outside that versioned
folder.

Each launcher verifies its script, the package manifest, its own binary, and the
portable runtime against `standalone-tools.cat`. Release packages require a
trusted, timestamped catalog signature. Local unsigned builds retain catalog and
SHA-256 integrity checks but are explicitly marked `releaseReady: false`.

Run a tool with the same parameters as its PowerShell script:

```powershell
./windows/bluetooth/reset-bluetooth-adapter.exe -WhatIf -Verbose
```

Inspect launcher resolution without executing the tool:

```powershell
./windows/bluetooth/reset-bluetooth-adapter.exe --sps-launcher-diagnostics
```

Packaged tools write omitted outputs beneath
`%LOCALAPPDATA%\SuperpowerShell\output\<tool>` by default. Set an absolute
`SPS_OUTPUT_ROOT` before launch to select another root; explicit tool output
parameters always take precedence.

Aggregate commands require the complete, version-matched folder. The scheduler
registers sibling suite and triage EXEs directly. To load the convenience aliases
into the current shell, run `register-windows-command-aliases.exe`, then execute
the dot-source command it prints. `-PersistProfile` adds that generated wrapper
file to the current user's PowerShell profile idempotently.

## Local build

Unsigned development package:

```powershell
pwsh ./windows/cli/build-windows-standalone-tools.ps1 `
    -OutputDirectory ./output/release/1.2.0/windows
```

Use `-PowerShellArchivePath` for an already-downloaded official 7.6.5 Windows
x64 ZIP. Official releases additionally pass `-SigningCertificateThumbprint`
and `-RequireSignature`; the certificate must be currently valid, have a private
key and Code Signing EKU, and produce RFC 3161 SHA-256 timestamps.
