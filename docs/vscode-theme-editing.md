# VS Code Theme Editing Guide

This runbook shows how to edit VS Code themes while keeping the visual baseline of Hacker X Theme - Matrix Green. Start with fast `settings.json` overrides when you only need local changes, then move to a custom theme extension when you want something reusable, shareable, or publishable.

**Scope**
- Target editor: Visual Studio Code desktop
- Baseline theme: `Hacker X Theme - Matrix Green`
- Goal: tune workbench chrome, syntax colors, and terminal legibility without losing the Matrix-style identity

**Choose The Right Path**
- Use `settings.json` overrides when you want the shortest path and do not need a packaged extension.
- Use a theme extension when you want version control, distribution, or a clean way to reuse the theme on multiple machines.

**Path 1: Edit The Active Theme In Settings JSON**

1. Press `Ctrl+Shift+P` and run `Preferences: Color Theme`.
2. Confirm that `Hacker X Theme - Matrix Green` is the active theme.
3. Run `Preferences: Open User Settings (JSON)`.
4. If you only want the changes in this repository, place the same settings in `.vscode/settings.json` instead of user settings.
5. Add a scoped `workbench.colorCustomizations` block for window chrome, tabs, panels, and the integrated terminal.
6. Add a scoped `editor.tokenColorCustomizations` block for syntax categories such as comments, strings, keywords, and functions.
7. Save the file and review the editor, terminal, sidebar, activity bar, and focused controls.

**Baseline Override Template**

Use this as the smallest safe starting point. Merge it into your existing settings instead of duplicating top-level keys.

```json
{
  "workbench.colorTheme": "Hacker X Theme - Matrix Green",
  "workbench.colorCustomizations": {
    "[Hacker X Theme - Matrix Green]": {
      "editor.background": "#050805",
      "editor.foreground": "#b7ffb7",
      "editor.lineHighlightBackground": "#0b150b",
      "editor.selectionBackground": "#114411",
      "editor.inactiveSelectionBackground": "#0b2b0b",
      "editorCursor.foreground": "#7dff7d",
      "sideBar.background": "#050705",
      "activityBar.background": "#020402",
      "statusBar.background": "#041004",
      "panel.background": "#040704",
      "terminal.background": "#030503",
      "terminal.foreground": "#a7fca7",
      "terminal.ansiGreen": "#5fff87",
      "terminal.ansiBrightGreen": "#9dff9d"
    }
  },
  "editor.tokenColorCustomizations": {
    "[Hacker X Theme - Matrix Green]": {
      "comments": "#4f7f4f",
      "strings": "#97ff97",
      "keywords": "#44ff77",
      "functions": "#d9ff7a",
      "types": "#7dffcc",
      "numbers": "#6fffd2"
    }
  }
}
```

**Demo Theme 1: Stock Matrix Tune**

Use this when you like the current theme and only want crisper contrast plus slightly cleaner terminal colors.

```json
{
  "workbench.colorTheme": "Hacker X Theme - Matrix Green",
  "workbench.colorCustomizations": {
    "[Hacker X Theme - Matrix Green]": {
      "editor.background": "#040704",
      "editor.foreground": "#c4ffc4",
      "editor.lineHighlightBackground": "#0a140a",
      "editor.selectionBackground": "#123d12",
      "editorCursor.foreground": "#86ff86",
      "editorWhitespace.foreground": "#1d351d",
      "activityBar.background": "#020302",
      "sideBar.background": "#050905",
      "statusBar.background": "#061106",
      "tab.activeBackground": "#081308",
      "tab.inactiveBackground": "#030503",
      "terminal.background": "#020402",
      "terminal.foreground": "#c8ffc8",
      "terminal.ansiBlack": "#0a100a",
      "terminal.ansiGreen": "#39ff6f",
      "terminal.ansiBrightGreen": "#7dff9b"
    }
  },
  "editor.tokenColorCustomizations": {
    "[Hacker X Theme - Matrix Green]": {
      "comments": "#547a54",
      "strings": "#a4ffa4",
      "keywords": "#38ff6f",
      "functions": "#ecff8b",
      "types": "#8cffd8",
      "numbers": "#78ffd8"
    }
  }
}
```

**Demo Theme 2: High-Contrast Console**

Use this when you spend most of the session in the integrated terminal, diff views, or log-heavy panes and need harder separation between surfaces.

```json
{
  "workbench.colorTheme": "Hacker X Theme - Matrix Green",
  "workbench.colorCustomizations": {
    "[Hacker X Theme - Matrix Green]": {
      "editor.background": "#010301",
      "editor.foreground": "#d7ffd7",
      "editor.lineHighlightBackground": "#0e1d0e",
      "editor.selectionBackground": "#1c5f1c",
      "editor.selectionHighlightBackground": "#143c14",
      "editorCursor.foreground": "#adff2f",
      "editorLineNumber.activeForeground": "#adff2f",
      "focusBorder": "#7dff7d",
      "contrastActiveBorder": "#5fff87",
      "sideBar.background": "#020402",
      "panel.background": "#010201",
      "terminal.background": "#000000",
      "terminal.foreground": "#e3ffe3",
      "terminalCursor.foreground": "#adff2f",
      "terminal.ansiGreen": "#00ff41",
      "terminal.ansiBrightGreen": "#7fff7f"
    }
  },
  "editor.tokenColorCustomizations": {
    "[Hacker X Theme - Matrix Green]": {
      "comments": "#5e8f5e",
      "strings": "#b8ff9d",
      "keywords": "#00ff41",
      "functions": "#fff47a",
      "types": "#9dffe8",
      "numbers": "#77fff0"
    }
  }
}
```

**Demo Theme 3: Low-Glare Night Session**

Use this when the stock neon look is tiring over a long session and you want the same family of colors with less brightness.

```json
{
  "workbench.colorTheme": "Hacker X Theme - Matrix Green",
  "workbench.colorCustomizations": {
    "[Hacker X Theme - Matrix Green]": {
      "editor.background": "#081008",
      "editor.foreground": "#a8d9a8",
      "editor.lineHighlightBackground": "#101810",
      "editor.selectionBackground": "#1a321a",
      "editorCursor.foreground": "#8bc98b",
      "activityBar.background": "#091109",
      "sideBar.background": "#0a120a",
      "statusBar.background": "#0b140b",
      "panel.background": "#091109",
      "tab.activeBackground": "#0c160c",
      "tab.inactiveBackground": "#081008",
      "terminal.background": "#091109",
      "terminal.foreground": "#a0cfa0",
      "terminal.ansiGreen": "#78c878",
      "terminal.ansiBrightGreen": "#9adf9a"
    }
  },
  "editor.tokenColorCustomizations": {
    "[Hacker X Theme - Matrix Green]": {
      "comments": "#628062",
      "strings": "#9ad39a",
      "keywords": "#7fd67f",
      "functions": "#c9d98a",
      "types": "#90cfc0",
      "numbers": "#88cfcf"
    }
  }
}
```

**Refinement Loop**

1. Change one surface at a time.
2. Save the settings file.
3. Check tabs, terminal output, diff colors, notifications, and input borders.
4. Keep the color family stable and adjust brightness, contrast, or saturation before replacing the palette entirely.

**Path 2: Build A Reusable Theme Extension**

Use this path when the settings-based version is stable and you want a proper extension you can version, share, or publish.

**Prerequisites**
- Node.js and npm installed
- VS Code installed locally
- The final color decisions already tested through `settings.json`

**Step-By-Step**

1. Create a new working folder for the theme package.

```powershell
mkdir hackerx-matrix-theme
Set-Location hackerx-matrix-theme
```

2. Install the Yeoman generator for VS Code extensions.

```powershell
npm install -g yo generator-code
```

3. Scaffold the extension.

```powershell
yo code
```

4. In the generator prompts, choose `New Color Theme`, give the theme a name, and keep the output as a dark theme.
5. Open the generated project in VS Code.
6. Locate the generated theme JSON under `themes/` and the contribution entry in `package.json`.
7. Copy the proven colors from your `workbench.colorCustomizations` block into the theme file's `colors` section.
8. Convert your syntax choices into `tokenColors` rules so the extension carries the same comments, strings, keywords, functions, types, and number colors.
9. Press `F5` to launch an Extension Development Host.
10. In the host window, run `Preferences: Color Theme` and switch to your new theme.
11. Iterate on the theme JSON until the packaged version matches the settings-based prototype.

**Example Theme JSON Fragment**

```json
{
  "$schema": "vscode://schemas/color-theme",
  "type": "dark",
  "colors": {
    "editor.background": "#040704",
    "editor.foreground": "#c4ffc4",
    "sideBar.background": "#050905",
    "statusBar.background": "#061106",
    "terminal.background": "#020402",
    "terminal.foreground": "#c8ffc8"
  },
  "tokenColors": [
    {
      "scope": [
        "comment",
        "punctuation.definition.comment"
      ],
      "settings": {
        "foreground": "#547a54"
      }
    },
    {
      "scope": [
        "string"
      ],
      "settings": {
        "foreground": "#a4ffa4"
      }
    },
    {
      "scope": [
        "keyword",
        "storage"
      ],
      "settings": {
        "foreground": "#38ff6f"
      }
    },
    {
      "scope": [
        "entity.name.function",
        "support.function"
      ],
      "settings": {
        "foreground": "#ecff8b"
      }
    }
  ]
}
```

**Packaging And Publishing**

- Use `vsce package` when you want a `.vsix` file for local installation.
- Publish only after the theme is stable across at least a few real language samples and terminal-heavy sessions.

**Validation Checklist**
- Open a file with comments, strings, numbers, types, and functions to confirm syntax balance.
- Open the integrated terminal and verify command output is readable at your usual font size.
- Check focused input borders, selections, active tabs, and status bar visibility.
- Review diff views or problem lists to make sure the neon-green bias does not hide warnings or errors.

**Rollback**
- Remove the scoped entries from `settings.json` if the override path is too aggressive.
- Switch themes from `Preferences: Color Theme` if you want to compare quickly.
- If you build an extension, disable it in the Extensions view instead of deleting the project immediately.

**Notes**
- Keep one preset per named intent. That makes it easier to compare tradeoffs instead of collecting minor green variants.
- If the theme should only apply to this repository, prefer `.vscode/settings.json` over global user settings.
