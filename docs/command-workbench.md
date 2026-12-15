# Guided Command Workbench

The Windows desktop app turns the SPS catalog into a searchable, typed command form. It uses the same scripts and execution guards as the CLI. Use it to discover a command, inspect its parameters, preview the invocation, and review results without repeatedly looking up syntax.

## Privacy and Storage

Choose **More Actions → Privacy and Storage** to inspect storage paths, open folders and view usage statistics. Turn off **Record Command Usage** to stop new usage records across windows sharing the same usage folder. Existing records, debug logs and investigation files remain available. Command output defaults to the portable installation's output directory and can vary by command. Inspect older version folders for previous exports.

## Update the Workbench

Open **More Actions (…) → Check for Updates** to query the latest stable release from `ryanwhois/superpower-shell-core`. No check runs at startup. Choose **Install and Open** to download the Windows x64 portable ZIP, verify its SHA-256 checksum and package version, and start the new copy under `%LOCALAPPDATA%\Programs\Superpower Shell\Workbench\<version>`. Existing sessions and shortcuts stay on the old version. Pin the new executable to use it on subsequent launches.

Publishers should attach both `superpower-shell-ui-X.Y.Z-windows-x64-portable.zip` and its matching `.zip.sha256` file to the stable `vX.Y.Z` release. Both come from the same GitHub release, so the checksum protects against corruption and does not provide independent publisher authentication.

## Investigate This PC

Select **Investigate This PC** to review the local collection and its output directory. **Run** collects host facts, installed software, up to 300 service records and a ten-second performance sample. Results show the coverage of each step. Select a JSON or CSV artifact to read a text preview, or export the summary. **Open Investigation** reopens the saved `investigation.json` offline.

PowerShell uses the same profile. Supply a new directory for each run.

```powershell
sps run-windows-quick-triage -Profile InvestigateThisPC -OutputDirectory (Join-Path $PWD ([guid]::NewGuid().ToString()))
```

To compare two saved runs, choose **Compare Investigations**, select the earlier and later manifests, and run the comparison. Each section shows its coverage and the changes supported by those observations. For task and update comparisons, select the additional inventories on both runs or pass `-IncludeDriftInventories` on the CLI.

The workbench retains the last 65,536 characters of each process stream and marks truncated output. Cancelling retains the available output in history and completed steps on disk. A run interrupted before finalisation reopens as incomplete.

## Usage Statistics

Open **History & Diagnostics** and choose **Usage Statistics** to see how often a command was selected, started and finished, its failed and cancelled runs, and its mean completed duration. This covers commands dispatched by the desktop workbench, including guided investigations. Direct CLI invocations are outside this count.

Each workbench window writes an ordered JSON Lines journal to `%LOCALAPPDATA%\SuperpowerShell\ui\usage`. The sequence number orders events within a window. UTC timestamps allow comparison across windows. Run IDs connect start and finish events, so an unmatched start remains visible after an interruption. Records contain the catalogue command identifier, outcome and duration. Debug logs and command results remain separately available.

## First Run

For a portable build, extract the entire Windows x64 ZIP and open `SuperpowerShell.UI.exe`. Keep its bundled scripts beside the executable and make PowerShell 7 available as `pwsh`. Running `sps` in PowerShell opens the CLI dashboard. Both interfaces use the same commands.

From a development checkout, open PowerShell in `windows/ui/winui3` and run:

```powershell
dotnet run --project ./SuperpowerShell.UI/SuperpowerShell.UI.csproj `
    --configuration Debug --runtime win-x64 `
    -p:Platform=x64 -p:WindowsPackageType=None `
    -p:WindowsAppSDKSelfContained=true -p:ApplicationManifest=
```

This uses the repository's pinned .NET SDK family and launches an unpackaged app. It requires the Windows build prerequisites described in the [WinUI developer guide](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/ui/winui3/README.md). A portable release ZIP includes its own SPS backend; keep that folder intact.

1. Search for a command by name, category, description, or script path. Try `compare-performance-evidence` to inspect a form without collecting host data.
2. Select the command. Double-click opens **Configure**; it does not execute the command.
3. Complete required fields. Choose explicit values for switches and constrained choices. Empty optional text fields and **Use command default** omit the parameter.
4. Review the **Command Preview**. **Copy Command** produces a PowerShell invocation for a shell where `sps` is available.
5. Choose **Run**. The app opens **Results**, reports the exit code, and keeps **Cancel Run** available while the child process is running.

## Parameter Behavior

The catalog describes declared parameter types, unconditional required fields, `ValidateSet` choices, help text, and default expressions. Discovery parses the script; it does not execute parameter defaults. Displayed expressions such as `$null` are descriptions of the script's default, not values automatically supplied by the app.

| Input | Behavior |
| --- | --- |
| Switch | Choose default, `true`, or `false`. Explicit `false` is preserved. |
| Boolean | Choose default, `true`, or `false`; the CLI binds the declared Boolean type. |
| `ValidateSet` | Choose from the values declared by the script. |
| Text | Content is forwarded literally, including whitespace and the words `true` and `false`. |
| Required Value | Missing unconditional required fields produce inline feedback before execution. |
| Advanced Arguments | Append explicit argument tokens, including common PowerShell parameters and empty values. |

For a command with multiple parameter sets, select a set to narrow the form. Array controls accept one literal value per line. The preview repeats the parameter name for each array element. File and directory fields support browsing and typed paths. When a single-file field indicates a preferred extension, type the first letter of a filename and the workbench inserts the suffix after the caret. For example, typing `r` into an empty **BaselineJson** field produces `r.json`. Continue typing `eport` to get `report.json`. Typing `.json` yourself keeps one suffix. You can also enter a different extension, paste a complete path, or clear the field.

PowerShell remains the final authority for parameter sets, complex types, custom validation attributes, permissions, and runtime prerequisites. Commands with older name-only metadata retain text fields; use advanced arguments for explicit switch syntax when connected to an older backend.

Commands declaring `SupportsShouldProcess` expose **Preview changes (-WhatIf)**. This forwards PowerShell's built-in preview flag. Other script-specific acknowledgements and guards still apply. A command without this capability does not show the checkbox.

## Advanced Argument Grammar

This field is a token editor. It does not evaluate PowerShell expressions, variables, pipelines, command substitutions, or script blocks. Use single or double quotes to group text. Backslashes are literal, including a trailing backslash in a quoted Windows path. Double a matching quote to include it inside a quoted value. Inside double quotes, a backtick can escape a double quote or another backtick.

```text
-OutputDirectory "D:\Reports With Spaces\"
-Message ""
-Message "He said ""ready"""
-Label 'O''Brien'
-WhatIf
```

This replaces the earlier backslash-escaped quote convention: use doubled quotes for embedded quotes. Unclosed quotes, line breaks, and null characters produce inline errors. Changing commands clears the previous command's form and advanced arguments.

## Results and Repeat Work

Command Output streams the script’s progress and results. Error Output displays the separate error stream. For scripts using the shared output helper, the workbench reports fresh declared output files and their sizes. An inventory can finish successfully with zero matching items. Check its summary and artifact path before interpreting an empty table.

- **History.** Completed runs retain their original command, inputs, output, errors, exit code, and elapsed time for the current session, up to 200 entries.
- **Restore Configuration.** Select an entry under **History & Diagnostics**, then restore its inputs for inspection. Execution still requires Run.
- **Save Results.** Export the displayed completed run as JSON using the native file picker. The export includes command arguments and output, so choose a suitable destination for the information collected.
- **Pinned Commands.** Pin with the command action or Ctrl+P. Pins survive packaged and portable launches; recent commands remain session-local.
- **Cancellation.** Cancel requests termination of the launched process tree. It does not reverse work that the script has already performed.

## Navigation and Accessibility

Open **All Categories** beside **Quick Access** to choose a category. Each tag shows the command count. The picker displays your current selection. Choose **All Categories** to keep your search text, or **Clear** to reset both filters. **Quick Access** contains pins, recent commands and sorting. Below 900 effective pixels the browser sits above the workbench.

Native theme colors follow Windows light, dark, and contrast settings. Parameter descriptions, control names, inline validation, and status messages support keyboard and assistive-technology navigation.

| Shortcut | Action |
| --- | --- |
| Ctrl+F | Focus command search. |
| Ctrl+R | Run the current valid configuration. |
| Ctrl+P | Pin or unpin the selected command. |
| F5 | Refresh the catalog when idle. |
| Escape | Clear active browser filters. |

## Troubleshooting

- **Bluetooth Inventory Timed Out.** Map Bluetooth Surface displays progress as it queries Windows device providers. The workbench stops the collector after two minutes and reports exit code `124`. Inspect the last progress message in Results. The same CLI command has no workbench deadline.
- **Catalog Will Not Load.** Check PowerShell 7 availability, the backend path in diagnostics, and the local debug log. CLI JSON discovery must return a JSON document without a terminal banner.
- **Command Cannot Run.** Read the inline validation message, then inspect script help for parameter-set or runtime requirements. The app runs under the current user's privileges.
- **Command Location Is Missing.** The app resolves the catalog's relative path against the discovered toolkit. A PATH-only backend may provide execution without a locally resolvable source file.
- **Pins Cannot Be Saved.** Pins remain usable in the session. Persistent storage is `%LocalAppData%\SuperpowerShell\ui\pinned-commands.txt`.

See the [toolbox catalog](./toolbox-catalog.md), [performance investigation workflow](./windows-performance-investigation.md), and [repository roadmap](./project-roadmap.md) for further workflows and planned improvements.
