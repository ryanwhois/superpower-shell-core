<#
.SYNOPSIS
    Validate the WinUI command workbench layout and input contracts.
.DESCRIPTION
    Covers XAML structure, responsive reflow, accessible labeling, theme-aware
    styling, readable result surfaces, and the free-form argument parser.
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'WinUI layout and input checks'

$repositoryRoot = Split-Path -Parent $PSScriptRoot
$uiRoot = Join-Path $repositoryRoot 'windows/ui/winui3/SuperpowerShell.UI'
$xamlPath = Join-Path $uiRoot 'MainWindow.xaml'
$appXamlPath = Join-Path $uiRoot 'App.xaml'
$codePath = Join-Path $uiRoot 'MainWindow.xaml.cs'
$parserPath = Join-Path $uiRoot 'Services/CommandArgumentParser.cs'

$icon = Join-Path $uiRoot 'Assets/Sps.ico'
$favicon = Join-Path $repositoryRoot 'docs/public/favicon.ico'
Assert-SpsEqual -Actual (Get-FileHash $icon).Hash -Expected (Get-FileHash $favicon).Hash -Message 'The desktop and documentation must ship the same SPS mark'
$iconBytes = [IO.File]::ReadAllBytes($icon)
Assert-SpsEqual -Actual ([BitConverter]::ToUInt16($iconBytes, 2)) -Expected 1 -Message 'The Windows icon must have an ICO directory'
$frameCount = [BitConverter]::ToUInt16($iconBytes, 4)
$dimensions = for ($index = 0; $index -lt $frameCount; $index++) {
    $width = $iconBytes[6 + 16 * $index]
    if ($width) { $width } else { 256 }
}
Assert-SpsEqual -Actual ($dimensions -join ',') -Expected '16,20,24,32,40,48,64,128,256' -Message 'The icon must include native sizes from the title bar to high-DPI Explorer'

$xamlText = Get-Content -LiteralPath $xamlPath -Raw
$appXamlText = Get-Content -LiteralPath $appXamlPath -Raw
$codeText = Get-Content -LiteralPath $codePath -Raw

Assert-SpsThrow -Action { [xml]'<Window><broken></Window>' | Out-Null } -Message 'The XML parser test precondition must detect malformed markup'
try {
	[xml]$xamlText | Out-Null
	Assert-SpsTest -Condition $true -Message 'MainWindow.xaml must be well-formed XML'
}
catch {
	Assert-SpsTest -Condition $false -Message "MainWindow.xaml must be well-formed XML: $($_.Exception.Message)"
}

try {
	[xml]$appXamlText | Out-Null
	Assert-SpsTest -Condition $true -Message 'App.xaml must be well-formed XML'
}
catch {
	Assert-SpsTest -Condition $false -Message "App.xaml must be well-formed XML: $($_.Exception.Message)"
}

foreach ($tabName in @('ConfigureTab', 'ResultsTab', 'DiagnosticsTab')) {
	Assert-SpsTest -Condition ($xamlText -match "x:Name=`"$tabName`"") -Message "The workbench must expose $tabName"
}
Assert-SpsTest -Condition ($xamlText -match 'SizeChanged="RootGrid_SizeChanged"') -Message 'The root layout must react to actual window size changes'
Assert-SpsTest -Condition ($codeText -match 'NarrowLayoutBreakpoint\s*=\s*900') -Message 'The responsive breakpoint must remain explicit and reviewable'
Assert-SpsTest -Condition ($codeText -match 'ApplyResponsiveLayout\(args\.NewSize\.Width\s*<\s*NarrowLayoutBreakpoint\)') -Message 'Window resizing must invoke deterministic responsive reflow'
Assert-SpsTest -Condition ($codeText -match 'Grid\.SetRow\(WorkspacePane,\s*2\)') -Message 'Narrow mode must move the workbench below the command browser'
Assert-SpsTest -Condition ($codeText -match 'HeaderCommandBar\.DefaultLabelPosition\s*=\s*CommandBarDefaultLabelPosition\.Collapsed') -Message 'Narrow mode must simplify header actions instead of squeezing their labels'
Assert-SpsTest -Condition ($xamlText -match 'VerticalContentAlignment="Stretch"') -Message 'Workbench tabs must stretch their content to the available result canvas'
Assert-SpsTest -Condition ($xamlText -match 'MinHeight="500"[\s\S]*x:Name="OutputTextBox"') -Message 'The results surface must reserve a substantial readable output canvas'
Assert-SpsTest -Condition ($appXamlText -match 'x:Key="ConsoleTextBoxStyle"') -Message 'Console output must use a shared readable style'
# Inspect the console style itself so formatting and unrelated style setters
# cannot create false failures or accidentally satisfy the output contract.
$appDocument = [xml]$appXamlText
$consoleStyle = $appDocument.SelectSingleNode("//*[local-name()='Style' and @*[local-name()='Key']='ConsoleTextBoxStyle']")
$consoleFont = if ($null -ne $consoleStyle) { $consoleStyle.SelectSingleNode("*[local-name()='Setter' and @Property='FontFamily']") }
$consoleHorizontalScroll = if ($null -ne $consoleStyle) { $consoleStyle.SelectSingleNode("*[local-name()='Setter' and @Property='ScrollViewer.HorizontalScrollBarVisibility']") }
Assert-SpsTest -Condition ($null -ne $consoleFont -and $consoleFont.GetAttribute('Value') -eq 'Consolas') -Message 'Console output must use a monospace font'
Assert-SpsTest -Condition ($null -ne $consoleHorizontalScroll -and $consoleHorizontalScroll.GetAttribute('Value') -eq 'Auto') -Message 'Long unwrapped output must remain horizontally navigable'
# Advanced input shares the console visuals, but must override the output-only
# read-only and multiline defaults or operators cannot edit a valid invocation.
$mainDocument = [xml]$xamlText
$advancedInput = $mainDocument.SelectSingleNode("//*[local-name()='TextBox' and @*[local-name()='Name']='RawArgsTextBox']")
$consoleReadOnly = if ($null -ne $consoleStyle) { $consoleStyle.SelectSingleNode("*[local-name()='Setter' and @Property='IsReadOnly']") }
Assert-SpsTest -Condition ($null -ne $advancedInput -and $advancedInput.GetAttribute('IsReadOnly') -eq 'False') -Message 'Advanced arguments must remain editable when reusing the read-only console style'
Assert-SpsTest -Condition ($null -ne $advancedInput -and $advancedInput.GetAttribute('AcceptsReturn') -eq 'False') -Message 'Advanced input must not accept line breaks that the argument parser rejects'
Assert-SpsTest -Condition ($null -ne $consoleReadOnly -and $consoleReadOnly.GetAttribute('Value') -eq 'True') -Message 'Result text must remain read-only when advanced input is enabled'
# WinUI compiles a Thickness resource used for scalar spacing, then fails when
# the window loads. Validate locally defined resources against these scalar slots.
$invalidSpacingResources = @(
	foreach ($spacing in $mainDocument.SelectNodes('//@Spacing | //@RowSpacing | //@ColumnSpacing')) {
		if ($spacing.Value -match '^\{(?:StaticResource|ThemeResource)\s+(?<key>[^}]+)\}$') {
			$resource = $appDocument.SelectSingleNode("//*[@*[local-name()='Key']='$($Matches.key)']")
			if ($null -ne $resource -and $resource.LocalName -ne 'Double') {
				"$($spacing.OwnerElement.LocalName).$($spacing.LocalName) uses $($resource.LocalName) resource $($Matches.key)"
			}
		}
	}
)
Assert-SpsEqual -Actual $invalidSpacingResources.Count -Expected 0 -Message "Scalar spacing must not consume Thickness resources: $($invalidSpacingResources -join '; ')"
Assert-SpsTest -Condition ($xamlText -notmatch '#[0-9A-Fa-f]{6,8}') -Message 'MainWindow must not introduce hard-coded theme colors'
Assert-SpsTest -Condition (([regex]::Matches($xamlText, 'AutomationProperties\.(?:Name|HelpText|LiveSetting)=')).Count -ge 15) -Message 'Interactive and live UI regions must have accessible automation metadata'
Assert-SpsTest -Condition ($xamlText -match 'TextChanged="RawArgsTextBox_TextChanged"') -Message 'Advanced arguments must validate while the operator types'
Assert-SpsTest -Condition ($codeText -match 'RawArgsValidationText\.Visibility\s*=\s*Visibility\.Visible') -Message 'Invalid arguments must produce visible inline feedback'
Assert-SpsTest -Condition ($codeText -match 'RunButton\.IsEnabled\s*=\s*!_isBusy\s*&&\s*_inputsAreValid') -Message 'Invalid inputs must disable command execution'
Assert-SpsTest -Condition ($codeText -match 'WorkbenchTabs\.SelectedItem\s*=\s*ResultsTab') -Message 'A command run must reveal the readable results surface'

Add-Type -LiteralPath $parserPath

$tokens = [SuperpowerShell.UI.Services.CommandArgumentParser]::Parse('-WhatIf -Count 3')
Assert-SpsEqual -Actual ($tokens -join '|') -Expected '-WhatIf|-Count|3' -Message 'Simple switches and values must retain order'

$tokens = [SuperpowerShell.UI.Services.CommandArgumentParser]::Parse('-OutputJson "D:\Reports With Spaces\result.json"')
Assert-SpsEqual -Actual ($tokens -join '|') -Expected '-OutputJson|D:\Reports With Spaces\result.json' -Message 'Quoted Windows paths must remain one argument'

$tokens = [SuperpowerShell.UI.Services.CommandArgumentParser]::Parse('-Path "\\server\team share\report.csv"')
Assert-SpsEqual -Actual ($tokens -join '|') -Expected '-Path|\\server\team share\report.csv' -Message 'UNC paths must preserve both leading separators'

$tokens = [SuperpowerShell.UI.Services.CommandArgumentParser]::Parse('-Message "value with ""quoted"" text"')
Assert-SpsEqual -Actual ($tokens -join '|') -Expected '-Message|value with "quoted" text' -Message 'Escaped quotation marks must remain inside a value'

Assert-SpsEqual -Actual ([SuperpowerShell.UI.Services.CommandArgumentParser]::Parse($null).Count) -Expected 0 -Message 'Blank input must produce no advanced arguments'
Assert-SpsThrow -Action { [SuperpowerShell.UI.Services.CommandArgumentParser]::Parse('-Path "unfinished') | Out-Null } -Message 'Unclosed quotes must be rejected' -MessagePattern '*Close the open quotation mark*'
Assert-SpsThrow -Action { [SuperpowerShell.UI.Services.CommandArgumentParser]::Parse("-One value`n-Two value") | Out-Null } -Message 'Multiline argument input must be rejected' -MessagePattern '*one line*'

if (-not (Complete-SpsTestSuite)) { exit 1 }
exit 0
