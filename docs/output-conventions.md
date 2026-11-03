# Generated Output Conventions

Tools run from a source checkout write generated artifacts beneath the
repository-level `output/` directory by default. The directory is ignored by Git
and is safe to remove with `Cleanup-Artifacts.ps1`. Standalone Windows EXEs use
`%LOCALAPPDATA%\SuperpowerShell\output` instead; callers can provide an absolute
`SPS_OUTPUT_ROOT`, and explicit output parameters retain precedence.

## Layout

Each tool owns a lowercase, kebab-case subdirectory:

```text
output/
  collect-host-facts/
    windows-host-facts.csv
    windows-host-facts.json
  run-linux-security-suite/
    linux-security-suite.csv
    linux-security-suite.json
  run-windows-security-suite/
    windows-security-suite.csv
    windows-security-suite.json
```

Generated filenames use lowercase kebab case. Tools create required parent
directories automatically. Explicit output overrides remain available, but
repository examples keep overrides beneath `./output/`.

## Runtime Initialization

PowerShell tools load `script-style/tool-runtime.ps1`. Bash tools load
`linux/utils/common.sh`. Both runtimes verify the canonical Superpower Shell
header when a tool starts and prepare declared output directories. Source-mode
PowerShell startup may repair an outdated header idempotently; packaged files
are immutable and are validated without rewriting.

`script-style/Add-BrandingToFiles.ps1` is the single branding implementation for
PowerShell and Bash. It preserves PowerShell help, Bash shebangs, and
script-specific comments, and repeated runs do not rewrite a current header.
