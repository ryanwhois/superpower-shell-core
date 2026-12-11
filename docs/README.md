---
layout: home

hero:
  name: Superpower Shell
  text: Operational Documentation
  tagline: Safe, reviewable Windows and Linux administration, diagnostics, security posture, and packaging workflows.
  actions:
    - theme: brand
      text: Explore the Command Workbench
      link: /command-workbench
    - theme: alt
      text: Browse the Toolbox
      link: /cross-platform-toolbox

features:
  - title: Windows Operations
    details: PowerShell tooling for host posture, network, updates, backup, cloud inventory, task reliability, and incident collection.
    link: /windows-security-toolkit
  - title: Linux Operations
    details: Bash tooling for system posture, detection, hardening, forensics, package review, and authorized recon.
    link: /linux-security-toolkit
  - title: Static and Searchable
    details: Every page is generated directly from repository Markdown and indexed for local, dependency-free browser search.
    link: /toolbox-documentation-portal
---

# Documentation

This directory is the source of truth for the Superpower Shell documentation site. The site generator compiles these Markdown files into static HTML; there is no separately maintained article manifest or search-content copy.

Before installing or running the toolkit, read the [canonical disclaimer](./disclaimer.md) and [responsible-use policy](./responsible-use.md).

## Operate the Toolkit

| Guide | Use It For |
| --- | --- |
| [Guided Command Workbench](./command-workbench.md) | Launch the Windows app, investigate this PC, reopen evidence offline, or inspect a command’s output and local usage statistics. |
| [Cross-Platform Toolbox](./cross-platform-toolbox.md) | Choose the Windows or Linux triage and reporting path. |
| [Windows Security Toolkit](./windows-security-toolkit.md) | Navigate the PowerShell operational and security modules. |
| [Windows Integration](./windows-integration.md) | Install SPS, run commands directly, and integrate with Windows automation. |
| [Linux Security Toolkit](./linux-security-toolkit.md) | Navigate Bash modules, guardrails, and suite entry points. |
| [Linux Security Summary](./linux-security-summary.md) | Review Linux scope, safety boundaries, and residual risks. |
| [Kali Container Quickstart](./kali-container-quickstart.md) | Build and use the repository’s repeatable Kali environment. |
| [Software and Package Parity](./software-package-parity.md) | Compare guarded inventory, planning, and execution flows across platforms. |
| [Toolbox Catalog](./toolbox-catalog.md) | Find major commands by capability. |
| [System Usage And Distribution Architecture](./system-usage-and-distribution-architecture.md) | Choose an invocation and workflow method; understand the core/private boundary and release status. |

## Install and Release

| Guide | Use It For |
| --- | --- |
| [Installer and Packaging](./installer-packaging.md) | Install SPS or build Windows and Linux release archives. |
| [Standalone Windows Tools](./standalone-tools.md) | Run all SPS commands as portable, shared-runtime Windows EXEs. |
| [Release Process](./release-process.md) | Prepare, build, inspect, and verify a versioned release. |
| [Generated Output Conventions](./output-conventions.md) | Understand artifact locations, names, and cleanup behavior. |

## Maintain and Publish

| Guide | Use It For |
| --- | --- |
| [Documentation System](./toolbox-documentation-portal.md) | Understand the Markdown-to-static-site architecture and maintenance contract. |
| [GitHub Pages Deployment](./github-pages-deployment.md) | Build and publish the static output, including private-repository visibility limits. |
| [Repository Review](./repository-review.md) | Review the verified inventory and current documentation gaps. |
| [Project Roadmap](./project-roadmap.md) | Follow prioritized product, reliability, documentation, and release improvements. |
| [Code Documentation Style](./code-documentation-style.md) | Apply repository comment, heading, and list conventions. |
| [Contributing](./contributing.md) | Prepare a focused, tested contribution. |
| [PowerToys Integration](./powertoys-integration.md) | Launch installed SPS commands from PowerToys Run. |
| [VS Code Theme Editing](./vscode-theme-editing.md) | Maintain the project’s optional editor-theme overrides. |

## Module References

Each platform category owns a focused README alongside its scripts:

- [Windows module index](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/README.md)
- [Linux module index](https://github.com/ryanwhois/superpower-shell-core/blob/main/linux/README.md)
- [SPS CLI reference](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/cli/README.md)
- [Test-suite reference](https://github.com/ryanwhois/superpower-shell-core/blob/main/tests/README.md)

Use the site search for workflow guidance and the module indexes for per-script parameter details.
