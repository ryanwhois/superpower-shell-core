---
description: "Use when creating or editing source code or executable project scripts. Strictly enforces meaningful comments with file headers, section/function comments, and concise inline notes when context is not obvious."
name: "Meaningful Commenting Standard"
applyTo: "**/*.{ps1,psm1,psd1,sh,bash,zsh,py,js,ts,tsx,jsx,html,css,scss}"
---

# Meaningful Commenting Standard

- This is a strict hard rule for in-scope files.
- Treat comments as required context, not decoration.
- Every new or significantly changed file should include a short header comment that states purpose, inputs, outputs, and major side effects.
- Every function should have a short block comment (or doc-style comment where idiomatic) describing behavior, key parameters, and return/result shape.
- Add block comments before large logical sections to explain intent, assumptions, and ordering when the flow is not immediately obvious.
- Use inline comments for small, non-obvious decisions (edge cases, workarounds, security checks, parsing caveats). Keep them brief and factual.
- Avoid redundant comments that restate code line-by-line.

## Scope

- Applies only to project-authored source files and executable scripts.
- Do not apply this standard to generated outputs, vendored dependencies, third-party imports, or external mirrors.

## Exclusions

- Exclude any file under common third-party or generated paths such as `node_modules/`, `vendor/`, `third_party/`, `dist/`, `build/`, `.next/`, `out/`, `coverage/`, and minified bundles.
- Exclude lockfiles and machine-generated artifacts unless a human-maintained source file is being edited directly.
- Comments should read as authored by project maintainers, not by tooling.

## File-Type Notes

- For PowerShell scripts, prefer comment-based help and function-level comments for public entry points.
- For shell scripts, include a file header and section comments around command groups, safety checks, and cleanup.
- For web/source files (JS/TS/CSS/HTML), keep comments close to complex logic or uncommon styling/layout constraints.

## Exceptions

- If a file format does not support comments (for example strict JSON), document rationale in the nearest supporting file (README or adjacent docs) and keep names/structure self-explanatory.
