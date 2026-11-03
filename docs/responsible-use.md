# Responsible Use and Safety

## Purpose and Scope

This repository contains a curated toolkit developed for administration, diagnostics, operational review, and authorized security testing. Whether the repository is private, shared with collaborators, or distributed publicly, every use remains subject to the same authorization, safety, and data-handling requirements.

**Important context:**
- Repository versions are point-in-time releases; commands, dependencies, and platform behavior can change after publication.
- Documentation describes this repository only and makes no claim about separate internal tooling.
- Distribution prioritizes reviewability, education, and collaboration rather than automatic production readiness.
- Users should adapt, test, and customize these tools for their specific environments rather than treating them as production-ready utilities without validation.

## Tool Classification

The core contains administration, defensive assessment, and authorized reconnaissance tools. Purple-team validation and restricted-red tooling are withheld in a separate private companion while their scope and limits are defined. See the [private tools boundary](./private-tools.md). **Users are responsible for understanding their selected command and ensuring all operations remain within authorized scope.**

- **Blue team (defensive):** Hygiene, inventory, auditing, and hardening tools such as `windows/system`, `windows/firewall`, `windows/sysclean`, and `linux/hardening`. These aim to observe or improve system security posture within owned or authorized infrastructure.
- **Private Validation and Simulation:** Purple-team and restricted-red source is not included in core distributions. Its private status is not an authorization to operate it.
- **Reconnaissance and Active Probing:** Some core tools still enumerate remote systems or generate network traffic. Directory names do not determine operational risk; review each command's actual behavior and scope.

## Responsible Operation Requirements

- **Authorization and scope:** Obtain written approval and operate only on systems and networks you own or are explicitly permitted to test. Respect engagement rules, targets, and time windows. Do not use red or purple team tools outside of authorized testing windows or scopes.
- **Environment isolation:** Prefer lab or sandbox targets. Take backups/snapshots before running tools that modify state. Use read-only or dry-run modes where available. Validate behavior in controlled environments before any production application.
- **Least privilege:** Run with the minimum permissions needed; review parameters so commands do not escalate unnecessarily. Be especially cautious with tools that require administrative or root access.
- **Impact awareness:** Rate-limit scans, avoid production maintenance windows unless approved, and monitor for service degradation while tools run. Test impact in non-critical environments first.
- **Traceability:** Keep a local record of who ran what, when, and with which parameters. Avoid storing credentials in scripts or environment variables. Maintain audit trails for compliance and accountability.

## Data Handling and Hygiene

- Avoid collecting or storing PII, credentials, or production secrets in this repository. Sanitize any exports before sharing with others or committing to any repository.
- Do not commit run outputs (CSV/JSON/HTML, incident bundles, performance captures). Keep generated artifacts in temporary locations, and delete GitHub Actions artifacts/logs that contain host-specific or sensitive data.
- The source tree excludes generated operational output; continue to keep new run artifacts under ignored `output/` paths and remove them according to the applicable retention policy.
- When sharing results or collaborating with others, ensure all environment-specific, credential-bearing, or identifying information has been removed.

## Community Contribution and Adaptation

These tools are released to foster learning and collaboration:

- **Customize for your environment:** These scripts are starting points. Adapt them to match your organizational policies, naming conventions, and security requirements.
- **Contribute improvements:** If you enhance or fix these tools, consider contributing back via pull requests to benefit others.
- **Share responsibly:** When discussing or demonstrating these tools in educational contexts, emphasize the authorization and isolation requirements and provide guidance on safe usage.
- **Report issues:** If you discover bugs, security issues, or unintended behaviors, report them to allow for fixes that improve the tool for everyone.

## Legal, Ethical, and Warranty Notice

The complete legal and operational notice is maintained in one canonical document: [Responsible Use, Authorization, Warranty, and Liability Disclaimer](./disclaimer.md). It applies to every installer, script, module, document, generated output, and distribution of this toolkit.

**By using these tools, you acknowledge that you have read and understood both that disclaimer and this policy, possess the required authorization, and accept full responsibility for operating within all applicable laws, regulations, contracts, licenses, rules of engagement, and organizational policies.**
