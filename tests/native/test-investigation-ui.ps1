<#
.SYNOPSIS
    Exercise an unpackaged x64 workbench on the current interactive Windows desktop.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ExecutablePath,
    [ValidateSet('Cancelled','Completed','Unavailable','Local','Extension')][string]$Scenario = 'Cancelled',
    [string]$ToolkitRoot
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,WindowsBase,System.Windows.Forms
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class SpsNativeWindow {
    [DllImport("user32.dll", EntryPoint="SendMessageW")] public static extern IntPtr SelectEdit(IntPtr window, int message, IntPtr start, IntPtr end);
    [DllImport("user32.dll", EntryPoint="SendMessageW", CharSet=CharSet.Unicode)] public static extern IntPtr ReplaceEdit(IntPtr window, int message, IntPtr undo, string text);
    [StructLayout(LayoutKind.Sequential)] public struct GuiInfo { public uint Size, Flags; public IntPtr Active, Focus, Capture, MenuOwner, MoveSize, Caret; public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] public static extern bool GetGUIThreadInfo(uint threadId, ref GuiInfo info);
    [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr window, uint flag);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr window, int message, IntPtr argument, System.Text.StringBuilder text);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr window, uint flag);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr window, out int processId);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int width, int height, uint flags);
}
"@
$id = [guid]::NewGuid().ToString('N')
$scratch = Join-Path ([IO.Path]::GetTempPath()) "sps-native-$id"
[void][IO.Directory]::CreateDirectory($scratch)
$executable = (Resolve-Path -LiteralPath $ExecutablePath).ProviderPath
if ((Split-Path -Leaf $executable) -ne 'SuperpowerShell.UI.exe') { throw 'Expected the built SuperpowerShell.UI.exe.' }
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).ProviderPath
$start = [Diagnostics.ProcessStartInfo]::new($executable)
$start.UseShellExecute = $false
$start.WorkingDirectory = Split-Path -Parent $executable
if ($Scenario -eq 'Local') {
    if (-not $ToolkitRoot) { throw '-Scenario Local requires the real toolkit root.' }
    $selectedKit = (Resolve-Path -LiteralPath $ToolkitRoot).ProviderPath
    $realScript = Join-Path $selectedKit 'windows/cli/sps.ps1'
    if (-not (Test-Path -LiteralPath $realScript -PathType Leaf)) { throw 'Selected toolkit is missing its CLI backend.' }
    $start.Environment['SPS_TOOLKIT_ROOT'] = $selectedKit
    $start.Environment['SPS_UI_SPS_SCRIPT'] = $realScript
} else {
    $start.Environment['SPS_TOOLKIT_ROOT'] = $repo
    $start.Environment['SPS_UI_SPS_SCRIPT'] = Join-Path $PSScriptRoot 'fixture-backend.ps1'
    $start.Environment['SPS_NATIVE_FIXTURE_SCENARIO'] = $Scenario
}

$start.Environment['SPS_UI_USAGE_DIRECTORY'] = Join-Path $scratch 'usage'
$start.Environment['SPS_DISABLE_UPDATE_CHECK'] = '1'
$start.Environment['SPS_NATIVE_FIXTURE_ID'] = $id
$start.Environment['SPS_NATIVE_FIXTURE_DIR'] = $scratch
$start.Environment.Remove('SPS_EXTENSION_ROOT') | Out-Null
$start.Environment.Remove('SPS_PACKAGED_ROOT') | Out-Null
$process = [Diagnostics.Process]::Start($start)
$window = $null
$uia = [Windows.Automation.AutomationElement]
$desc = [Windows.Automation.TreeScope]::Descendants

function Wait-For([string]$Label, [scriptblock]$Poll, [int]$Seconds = 25) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    do {
        if ($process.HasExited) { throw "App exited with $($process.ExitCode) while waiting for $Label." }
        try { $value = & $Poll; if ($value) { return $value } }
        catch [Windows.Automation.ElementNotAvailableException] { }
        Start-Sleep -Milliseconds 150
    } while ($clock.Elapsed.TotalSeconds -lt $Seconds)
    throw "Timeout waiting for $Label."
}
function Find-In($Root,[string]$Key,[string]$Value) {
    $prop = if ($Key -eq 'Id') { $uia::AutomationIdProperty } else { $uia::NameProperty }
    $cond = [Windows.Automation.PropertyCondition]::new($prop,$Value)
    return $Root.FindFirst($desc,$cond)
}
function Find-Control([string]$Key,[string]$Value) {
    return Wait-For $Value { Find-In $window $Key $Value }
}
function Click-Control($Element) {
    if (-not $Element) { throw 'Invoke target missing.' }
    $name = $Element.Current.Name
    $idValue = $Element.Current.AutomationId
    Write-Output "Invoking $idValue ($name)" | Out-Host
    $invoke = $null
    if (-not $Element.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern,[ref]$invoke)) { throw "Control $idValue ($name) has no invoke pattern." }
    $invoke.Invoke()
}
function Read-Text($Element) {
    $pattern = $null
    if ($Element.TryGetCurrentPattern([Windows.Automation.ValuePattern]::Pattern,[ref]$pattern)) { return $pattern.Current.Value }
    if ($Element.TryGetCurrentPattern([Windows.Automation.TextPattern]::Pattern,[ref]$pattern)) { return $pattern.DocumentRange.GetText(-1) }
    return $Element.Current.Name
}
function Send-ScopedKey([string]$Key) {
    $active = [SpsNativeWindow]::GetForegroundWindow()
    $pidValue = 0
    [void][SpsNativeWindow]::GetWindowThreadProcessId($active,[ref]$pidValue)
    if ($pidValue -ne $process.Id) { throw 'Foreground is outside the tested process. Refusing to send input.' }
    [Windows.Forms.SendKeys]::SendWait($Key)
}

function Complete-Picker([string]$Path) {
    $pickerWindow = Wait-For 'file picker owned by the test window' {
        foreach ($controlId in @('FileNameControlHost','1148')) {
            $field = Find-In $window Id $controlId
            if (-not $field -or $field.Current.NativeWindowHandle -eq 0) { continue }
            $dialog = [SpsNativeWindow]::GetAncestor([IntPtr]$field.Current.NativeWindowHandle,2)
            if ([SpsNativeWindow]::GetWindow($dialog,4) -eq $process.MainWindowHandle) { return $dialog }
        }
    }
    # UIA exposes different file controls for WinRT Save and Open. The standard
    # dialog's keyboard accelerator works on both English Windows surfaces.
    [void][SpsNativeWindow]::SetForegroundWindow($pickerWindow)
    [void](Wait-For 'foreground picker' { [SpsNativeWindow]::GetForegroundWindow() -eq $pickerWindow } 5)
    [Windows.Forms.SendKeys]::SendWait('%n')
    Start-Sleep -Milliseconds 100
    $gui = [SpsNativeWindow+GuiInfo]::new()
    $gui.Size = [Runtime.InteropServices.Marshal]::SizeOf($gui)
    if (-not [SpsNativeWindow]::GetGUIThreadInfo(0,[ref]$gui) -or [SpsNativeWindow]::GetAncestor($gui.Focus,2) -ne $pickerWindow) { throw 'Picker filename does not own keyboard focus.' }
    [void][SpsNativeWindow]::SelectEdit($gui.Focus,0x00B1,[IntPtr]::Zero,[IntPtr](-1))
    [void][SpsNativeWindow]::ReplaceEdit($gui.Focus,0x00C2,[IntPtr]1,$Path)
    $text = [Text.StringBuilder]::new(4096)
    [void][SpsNativeWindow]::SendMessage($gui.Focus,0x000D,[IntPtr]4096,$text)
    if ($text.ToString() -ne $Path -or [SpsNativeWindow]::GetForegroundWindow() -ne $pickerWindow) {
        throw 'Picker filename or focus did not match the fixture destination.'
    }
    [Windows.Forms.SendKeys]::SendWait('{ENTER}')
}

try {
    $window = Wait-For 'native window handle' {
        $process.Refresh()
        if ($process.MainWindowHandle -ne [IntPtr]::Zero) { $uia::FromHandle($process.MainWindowHandle) }
    }
    [void](Wait-For 'loaded command catalog' { (Find-In $window Id 'CommandCountText').Current.Name -match '[1-9][0-9]* of [1-9]' } 60)
    if ($Scenario -eq 'Extension') {
        [void][SpsNativeWindow]::SetForegroundWindow($process.MainWindowHandle)
        $inputField = Find-Control Name 'BaselineJson parameter value'
        $inputField.SetFocus()
        foreach ($case in @(
            @('r', 'r.json'), @('eport', 'report.json'), @('.json', 'report.json'),
            @('^a{BACKSPACE}', ''), @('x', 'x.json'), @('{BACKSPACE}', ''),
            @('s', 's.json'), @('.txt', 's.txt')
        )) {
            Send-ScopedKey $case[0]
            $actual = Read-Text $inputField
            if ($actual -cne $case[1]) { throw "After '$($case[0])' expected '$($case[1])', got '$actual'." }
        }
        Send-ScopedKey '^a{BACKSPACE}'
        $valuePattern = $inputField.GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern)
        $fullPath = 'C:\Reports With Spaces\annual.JSON'
        $valuePattern.SetValue($fullPath)
        if ((Read-Text $inputField) -cne $fullPath) { throw 'A complete file path must keep its original extension.' }
        Write-Output 'Native file extension and caret checks passed.'
        return
    }
    $button = Find-Control Id InvestigatePC
    [void](Wait-For 'enabled guided command' { if ($button.Current.IsEnabled) { $true } })
    if (-not $button.Current.Name) { throw 'Missing investigation accessible name.' }
    foreach ($width in @(740, 1200)) {
        if (-not [SpsNativeWindow]::SetWindowPos($process.MainWindowHandle,[IntPtr]::Zero,0,0,$width,760,6)) { throw 'Resize failed.' }
        [void](Wait-For "visible header and execution controls at $width" {
            $bounds = $window.Current.BoundingRectangle
            foreach ($control in @('HeaderText','InvestigatePC','RunButton')) {
                $element = Find-In $window Id $control
                if (!$element -or $element.Current.IsOffscreen) { return $false }
                $box = $element.Current.BoundingRectangle
                if ($box.IsEmpty -or !$bounds.Contains($box)) { return $false }
            }
            return $true
        })
    }
    [void][SpsNativeWindow]::SetForegroundWindow($process.MainWindowHandle)
    $button.SetFocus()
    Send-ScopedKey '{ENTER}'
    [void](Find-Control Name 'Investigate This PC')
    $scope = Wait-For 'collection scope' {
        $elements = $window.FindAll($desc, [Windows.Automation.PropertyCondition]::new($uia::ControlTypeProperty,[Windows.Automation.ControlType]::Text))
        $elements | Where-Object { $_.Current.Name -like '*Collect local host facts*' } | Select-Object -First 1
    }
    if ($scope.Current.Name -notlike '*10-second*') { throw 'The preview must identify the sampling bound.' }
    if ($scope.Current.Name -notmatch '(?s)Save results to\s+(?<directory>[^\r\n]+)') { throw 'Scope did not identify a run destination.' }
    $runDir = [IO.Path]::GetFullPath($Matches.directory.Trim())
    $ownedRoot = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'SuperpowerShell/investigations'
    if ((Split-Path -Parent $runDir) -ne $ownedRoot -or (Split-Path -Leaf $runDir) -notmatch '^[a-f0-9]{32}$' -or (Test-Path -LiteralPath $runDir)) {
        throw 'Scope must select a fresh investigation directory.'
    }
    Click-Control (Find-Control Id PrimaryButton)
    if ($Scenario -ne 'Cancelled') {
        [void](Wait-For 'investigation results' { Find-In $window Name 'Investigation Results' } 240)
        $savedManifest = Join-Path $runDir 'investigation.json'
        $actual = Get-Content -LiteralPath $savedManifest -Raw | ConvertFrom-Json
        $expectedStatus = switch ($Scenario) { Completed { 'Completed' } Unavailable { 'Partial' } Local { $actual.Status } }
        if ($expectedStatus -notin @('Completed','Partial') -or $actual.Status -ne $expectedStatus) { throw 'Unexpected investigation completion status.' }
        $labels = $window.FindAll($desc, [Windows.Automation.PropertyCondition]::new($uia::ControlTypeProperty,[Windows.Automation.ControlType]::Text))
        if (-not @($labels | Where-Object { $_.Current.Name -match ("^" + $expectedStatus + " ·") }).Count) { throw 'Final status was missing from the results dialog.' }
        if ($Scenario -eq 'Unavailable' -and -not @($labels | Where-Object { $_.Current.Name -like '*Denied*fixture provider unavailable*' }).Count) {
            throw 'Provider coverage failure was missing from the results dialog.'
        }
        $choices = Find-Control Name 'Investigation evidence files'
        $choices.SetFocus()
        Send-ScopedKey '{HOME}{ENTER}'
        [void](Wait-For 'nonempty evidence preview' {
            $box = Find-In $window Name 'Evidence preview'
            if ($box) {
                $value = Read-Text $box
                if ($Scenario -eq 'Local') { $value -match '^\s*[\{\[]' }
                else { $value -match 'Synthetic evidence' }
            }
        })
        if ($Scenario -eq 'Local') {
            if ($actual.Steps.Count -ne 4 -or -not (Test-Path -LiteralPath (Join-Path $runDir 'host.json'))) { throw 'Real investigation did not produce the default four-step run and host evidence.' }
            Write-Output ("Local UI acceptance " + $actual.Status + ". Collector outcomes: " + (($actual.Steps | ForEach-Object {"$($_.Script)=$($_.Status)"}) -join ', ') + ". Manifest: " + $savedManifest)
        } else { Write-Output "Synthetic native $Scenario journey passed: $expectedStatus and evidence preview." }
        return
    }

    [void](Wait-For 'streamed fixture progress' {
        $output = Find-In $window Name 'Standard output'
        if ($output -and (Read-Text $output) -match 'Synthetic collection in progress') { $true }
    } 40)
    Click-Control (Find-Control Id CancelRunButton)
    [void](Find-Control Name 'Investigation Results')
    $preview = Find-Control Name 'Evidence preview'
    $choices = Find-Control Name 'Investigation evidence files'
    $choices.SetFocus()
    Send-ScopedKey '{HOME}{ENTER}'
    [void](Wait-For 'previewed evidence' {
        $currentPreview = Find-In $window Name 'Evidence preview'
        if ($currentPreview) { (Read-Text $currentPreview) -match 'Synthetic evidence' }
    })
    $lastFile = Join-Path $scratch 'last-run.txt'
    $runDir = (Get-Content -LiteralPath $lastFile -Raw).Trim()
    $savedManifest = Join-Path $runDir 'investigation.json'
    $summaryPath = Join-Path $scratch 'summary.txt'
    Click-Control (Find-Control Name 'Export Summary')
    Complete-Picker $summaryPath
    [void](Wait-For 'exported cancelled summary' {
        if (Test-Path -LiteralPath $summaryPath) { (Get-Content -LiteralPath $summaryPath -Raw) -match '(?s)Cancelled.*synthetic local collector' }
    })
    Click-Control (Find-Control Id OpenInvestigationButton)
    Complete-Picker $savedManifest
    [void](Find-Control Name 'Investigation Results')
    $reopened = Find-Control Name 'Investigation evidence files'
    if (-not $reopened.Current.IsEnabled) { throw 'Reopened evidence is disabled.' }
    [void](Wait-For 'reopened cancellation summary' {
        $labels = $window.FindAll($desc, [Windows.Automation.PropertyCondition]::new($uia::ControlTypeProperty,[Windows.Automation.ControlType]::Text))
        @($labels | Where-Object { $_.Current.Name -match '(?s)Cancelled.*synthetic local collector' }).Count -gt 0
    })
    Click-Control (Find-Control Id CloseButton)
    if (-not [SpsNativeWindow]::SetWindowPos($process.MainWindowHandle,[IntPtr]::Zero,0,0,740,700,6)) { throw 'Window resize failed.' }
    [void](Wait-For 'narrow geometry' { $window.Current.BoundingRectangle.Width -le 850 })
    if (-not (Find-Control Name 'Search commands').Current.IsEnabled) { throw 'Narrow layout search is unavailable.' }
    Write-Output 'Native guided keyboard start, scope, live output, cancellation, preview, export, reopen and narrow layout passed.'
}
catch {
    Write-Warning ('Fixture outputs: ' + ((Get-ChildItem -LiteralPath $scratch -File | Select-Object -Expand Name) -join ', '))
    if ($window) {
        $names = @($window.FindAll($desc,[Windows.Automation.Condition]::TrueCondition) | ForEach-Object {
            if ($_.Current.AutomationId) { $_.Current.AutomationId }
        } | Select-Object -First 110)
        Write-Warning ("Application accessibility elements: " + ($names -join ' | '))
    }
    throw
}
finally {
    if (-not $process.HasExited) {
        [void]$process.CloseMainWindow()
        if (-not $process.WaitForExit(3000)) { $process.Kill($true); $process.WaitForExit() }
    }
    $last = Join-Path $scratch 'last-run.txt'
    if (Test-Path -LiteralPath $last) {
        $run = [IO.Path]::GetFullPath((Get-Content -LiteralPath $last -Raw).Trim())
        $root = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'SuperpowerShell/investigations'
        if ((Split-Path -Parent $run) -eq $root -and (Split-Path -Leaf $run) -match '^[a-f0-9]{32}$' -and
            (Get-Content -LiteralPath (Join-Path $run '.fixture-id') -Raw).Trim() -eq $id) { Remove-Item -LiteralPath $run -Recurse -Force }
    }
    if ((Split-Path -Parent $scratch) -eq [IO.Path]::GetTempPath().TrimEnd('\','/') -and (Split-Path -Leaf $scratch) -eq "sps-native-$id") {
        Remove-Item -LiteralPath $scratch -Recurse -Force
    }
}
