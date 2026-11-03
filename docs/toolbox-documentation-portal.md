# Documentation System

Superpower Shell uses a conventional static documentation pipeline: Markdown is authoritative, VitePress renders the pages, and GitHub Actions can publish the generated HTML to GitHub Pages. The browser search index is produced during the build from the rendered Markdown.

## Audiences

The documentation supports three primary audiences:

- Operators choosing a safe command or runbook.
- Maintainers reviewing repository structure, contracts, and release boundaries.
- Integrators linking the toolkit’s operational knowledge into another interface.

## Source and Build Contract

| Surface | Role | Maintained or Generated |
| --- | --- | --- |
| `docs/*.md` | Human-readable documentation and site pages. | Maintained. |
| `docs/.vitepress/config.mts` | Navigation, search, theme, and static-build configuration. | Maintained. |
| `docs/.vitepress/theme/` | Small Superpower Shell visual overrides. | Maintained. |
| `docs/public/` | Files copied unchanged into the static site. | Maintained. |
| `docs/.vitepress/dist/` | Deployable static HTML, CSS, JavaScript, and search data. | Generated and ignored by Git. |

The retired portal used hand-authored HTML plus separate content, template, and search JSON files. That model duplicated facts and could drift away from the Markdown. The current pipeline has one content source and generates navigation-ready pages and search data during the build.

## Information Architecture

The site groups pages by operator intent:

1. **Start Here** — authorization, safety, and platform selection.
2. **Operate** — Windows, Linux, Kali, parity, and catalog guidance.
3. **Install and Release** — installers, packages, release verification, and outputs.
4. **Maintain** — repository review, contribution conventions, integrations, and publishing.

The sidebar is deliberately explicit rather than derived from filename order. Adding a new document therefore requires both the Markdown file and one navigation entry in `docs/.vitepress/config.mts`.

## Local Workflow

```powershell
npm.cmd ci
npm.cmd run docs:dev
```

Create the production output and run the documentation checks with:

```powershell
npm.cmd run docs:build
npm.cmd run test:docs
```

The production build fails on unresolved internal Markdown links. The PowerShell documentation test additionally checks required pages, navigation coverage, generated output, and stale references to the retired portal.

## Content Rules

- Keep operational facts in Markdown, not in theme components or generated assets.
- Prefer links to focused module READMEs over copying parameter tables into multiple guides.
- Date inventory snapshots and regenerate the counts before updating them.
- Distinguish read-only audits, plans, guarded execution, and state-changing commands.
- Do not claim a runtime, package, release, or external service was verified unless that check actually ran.
- Keep sensitive host output and credentials out of documentation examples and generated artifacts.

## Deployment Boundary

The build is hosting-neutral static output. GitHub Pages is the recommended host when the documentation is intended to be public and the repository plan supports Pages. See [GitHub Pages Deployment](./github-pages-deployment.md) for the repository’s private-source and public-site implications.
