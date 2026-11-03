# Code Documentation Style

Use comments to explain intent, boundaries, safety decisions, and non-obvious control flow. Comments should help a maintainer understand why a block exists without narrating every statement.

## File-Level Documentation

PowerShell scripts should include comment-based help with a synopsis, description, relevant parameters, and at least one realistic example. Bash scripts should provide a short purpose statement, usage guidance when arguments are accepted, and a description of generated artifacts.

Keep operational details accurate when parameters, defaults, output paths, or safety behavior change.

## Function Documentation

Document functions with a concise purpose statement. Use PowerShell comment-based help for public or complex functions. For small private helpers, a short comment is sufficient when the name and parameters already make the contract clear.

Function and section labels use Title Case:

```powershell
# Local Artifact Cleanup
# Workflow Run Discovery
```

Avoid sentence-case labels such as `# Local artifact cleanup`. Full explanatory sentences remain normal prose and should end with punctuation.

## Procedural Block Comments

Long scripts often contain important work outside functions. Add a section comment before a meaningful phase such as:

- Argument Validation
- Runtime Initialization
- Data Collection
- Finding Evaluation
- Report Serialization
- Result Summary

Within a phase, comment loops, retries, fallbacks, destructive actions, data correlation, and transformations when their purpose or safety behavior is not immediately obvious. Do not comment routine assignments, obvious conditionals, or every command.

## Markdown Headings and Lists

Use Title Case for Markdown headings while leaving literal filenames, paths, commands, and code spans unchanged.

Use standard Markdown numbered lists:

1. First step.
2. Second step.
3. Third step.

Do not use `1)`, `2)`, or manually aligned alternatives.
