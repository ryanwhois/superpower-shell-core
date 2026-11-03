# Tests

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Validation scripts for the toolkit. Tests exit `0` on success and `1` on failure. Every test is classified in `test-suite.psd1` as deterministic, environment-dependent, package-dependent, sample, or orchestrator behavior. `test-all.ps1` is the complete repository runner; `test-ci-smoke.ps1` remains the faster required CI boundary.

See [CONTRIBUTING.md](../CONTRIBUTING.md) for test authoring guidelines and CI integration details.

## Test Scripts

| Script                                    | Coverage                                 | Notes                                                                                                |
| ----------------------------------------- | ---------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| `test-all.ps1`                            | Complete classified repository suite     | Runs all deterministic tests; environment and standalone-package tiers are explicit options.         |
| `test-ci-smoke.ps1`                       | Basic CI smoke validation                | Safe to run on any host.                                                                             |
| `test-suite-manifest.ps1`                 | Test inventory and safety tiers          | Fails when any test script is missing from `test-suite.psd1` or classified more than once.           |
| `test-command-contracts.ps1`              | All 139 Windows command entrypoints      | Validates parsing, names, help, parameters, strict startup, output defaults, and reserved options.    |
| `test-generators.ps1`                     | GUID and random data generators          | Checks RFC vectors, deterministic output, formats, ranges, and invalid inputs.                       |
| `test-tool-runtime-contracts.ps1`         | Shared source/package runtime            | Uses a synthetic package for output containment, catalog, integrity, and mixed-package failures.     |
| `test-data-transformations.ps1`           | Deterministic report transformations     | Uses temporary backup, Bluetooth, task, update, directory, ZIP, and suite-manifest fixtures.          |
| `test-release-contracts.ps1`              | Builders, launcher, signing, provenance  | Exercises standalone `-PlanOnly` and validates release workflow/native launcher contracts.           |
| `test-winui-layout.ps1`                   | WinUI layout and input contracts         | Validates responsive reflow, accessible labels, readable output surfaces, and raw argument parsing.   |
| `test-monitoring-library.ps1`             | WinUI monitoring MSTest entrypoint       | Runs the reusable .NET monitoring project from the repository-level test suite.                       |
| `test-sps-console-demo.ps1`             | Console UI demo                          | Renders the shared banner, section, status, and progress bar output without running toolkit scripts. |
| `test-sps-progress.ps1`                 | Sps progress lifecycle                 | Verifies task reporting, state transitions, output preservation, and failure propagation.            |
| `test-disclaimer-consistency.ps1`         | Canonical disclaimer wiring              | Prevents installer, README, and policy references from maintaining divergent disclaimer copies.       |
| `test-sps-cli.ps1`                        | SPS module, discovery, and forwarding    | Uses an isolated script fixture; does not modify the host.                                           |
| `test-documentation-portal.ps1`           | Generated documentation validation       | Validates Markdown coverage, VitePress configuration, links, workflows, and optional static output.  |
| `test-installer-simulation.ps1`           | Installer plan-only simulation           | Validates installer parameter handling without writing files.                                        |
| `test-standalone-tools.ps1`               | Shared-runtime Windows EXE distribution  | Builds from the pinned local runtime archive and validates launchers, manifests, outputs, and tamper detection. |
| `test-network-suite.ps1`                  | Network triage and DNS helpers           | Requires network connectivity.                                                                       |
| `test-software-package-investigation.ps1` | Software/package investigation workflows | Runs on Windows; validates JSON/CSV output contracts.                                                |
| `test-windows-management-tooling.ps1`     | Windows management helpers               | Validates services, defender, and registry helpers.                                                  |
| `test-peripheral-support.ps1`             | Peripheral diagnostics and repair safety | Uses module-scoped mocks; never changes real PnP devices or services.                                 |
| `test-windows-security-toolkit.ps1`       | Windows security module scripts          | Requires Windows; some checks need elevated privileges.                                              |
| `test-linux-security-toolkit.ps1`         | Linux security module scripts            | Linux runtime checks are skipped on Windows hosts.                                                   |
| `test-system-audit.ps1`                   | Windows system audit scripts             | May require elevated privileges for some checks.                                                     |
| `test-bandwidth-monitor.ps1`              | Bandwidth monitoring utility             | Requires a network interface.                                                                        |
| `test-http-endpoints.ps1`                 | HTTP endpoint utility tests              | Requires outbound HTTP access.                                                                       |
| `test-new-functionality.ps1`              | Regression tests for new additions       | Expanded as new scripts are added.                                                                   |
| `sample-test.ps1`                         | Minimal sample template                  | Reference pattern for writing new tests.                                                             |

## Running Tests Locally

The guided workbench regression suite runs inert fixture commands through the real C# bridge and PowerShell child process. It checks catalog JSON, static metadata, literal arguments, Boolean binding, empty values, path resolution, bounded debug tails, and cancellation. It is included in the deterministic tier and CI smoke runner.

```powershell
pwsh ./tests/test-command-workbench.ps1
```

```powershell
# Run every deterministic repository test in isolated child processes.
pwsh ./tests/test-all.ps1

# Add live network, inventory, and package-manager tests.
pwsh ./tests/test-all.ps1 -IncludeEnvironment

# Include full standalone-package build and tamper acceptance.
pwsh ./tests/test-all.ps1 -PowerShellArchivePath ./output/cache/PowerShell-7.6.5-win-x64.zip
pwsh ./tests/test-all.ps1 -StandalonePackagePath ./output/release/1.2.0/windows/superpower-shell-tools-1.2.0-windows-x64.zip

# Write a machine-readable aggregate result when needed.
pwsh ./tests/test-all.ps1 -OutputJson ./output/tests/complete-suite.json

# Run the faster required entry points from the repository root.
pwsh ./tests/test-ci-smoke.ps1
pwsh ./tests/test-command-contracts.ps1
pwsh ./tests/test-tool-runtime-contracts.ps1
pwsh ./tests/test-data-transformations.ps1
pwsh ./tests/test-release-contracts.ps1
pwsh ./tests/test-sps-progress.ps1
pwsh ./tests/test-sps-console-demo.ps1
pwsh ./tests/test-sps-cli.ps1
pwsh ./tests/test-documentation-portal.ps1
pwsh ./tests/test-installer-simulation.ps1
pwsh ./tests/test-peripheral-support.ps1

# Validate monitoring fan-out, sink isolation, and sensitive-value redaction.
dotnet test ./windows/ui/winui3/SuperpowerShell.Monitoring.Tests/SuperpowerShell.Monitoring.Tests.csproj
```

The deterministic tier never requires elevation, live cloud credentials, outbound HTTP, or hardware changes. `-IncludeEnvironment` opts into the legacy network, system-inventory, bandwidth, HTTP, and package-manager checks documented by the manifest. Package acceptance remains separate because it requires either an existing ZIP or the pinned portable PowerShell archive. Some Linux runtime checks are intentionally skipped on Windows hosts when Bash or Linux-specific tools are unavailable.

## Navigation

- [Repository README](../README.md)
- [Documentation Index](../docs/README.md)
- [Linux Toolkit Modules](../linux/README.md)
- [Windows Toolkit Modules](../windows/README.md)
