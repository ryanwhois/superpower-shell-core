// Builds the documentation navigation and local search from repository-authored pages.
import { defineConfig } from 'vitepress'

const repositoryUrl = 'https://github.com/ryanwhois/superpower-shell-core'

export default defineConfig({
  title: 'Superpower Shell',
  description: 'Operational documentation for the Superpower Shell cross-platform administration and security toolkit.',
  lang: 'en-US',
  base: process.env.DOCS_BASE || '/',
  cleanUrls: true,
  markdown: {
    config(md) {
      // Keep filesystem-relative links useful in GitHub/offline Markdown while
      // routing pages outside docs/ to source when rendering the docs website.
      md.core.ruler.after('inline', 'repository-source-links', state => {
        for (const token of state.tokens) {
          for (const child of token.children ?? []) {
            if (child.type !== 'link_open') continue
            const href = child.attrGet('href')
            if (href?.startsWith('../')) child.attrSet('href', `${repositoryUrl}/blob/main/${href.slice(3)}`)
          }
        }
      })
    },
  },
  lastUpdated: true,
  rewrites: {
    'README.md': 'index.md',
  },
  head: [
    ['link', { rel: 'icon', href: `${(process.env.DOCS_BASE || '/').replace(/\/?$/, '/')}favicon.ico` }],
    ['meta', { name: 'theme-color', content: '#17171a' }],
    ['meta', { name: 'color-scheme', content: 'dark light' }],
  ],
  themeConfig: {
    siteTitle: 'Superpower Shell',
    nav: [
      { text: 'Start Here', link: '/' },
      { text: 'Windows', link: '/windows-security-toolkit' },
      { text: 'Linux', link: '/linux-security-toolkit' },
      { text: 'Packaging', link: '/installer-packaging' },
      { text: 'GitHub', link: repositoryUrl },
    ],
    sidebar: [
      {
        text: 'Start Here',
        items: [
          { text: 'Documentation Home', link: '/' },
          { text: 'Windows command reference', link: '/command-reference' },
          { text: 'Responsible Use', link: '/responsible-use' },
          { text: 'Canonical Disclaimer', link: '/disclaimer' },
          { text: 'Cross-Platform Toolbox', link: '/cross-platform-toolbox' },
          { text: 'System Usage And Distribution', link: '/system-usage-and-distribution-architecture' },
        ],
      },
      {
        text: 'Operate',
        items: [
          { text: 'Guided Command Workbench', link: '/command-workbench' },
          { text: 'Windows Security Toolkit', link: '/windows-security-toolkit' },
          { text: 'Windows Integration', link: '/windows-integration' },
          { text: 'Windows Performance Investigation', link: '/windows-performance-investigation' },
          { text: 'Linux Security Toolkit', link: '/linux-security-toolkit' },
          { text: 'Linux Security Summary', link: '/linux-security-summary' },
          { text: 'Kali Container Quickstart', link: '/kali-container-quickstart' },
          { text: 'Software and Package Parity', link: '/software-package-parity' },
          { text: 'Toolbox Catalog', link: '/toolbox-catalog' },
        ],
      },
      {
        text: 'Install and Release',
        items: [
          { text: 'Installer and Packaging', link: '/installer-packaging' },
          { text: 'Standalone Windows Tools', link: '/standalone-tools' },
          { text: 'Release Process', link: '/release-process' },
          { text: 'Private Tools Boundary', link: '/private-tools' },
          { text: 'Public-Release Review', link: '/public-release-review' },
          { text: 'Generated Output', link: '/output-conventions' },
        ],
      },
      {
        text: 'Maintain',
        items: [
          { text: 'Documentation System', link: '/toolbox-documentation-portal' },
          { text: 'GitHub Pages Deployment', link: '/github-pages-deployment' },
          { text: 'Repository Review', link: '/repository-review' },
          { text: 'Project Roadmap', link: '/project-roadmap' },
          { text: 'Code Documentation Style', link: '/code-documentation-style' },
          { text: 'Contributing', link: '/contributing' },
          { text: 'PowerToys Integration', link: '/powertoys-integration' },
          { text: 'VS Code Theme Editing', link: '/vscode-theme-editing' },
        ],
      },
    ],
    search: {
      provider: 'local',
    },
    outline: {
      level: [2, 3],
      label: 'On This Page',
    },
    socialLinks: [
      { icon: 'github', link: repositoryUrl },
    ],
    editLink: {
      pattern: `${repositoryUrl}/edit/main/docs/:path`,
      text: 'Edit this page on GitHub',
    },
    footer: {
      message: 'Authorized use only. Review the responsible-use policy before operating the toolkit.',
      copyright: 'Superpower Shell',
    },
  },
})
