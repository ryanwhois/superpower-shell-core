# GitHub Pages Deployment

GitHub Pages is a static hosting service, not an open-source-only service. It can build from public or private repositories depending on the GitHub plan. Repository visibility and site visibility are separate decisions.

## Publication Boundary

Review the [public-release findings](./public-release-review.md) before deploying documentation. Pages publication is separate from repository visibility; build only the reviewed core documentation and do not upload private companion documentation or old generated output.

## Recommendation for This Repository

Use GitHub Pages if the Superpower Shell documentation is intended to be publicly readable. The repository is already hosted on GitHub, the output is fully static, custom Actions workflows are supported, TLS is automatic, and no application server is required.

This checkout’s GitHub repository is private and owned by a personal account. GitHub Pages for a private personal repository requires GitHub Pro (or another eligible paid plan), and the published site is public. Access-controlled private Pages sites require an organization on GitHub Enterprise Cloud. Do not enable Pages if the documentation itself must remain private under the current account model.

If private access is required without Enterprise Cloud, use a host that provides authentication or keep the generated site as an internal artifact. A private source repository alone does not make a Pages site private.

## Build Contract

| Item | Value |
| --- | --- |
| Source | Markdown in `docs/` |
| Generator | VitePress |
| Install | `npm.cmd ci` |
| Build | `npm.cmd run docs:build` |
| Output | `docs/.vitepress/dist/` |
| GitHub project base path | `/superpower-shell/` |
| Deployment workflow | `.github/workflows/docs-pages.yml` |

The workflow sets `DOCS_BASE=/superpower-shell/` so generated asset and page URLs work at `https://rhughes42.github.io/superpower-shell/`. A future custom domain should use `/` instead and provide the matching DNS and Pages configuration.

## Enable GitHub Pages

1. Review the entire documentation set for material that should not be public.
2. Confirm the GitHub account has a plan that supports Pages from this private repository.
3. In repository **Settings → Pages**, choose **GitHub Actions** as the source.
4. Merge or push the workflow and documentation changes to `main`.
5. Manually dispatch **Deploy Documentation to GitHub Pages** from the Actions tab.
6. Review the workflow and its reported environment URL.
7. Confirm navigation, search, source links, and the responsible-use notice on the deployed site.

Deployment is manual so merging documentation cannot publish a private repository’s contents by surprise. A separate check workflow builds and validates documentation changes on pull requests and pushes to `main`. The deployment workflow uses GitHub’s Pages artifact and deployment actions with only the permissions required by each job.

## Local Preview

```powershell
npm.cmd ci
npm.cmd run docs:build
npm.cmd run docs:preview
```

The preview uses a local root path. To reproduce the project-site base path locally, set `DOCS_BASE=/superpower-shell/` before the build.

## Publication Guardrails

- Treat all generated documentation as public unless private Pages access has been explicitly verified.
- Never publish generated host inventories, incident bundles, logs, credentials, or environment-specific output.
- Keep dependency installation locked with `npm ci` and commit `package-lock.json`.
- Keep generated output out of Git; the workflow publishes the build artifact directly.
- Review third-party Action version updates before changing the deployment workflow.
