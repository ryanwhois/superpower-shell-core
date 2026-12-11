# Native investigation acceptance

Use an unlocked, standard-integrity Windows desktop with English Windows file pickers, PowerShell 7 and an unpackaged x64 workbench binary. Run this fixture alone on the desktop because it verifies keyboard focus and the real file dialogs.

```powershell
pwsh -NoLogo -NoProfile -STA -File ./tests/native/test-investigation-ui.ps1 -ExecutablePath <path-to-SuperpowerShell.UI.exe>
```

The fixture reads the real core catalog, opens the scope dialog, starts a synthetic investigation, observes streamed output, cancels and inspects the retained evidence. It exports the cancellation summary, reopens the manifest, and checks the search control after narrowing the window. OS file-pickers are constrained to the launched window and the filename is checked before submission. Run-specific test data is removed afterwards. The same fixture can target an extracted portable executable. Archive contents, the packaged backend, signing, screen-reader use, high contrast and alternate display scaling require their own checks.
Use the same command with `-Scenario Completed` or `-Scenario Unavailable` to check successful and partially denied synthetic reports. The default `Cancelled` journey covers the real Open and Save dialogs.

Use `-Scenario Extension` to exercise filename completion with real keystrokes. The fixture checks caret placement, clearing the field, typing the suggested or an alternative suffix, and entering a full path with spaces and an uppercase extension.

For explicit acceptance of a real local collection, supply `-Scenario Local -ToolkitRoot <extracted-core-root>`. This launches the chosen executable with its real backend, collects local host, software, service and performance evidence, and verifies that the application can display a saved artifact. The genuine run stays under the current user's local SuperpowerShell investigations directory. The console reports collector statuses and the manifest path.
