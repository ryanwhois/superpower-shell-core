# Public-Release Review

Reviewed on 4 October 2026. This is an engineering release-readiness review, not a legal opinion or a guarantee that every historical object is safe to disclose.

This is the historical review of the legacy repository. The November integration creates the separately supplied `superpower-shell-core` from a reviewed source snapshot without that repository's Git objects. The historical visibility and artifact observations below describe their stated review date; current installation and binary-release requirements are in [INSTALLATION.md](../INSTALLATION.md).

## Decision

**Do not change the existing repository to public.** GitHub visibility was verified as private during this review. The current source split prepares a core distribution, but earlier commits still contain withheld tooling, generated packages, and machine-specific logs.

The recommended public-release path is a fresh repository initialized from an explicitly reviewed core snapshot. Preserve the existing repository as a private development archive. Do not carry over its Git directory, branches, tags, historical release files, or Actions logs. Rewriting and force-pushing the existing history is a separate operation and was not performed.

## Findings and Actions

| Finding | Evidence | Action or Remaining Gate |
| --- | --- | --- |
| Withheld tooling was discovered and packaged as ordinary core commands. | Windows purple and restricted-red categories, plus Linux purple validation. | Separate companion checkout and explicit development extension opt-in; core workflows and package boundaries exclude these categories. |
| Earlier history contains the withheld source. | Restricted-red changes include commits `f739834`, `cf2c27f`, and `09780c9`. | A normal deletion commit is insufficient. Keep this history private and prepare a fresh reviewed public snapshot. |
| Generated build packages and logs were tracked. | WinUI debug AppPackages, runtime MSIX bundles, nested build logs, and binary logs. | Remove them from the current tracked tree while retaining local files; add ignore rules. Earlier versions remain in private history. |
| Historical logs contain local machine information. | User-profile paths in build logs, including a historical file named `$log`. | Exclude historical objects and previously generated artifacts from any public snapshot. |
| Core inputs could become executable shell source. | Linux TLS probe interpolated targets into `bash -lc`; Azure inventory used `Invoke-Expression`. | Pass inputs through argument arrays/positional shell parameters; verify with inert regression fixtures. |
| Linux initialization could rewrite a running script. | A real package build failed after the shared initialization hook ran the branding migration against its caller. | Keep source migration explicit; runtime initialization no longer edits source files. |
| Local documentation builds could enter packages. | CLI and Linux builders recursively copied the documentation tree. | Package authored Markdown only, excluding website caches and old generated output. |
| Linux package omitted the project license. | Its staging list copied version and README but not LICENSE. | Include the existing Apache-2.0 license in the Linux payload. |
| Redistribution notices were incomplete across package families. | The existing third-party notice covers selected Windows runtime components, not a verified transitive inventory. | Include project license and existing notices in CLI, Linux, and UI payloads; complete the component/license inventory before public binary release. |
| Operational risk remains in core. | Reconnaissance, cloud inventory, Defender exclusions, firewall changes, cleanup, and other administration actions remain. | Review actual behavior and authorization controls; category separation alone is not a safety certification. |

## Source-Removal Update

On 23 October 2026, the authorised source-removal change deleted the 30 retained private originals from the current core tree after the companion copies had been SHA-256 verified. This resolves the current-tree issue described in the earlier review, subject to fresh source-boundary validation on the intended merge commit. It does not remove the source from historical Git objects or make the existing repository suitable for public visibility.

## Scope and Limits of the Scan

The pre-change repository had 217 reachable commits and 389 tracked files. A targeted scan examined 1,916 reachable text blobs for selected GitHub, AWS, OpenAI, Slack, JWT, and private-key patterns. It found no matches for those formats. Generic password-like literals reviewed in simulations were fake fixtures, not substantiated credentials. Ten binary blobs were not inspected by that text scan.

This is not proof that the repository never contained credentials. The scan cannot exclude unknown formats, encoded values, secrets inside binaries, unreachable objects, external copies, or hosted data beyond the inspected API responses. If an actual exposed credential is identified, rotate or revoke it; source deletion is not credential remediation.

Two historical MSBuild binary logs were additionally decompressed and checked without finding the tested high-confidence credential patterns; both contained local profile paths. Git history also contains author email addresses, including two that are not noreply addresses. Treat identity disclosure as part of the snapshot review.

The GitHub API returned no releases and no retained Actions artifacts at review time. That does not audit all workflow logs, caches, pull-request attachments, forks, past downloads, or external backups. The API response did not establish whether secret-protection features are enabled.

The root contains the Apache License 2.0 and identifies the project copyright, but GitHub's license classification returned `NOASSERTION`; verify license recognition and intended terms before launch. This review did not establish a complete contribution/third-party provenance inventory or clear every redistributed binary. Preserve applicable notices and review dependency redistribution terms before publishing built distributions.

## Public Snapshot Acceptance

The 4 October 2026 verification recorded 22 of 24 deterministic suites passing; its two failures reflected the retained private originals in the repository-conventions and Git-index boundary checks. The authorised 23 October source-removal change addresses those current-tree failures, but fresh deterministic, package, and documentation validation is required before relying on updated counts. The Windows app, archive, and documentation findings below remain historical review evidence; these checks do not include signed release packaging or clean-machine installation.

1. Finish and verify the private companion extraction; ensure the core snapshot contains neither private source nor symlinks/nested checkouts leading to it.
2. Select only reviewed source files. Exclude Git history, local configuration, environment files, credentials, operational evidence, binaries, logs, generated websites, and build outputs.
3. Review the chosen snapshot for secrets, personal data, provenance, and remaining tool behavior. Check documentation and examples as well as executable files.
4. Run the core deterministic tests, dependency audit, documentation build, and relevant package checks with private extensions disabled.
5. Inspect actual release archives, notices, and checksums. Do not reuse packages generated before the extraction.
6. Review the concrete snapshot and intended GitHub visibility before publishing it. Repository visibility and documentation-site visibility are separate decisions.

See [private tools and development setup](./private-tools.md) for the separation contract and [release process](./release-process.md) for the ordinary build workflow. Passing source-boundary tests does not discharge the history and publication gates above.
