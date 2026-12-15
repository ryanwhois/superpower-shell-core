<#
.SYNOPSIS
    Verify the guided command contract through static metadata and real child processes.
.DESCRIPTION
    Compiles UI-independent C# services, exercises literal argument round trips and
    runs harmless temporary script fixtures. Cancellation must reap the child process;
    metadata discovery must never execute defaults or script bodies. No machine settings change.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'Guided command workbench contracts'

$repositoryRoot = Split-Path -Parent $PSScriptRoot
$uiRoot = Join-Path $repositoryRoot 'windows/ui/winui3/SuperpowerShell.UI'
$monitoringRoot = Join-Path $repositoryRoot 'windows/ui/winui3/SuperpowerShell.Monitoring'
$temporaryRoot = New-SpsTestDirectory -Prefix 'sps-workbench'
$environmentNames = @('SPS_TOOLKIT_ROOT', 'SPS_EXTENSION_ROOT', 'SPS_UI_SPS_SCRIPT', 'SPS_UI_POWERSHELL_EXE', 'SPS_DISABLE_UPDATE_CHECK', 'SPS_WORKBENCH_SENTINEL', 'SPS_WORKBENCH_PID')
$savedEnvironment = @{}
foreach ($name in $environmentNames) { $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name) }

try {
    $env:SPS_EXTENSION_ROOT = $null
    # The production files use SDK implicit usings. Supply the same imports when
    # compiling them directly, keeping this suite independent of WinUI/NuGet restore.
    $importsPath = Join-Path $temporaryRoot 'GlobalUsings.cs'
    Set-Content -LiteralPath $importsPath -Encoding utf8 -Value @'
global using System;
global using System.Collections.Generic;
global using System.IO;
global using System.Linq;
global using System.Threading;
global using System.Threading.Tasks;
namespace SuperpowerShell.WorkbenchTests;
public sealed class QuietMonitoring : SuperpowerShell.Monitoring.IMonitoringService
{
    public bool IsRemoteEnabled => false;
    public void AddBreadcrumb(string category, string message, SuperpowerShell.Monitoring.MonitoringLevel level = SuperpowerShell.Monitoring.MonitoringLevel.Information, IReadOnlyDictionary<string, string?>? properties = null) { }
    public void CaptureMessage(string category, string message, SuperpowerShell.Monitoring.MonitoringLevel level = SuperpowerShell.Monitoring.MonitoringLevel.Warning, IReadOnlyDictionary<string, string?>? properties = null) { }
    public void CaptureException(Exception exception, string operation, SuperpowerShell.Monitoring.MonitoringLevel level = SuperpowerShell.Monitoring.MonitoringLevel.Error, IReadOnlyDictionary<string, string?>? properties = null) { }
    public Task FlushAsync(TimeSpan timeout, CancellationToken cancellationToken = default) => Task.CompletedTask;
    public ValueTask DisposeAsync() => ValueTask.CompletedTask;
}
'@
    $sources = @($importsPath)
    $sources += @('Models/SpsParameter.cs', 'Models/SpsCommand.cs', 'Models/SpsStatus.cs', 'Models/SpsRunResult.cs', 'Services/CommandArgumentParser.cs', 'Services/CommandInvocationBuilder.cs', 'Services/RunOutput.cs', 'Services/SpsBridge.cs') | ForEach-Object { Join-Path $uiRoot $_ }
    $sources += @('IMonitoringService.cs', 'MonitoringLevel.cs') | ForEach-Object { Join-Path $monitoringRoot $_ }
    Add-Type -LiteralPath $sources -CompilerOptions '/nullable:enable'

    # Literal grammar: backslashes never escape a closing quote, and intentionally
    # empty values survive tokenization. Quotes group text but never evaluate it.
    $tokens = [SuperpowerShell.UI.Services.CommandArgumentParser]::Parse('-Path "D:\folder with spaces\" -Empty ""')
    Assert-SpsEqual -Actual $tokens.Count -Expected 4 -Message 'Explicit empty tokens must survive parsing'
    Assert-SpsEqual -Actual $tokens[1] -Expected 'D:\folder with spaces\' -Message 'A quoted Windows path may end in a separator'
    Assert-SpsEqual -Actual $tokens[3] -Expected '' -Message 'Empty double quotes must represent an empty value'
    $tokens = [SuperpowerShell.UI.Services.CommandArgumentParser]::Parse("-Text 'O''Brien' 'literal `$(value)' 'true'")
    Assert-SpsEqual -Actual $tokens[1] -Expected "O'Brien" -Message 'Doubled single quotes must preserve apostrophes'
    Assert-SpsEqual -Actual $tokens[2] -Expected 'literal $(value)' -Message 'Expressions must remain inert text'
    Assert-SpsThrow -Action { [SuperpowerShell.UI.Services.CommandArgumentParser]::Parse("`n") } -Message 'Whitespace-only newlines must also be rejected'
    Assert-SpsThrow -Action { [SuperpowerShell.UI.Services.CommandArgumentParser]::Parse("'unfinished") } -Message 'Unclosed single quotes must be rejected'

    $command = [SuperpowerShell.UI.Models.SpsCommand]::new()
    $command.Name = 'assert-task-baseline'
    Assert-SpsEqual -Actual $command.DisplayTitle -Expected 'Check Scheduled Tasks Against a Baseline' -Message 'Curated titles must describe the operation'
    $command.Name = 'new-dns-report'
    Assert-SpsEqual -Actual $command.DisplayTitle -Expected 'New DNS Report' -Message 'Fallback titles must preserve technical acronyms'
    $command.Name = 'probe-command'
    $command.SupportsShouldProcess = $true
    $definitions = @(
        @{ Name = 'Value'; TypeName = 'string'; IsMandatory = $true },
        @{ Name = 'Enabled'; TypeName = 'switch'; IsSwitch = $true },
        @{ Name = 'Mode'; TypeName = 'string'; ValidateSet = @('Read', 'Write') }
    )
    foreach ($definition in $definitions) { $command.ParameterDetails.Add([SuperpowerShell.UI.Models.SpsParameter]$definition) }
    $values = [Collections.Generic.Dictionary[string, string]]::new()
    $values['Value'] = 'false'
    $values['Enabled'] = 'false'
    $tokens = [SuperpowerShell.UI.Services.CommandInvocationBuilder]::Build($command, $values, [string[]]@())
    Assert-SpsEqual -Actual ($tokens -join '|') -Expected 'probe-command|-Value|false|-Enabled:$false' -Message 'Declared switches and Boolean-looking strings must have different transport'
    $values['Value'] = '  untrimmed  '
    $tokens = [SuperpowerShell.UI.Services.CommandInvocationBuilder]::Build($command, $values, [string[]]@())
    Assert-SpsEqual -Actual $tokens[2] -Expected '  untrimmed  ' -Message 'Guided values must retain operator whitespace'
    $values['Value'] = ''
    $tokens = [SuperpowerShell.UI.Services.CommandInvocationBuilder]::Build($command, $values, [string[]]@())
    Assert-SpsEqual -Actual $tokens[2] -Expected '' -Message 'Explicitly supplied empty guided values must survive'
    $values.Remove('Value') | Out-Null
    Assert-SpsThrow -Action { [SuperpowerShell.UI.Services.CommandInvocationBuilder]::Build($command, $values, [string[]]@()) } -Message 'Missing unconditional mandatory input must produce validation'
    $values['WhatIf'] = 'true'
    Assert-SpsThrow -Action { [SuperpowerShell.UI.Services.CommandInvocationBuilder]::Build($command, $values, [string[]]@()) } -Message 'WhatIf must not bypass validation of required guided input'
    $values.Remove('WhatIf') | Out-Null
    $tokens = [SuperpowerShell.UI.Services.CommandInvocationBuilder]::Build($command, $values, [string[]]@('-Value', 'advanced'))
    Assert-SpsEqual -Actual $tokens[$tokens.Count - 1] -Expected 'advanced' -Message 'Raw arguments may satisfy mandatory input using PowerShell binding'
    $values['Value'] = 'ok'
    $values['Mode'] = 'invalid'
    Assert-SpsThrow -Action { [SuperpowerShell.UI.Services.CommandInvocationBuilder]::Build($command, $values, [string[]]@()) } -Message 'Guided ValidateSet inputs must reject unknown values'
    $values['Mode'] = 'read'
    $values['WhatIf'] = 'true'
    $tokens = [SuperpowerShell.UI.Services.CommandInvocationBuilder]::Build($command, $values, [string[]]@())
    Assert-SpsTest -Condition ($tokens -contains '-WhatIf:$true') -Message 'ShouldProcess common switches must use switch transport'

    $roundTripValues = [string[]]@('probe-command', '-Value', '', 'D:\folder with spaces\', "O'Brien", '$(Get-Item .); literal', 'true', '"quoted"')
    $preview = [SuperpowerShell.UI.Services.CommandInvocationBuilder]::FormatPowerShell($roundTripValues)
    $roundTrip = [SuperpowerShell.UI.Services.CommandArgumentParser]::Parse($preview.Substring(4))
    Assert-SpsEqual -Actual ($roundTrip | ConvertTo-Json -Compress) -Expected ($roundTripValues | ConvertTo-Json -Compress) -Message 'Copyable PowerShell output must round trip all literal tokens'

    $fixtureWindows = Join-Path $temporaryRoot 'windows/test'
    $fixtureRuntime = Join-Path $temporaryRoot 'script-style'
    New-Item -ItemType Directory -Path $fixtureWindows, $fixtureRuntime -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $fixtureRuntime 'tool-runtime.ps1') -Value '# Fixture toolkit identity.' -Encoding utf8
    Copy-Item -LiteralPath (Join-Path $repositoryRoot 'script-style/branding.ps1') -Destination $fixtureRuntime
    $env:SPS_WORKBENCH_SENTINEL = Join-Path $temporaryRoot 'must-not-exist.txt'
    $env:SPS_TOOLKIT_ROOT = $temporaryRoot
    $env:SPS_UI_SPS_SCRIPT = Join-Path $repositoryRoot 'windows/cli/sps.ps1'
    $env:SPS_UI_POWERSHELL_EXE = (Get-Process -Id $PID).Path
    $env:SPS_DISABLE_UPDATE_CHECK = '1'
    Set-Content -LiteralPath (Join-Path $fixtureWindows 'probe-command.ps1') -Encoding utf8 -Value @'
<#
.SYNOPSIS
    Inspect literal argument transport.
.PARAMETER Value
    Literal text supplied by the operator.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][AllowEmptyString()][string]$Value,
    [Parameter(Mandatory)][string]$ResultPath,
    [switch]$Enabled = $true,
    [bool]$Flag = $true,
    [ValidateSet('Read', 'Write')][string]$Mode = 'Read',
    [string[]]$Names,
    [Parameter(ParameterSetName = 'Other')][string]$Other,
    [Parameter(Mandatory, ParameterSetName = 'Alternate')][string]$Alternate
)
[pscustomobject]@{ Value = $Value; Enabled = [bool]$Enabled; Flag = $Flag; Names = $Names } | ConvertTo-Json | Set-Content -LiteralPath $ResultPath
'@
    Set-Content -LiteralPath (Join-Path $fixtureWindows 'inert-command.ps1') -Encoding utf8 -Value @'
param([string]$Computed = $(Set-Content -LiteralPath $env:SPS_WORKBENCH_SENTINEL -Value 'default ran'))
Set-Content -LiteralPath $env:SPS_WORKBENCH_SENTINEL -Value 'body ran'
'@
    $monitoring = [SuperpowerShell.WorkbenchTests.QuietMonitoring]::new()
    $debugPath = Join-Path $temporaryRoot 'debug.log'
    $bridge = [SuperpowerShell.UI.Services.SpsBridge]::new($monitoring, $debugPath)
    $catalog = $bridge.GetCommandsAsync().GetAwaiter().GetResult()
    Assert-SpsEqual -Actual $catalog.Count -Expected 2 -Message 'The real CLI wrapper must return clean catalog JSON'
    Assert-SpsTest -Condition (-not (Test-Path -LiteralPath $env:SPS_WORKBENCH_SENTINEL)) -Message 'Discovery must not execute a default expression or script body'
    $probe = $catalog | Where-Object Name -EQ 'probe-command'
    Assert-SpsEqual -Actual $probe.SupportsShouldProcess -Expected $true -Message 'Top-level ShouldProcess capability must be discovered'
    Assert-SpsEqual -Actual ($probe.ParameterDetails | Where-Object Name -EQ Value).Description -Expected 'Literal text supplied by the operator.' -Message 'Static parameter help must populate descriptions'
    Assert-SpsEqual -Actual ($probe.ParameterDetails | Where-Object Name -EQ Enabled).DefaultValue -Expected '$true' -Message 'Defaults must remain display-only source text'
    Assert-SpsEqual -Actual ($probe.ParameterDetails | Where-Object Name -EQ Alternate).IsMandatory -Expected $false -Message 'Conditional parameter-set requirements must not become unconditional UI requirements'
    Assert-SpsEqual -Actual (($probe.ParameterDetails | Where-Object Name -EQ Mode).ValidateSet -join '|') -Expected 'Read|Write' -Message 'Static ValidateSet members must survive JSON transport'
    Assert-SpsEqual -Actual $bridge.GetCommandPath($probe) -Expected (Join-Path $fixtureWindows 'probe-command.ps1') -Message 'Script links must use the toolkit root even when the launcher is elsewhere'
    $badPath = [SuperpowerShell.UI.Models.SpsCommand]@{ Name = 'bad'; RelativePath = '../../outside.ps1' }
    Assert-SpsThrow -Action { $bridge.GetCommandPath($badPath) } -Message 'Script links must reject traversal outside the toolkit'
    $uiExtensionRoot = Join-Path $temporaryRoot 'separate-extension'
    $uiExtensionWindows = Join-Path $uiExtensionRoot 'windows/test'
    New-Item -ItemType Directory -Path $uiExtensionWindows -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $uiExtensionRoot 'sps-extension.psd1') -Value "@{ SchemaVersion = 1; Id = 'ui-fixture' }" -Encoding utf8
    Set-Content -LiteralPath (Join-Path $uiExtensionWindows 'ui-probe.ps1') -Value '# Inert path-resolution fixture.' -Encoding utf8
    $env:SPS_TOOLKIT_ROOT = Join-Path $temporaryRoot 'separate-core'
    $env:SPS_EXTENSION_ROOT = $uiExtensionRoot
    $extensionBridge = [SuperpowerShell.UI.Services.SpsBridge]::new($monitoring, $debugPath)
    $extensionModel = [SuperpowerShell.UI.Models.SpsCommand]@{ Name = 'ui-probe'; Source = 'ui-fixture'; SourceRoot = $uiExtensionRoot; RelativePath = 'test/ui-probe.ps1' }
    Assert-SpsEqual -Actual $extensionBridge.GetCommandPath($extensionModel) -Expected (Join-Path $uiExtensionWindows 'ui-probe.ps1') -Message 'Native script links must use the explicitly configured extension root'
    $env:SPS_EXTENSION_ROOT = $null
    Assert-SpsThrow -Action { $extensionBridge.GetCommandPath($extensionModel) } -Message 'Disabling an extension must invalidate stale native script links'
    $env:SPS_TOOLKIT_ROOT = $temporaryRoot

    $values.Clear()
    $resultPath = Join-Path $temporaryRoot 'run-result.json'
    $values['ResultPath'] = $resultPath
    $values['Value'] = 'false'
    $values['Enabled'] = 'false'
    $values['Flag'] = 'false'
    # Alternate is mandatory only in its own set; the fixture uses that set here
    # to prove metadata stays conservative without requiring any privileged action.
    $values['Alternate'] = 'fixture'
    $values['Names'] = "path with spaces`n東京`n`n-end"
    Assert-SpsTest (($probe.ParameterDetails | Where-Object Name -eq Alternate).RequiredInSets -contains 'Alternate') 'Parameter sets retain conditional requirements'
    $result = $bridge.RunToolAsync($probe, $values, [string[]]@()).GetAwaiter().GetResult()
    Assert-SpsEqual -Actual $result.ExitCode -Expected 0 -Message "A real child process must accept guided values: $($result.Error)"
    if (-not $result.Success) { throw "Fixture failed: $($result.Error)" }
    $forwarded = Get-Content -LiteralPath $resultPath -Raw | ConvertFrom-Json
    Assert-SpsEqual -Actual $forwarded.Value -Expected 'false' -Message 'String false must remain a string across the child process'
    Assert-SpsEqual -Actual $forwarded.Enabled -Expected $false -Message 'False must disable a switch whose default is true'
    Assert-SpsEqual -Actual $forwarded.Flag -Expected $false -Message 'Boolean parameters must bind false across a native process boundary'
    Assert-SpsEqual ($forwarded.Names -join '|') 'path with spaces|東京||-end' 'Literal array elements survive native transport'
    $values['Other'] = 'conflict'
    Assert-SpsThrow { $bridge.RunToolAsync($probe,$values,[string[]]@()).GetAwaiter().GetResult() } 'Incompatible sets are rejected before execution' -MessagePattern '*parameter set*'
    $values.Remove('Other')
    $values['Value'] = ''
    $result = $bridge.RunToolAsync($probe, $values, [string[]]@()).GetAwaiter().GetResult()
    Assert-SpsEqual -Actual $result.ExitCode -Expected 0 -Message 'An intentionally empty native argument must run successfully'
    Assert-SpsEqual -Actual (Get-Content -LiteralPath $resultPath -Raw | ConvertFrom-Json).Value -Expected '' -Message 'An empty guided value must arrive empty at the script'
    foreach ($literalValue in @('--no-color', '--no-animation', '-Enabled:$false', '  untrimmed  ', 'D:\folder with spaces\', "O'Brien", '$(Set-Content -LiteralPath $env:SPS_WORKBENCH_SENTINEL -Value injected)')) {
        $values['Value'] = $literalValue
        $result = $bridge.RunToolAsync($probe, $values, [string[]]@()).GetAwaiter().GetResult()
        Assert-SpsEqual -Actual $result.ExitCode -Expected 0 -Message "Literal-looking syntax must execute safely: $literalValue"
        if (-not $result.Success) { throw "Literal fixture failed: $($result.Error)" }
        Assert-SpsEqual -Actual (Get-Content -LiteralPath $resultPath -Raw | ConvertFrom-Json).Value -Expected $literalValue -Message 'Native transport must preserve the complete literal string'
    }
    Assert-SpsTest -Condition (-not (Test-Path -LiteralPath $env:SPS_WORKBENCH_SENTINEL)) -Message 'Expression-looking values must remain inert through execution'
    $failurePath = Join-Path $fixtureWindows 'failure-command.ps1'
    Set-Content -LiteralPath $failurePath -Value 'param(); exit 23' -Encoding utf8
    $failureCommand = [SuperpowerShell.UI.Models.SpsCommand]@{ Name = 'failure-command' }
    $values.Clear()
    $result = $bridge.RunToolAsync($failureCommand, $values, [string[]]@()).GetAwaiter().GetResult()
    Assert-SpsEqual -Actual $result.ExitCode -Expected 23 -Message 'A real toolkit script failure must survive module dispatch and the native launcher'
    Assert-SpsEqual -Actual $result.Success -Expected $false -Message 'A toolkit failure must never be shown as a successful run'

    Set-Content -LiteralPath $debugPath -Value (('x' * 300000) + "`nlast one`nlast two") -Encoding utf8
    $tail = $bridge.GetDebugTailAsync(2).GetAwaiter().GetResult()
    Assert-SpsEqual -Actual ($tail -join '|') -Expected 'last one|last two' -Message 'The bounded debug reader must preserve the final complete lines'
    Assert-SpsEqual -Actual $bridge.GetDebugTailAsync(0).GetAwaiter().GetResult().Count -Expected 0 -Message 'Zero requested tail lines must read nothing'
    Set-Content -LiteralPath $debugPath -Value '' -NoNewline
    Assert-SpsEqual -Actual $bridge.GetDebugTailAsync(2).GetAwaiter().GetResult().Count -Expected 0 -Message 'An empty debug file must produce no phantom line'
    Set-Content -LiteralPath $debugPath -Value "first`n`n" -NoNewline
    Assert-SpsEqual -Actual ($bridge.GetDebugTailAsync(2).GetAwaiter().GetResult() -join '|') -Expected 'first|' -Message 'An intentional blank final log line must remain present'

    $env:SPS_TOOLKIT_ROOT = $repositoryRoot
    $scanRoot = Join-Path $temporaryRoot 'scan [fixture]'
    $leaf = [IO.Directory]::CreateDirectory((Join-Path $scanRoot 'Known Empty')).FullName
    $csv = Join-Path $temporaryRoot 'scan.csv'
    $scan = [SuperpowerShell.UI.Models.SpsCommand]@{ Name = 'find-empty-folders' }
    foreach ($root in @($scanRoot, $leaf)) {
        $tokens = [string[]]@('-RootPath', $root, '-OutputCsv', $csv)
        $result = $bridge.RunToolAsync($scan, $values, $tokens).GetAwaiter().GetResult()
        Assert-SpsEqual $result.ExitCode 0 'The folder scan completes through the real desktop process bridge'
        $count = if ($root -eq $leaf) { 0 } else { 1 }
        Assert-SpsTest ($result.Output.Contains("Found $count empty folder")) 'The result distinguishes matches and no matches'
        Assert-SpsTest ($result.Output.Contains("Saved: $csv") -and !$result.Output.Contains('S U P E R P O W E R')) 'Desktop output identifies the CSV and omits branding'
        if ($count) { Assert-SpsTest ($result.Output.Contains($leaf)) 'The matching literal path appears in the results' }
    }
    $env:SPS_TOOLKIT_ROOT = $temporaryRoot

    # Encoded launchers otherwise normalize explicit script exit codes to 1. A
    # terminating exception must still fail, regardless of a prior native exit code.
    $env:SPS_UI_SPS_SCRIPT = Join-Path $temporaryRoot 'exit-fixture.ps1'
    Set-Content -LiteralPath $env:SPS_UI_SPS_SCRIPT -Value 'exit 23' -Encoding utf8
    $exitBridge = [SuperpowerShell.UI.Services.SpsBridge]::new($monitoring, $debugPath)
    $exitCommand = [SuperpowerShell.UI.Models.SpsCommand]@{ Name = 'exit-probe' }
    $values.Clear()
    $result = $exitBridge.RunToolAsync($exitCommand, $values, [string[]]@()).GetAwaiter().GetResult()
    Assert-SpsEqual -Actual $result.ExitCode -Expected 23 -Message 'Explicit script exit codes must survive the encoded launcher'
    Set-Content -LiteralPath $env:SPS_UI_SPS_SCRIPT -Value "[pscustomobject]@{ Result = 'visible-table-row' } | Format-Table -AutoSize"
    $table = $exitBridge.RunToolAsync($exitCommand, $values, [string[]]@()).GetAwaiter().GetResult()
    Assert-SpsTest ($table.Output.Contains('visible-table-row')) 'Buffered PowerShell tables survive the desktop launcher'
    Assert-SpsTest (-not $table.Output.Contains([char]27)) 'PowerShell table headings are plain text'
    Set-Content -LiteralPath $env:SPS_UI_SPS_SCRIPT -Encoding utf8 -Value @'
[Console]::Write("`e[32;1mName`e[0m ✓ København → 表`n")
[Console]::Error.Write("`e[31mWarning`e[0m")
'@
    $styled = $exitBridge.RunToolAsync($exitCommand, $values, [string[]]@()).GetAwaiter().GetResult()
    Assert-SpsEqual -Actual $styled.Output.Trim() -Expected 'Name ✓ København → 表' -Message 'Unicode survives ANSI removal'
    Assert-SpsEqual -Actual $styled.Error.Trim() -Expected 'Warning' -Message 'Stderr is also plain text'
    $path = 'C:\Example Folder\Δ (1)\suspicious-processes.csv'
    $paths = @([SuperpowerShell.UI.Services.RunOutput]::SavedPaths("Saved: $path (2300 bytes)`r`nSaved: D:\example.json (0 bytes)`nSaved: C:\unsafe.exe (1 bytes)`nSaved: \\server\share\data.csv (1 bytes)`nC:\unrelated.log"))
    Assert-SpsEqual -Actual $paths.Count -Expected 2 -Message 'Only local SPS data receipts become links'
    Assert-SpsEqual -Actual $paths[0].Value -Expected $path -Message 'Linked paths preserve Unicode, parentheses and spaces'

    Set-Content -LiteralPath $env:SPS_UI_SPS_SCRIPT -Value '$global:LASTEXITCODE = 0; throw "Controlled terminating failure"' -Encoding utf8
    $result = $exitBridge.RunToolAsync($exitCommand, $values, [string[]]@()).GetAwaiter().GetResult()
    Assert-SpsEqual -Actual $result.ExitCode -Expected 1 -Message 'Terminating failures must not inherit a successful LASTEXITCODE'
    Assert-SpsTest -Condition ($result.Error -like '*Controlled terminating failure*') -Message 'Terminating failures must retain their diagnostic message'
    Set-Content -LiteralPath $env:SPS_UI_SPS_SCRIPT -Value '$global:LASTEXITCODE = 37; Write-Output "completed"' -Encoding utf8
    $result = $exitBridge.RunToolAsync($exitCommand, $values, [string[]]@()).GetAwaiter().GetResult()
    Assert-SpsEqual -Actual $result.ExitCode -Expected 0 -Message 'Successful scripts must not inherit an unrelated LASTEXITCODE'

    # Wait for a child-created PID marker before cancellation, avoiding startup-time
    # assumptions. The bridge must not return cancellation until the child has exited.
    $env:SPS_WORKBENCH_PID = Join-Path $temporaryRoot 'child.pid'
    $env:SPS_UI_SPS_SCRIPT = Join-Path $temporaryRoot 'delayed-fixture.ps1'
    Set-Content -LiteralPath $env:SPS_UI_SPS_SCRIPT -Encoding utf8 -Value @'
param([string]$Command)
[Console]::Out.Write(('x' * 80000) + 'fixture started')
[Console]::Error.Write('fixture diagnostic')
Set-Content -LiteralPath $env:SPS_WORKBENCH_PID -Value $PID
Start-Sleep -Seconds 30
'@
    $delayedBridge = [SuperpowerShell.UI.Services.SpsBridge]::new($monitoring, $debugPath)
    $cancelCommand = [SuperpowerShell.UI.Models.SpsCommand]@{ Name = 'delayed' }
    $values.Clear()
    $cancelSource = [Threading.CancellationTokenSource]::new()
    try {
        $live = [SuperpowerShell.UI.Services.RunOutput]::new()
        $pending = $delayedBridge.RunToolAsync($cancelCommand, $values, [string[]]@(), $cancelSource.Token,$live)
        $startupTimer = [Diagnostics.Stopwatch]::StartNew()
        while (-not (Test-Path -LiteralPath $env:SPS_WORKBENCH_PID) -and $startupTimer.Elapsed.TotalSeconds -lt 10) { Start-Sleep -Milliseconds 20 }
        Assert-SpsTest -Condition (Test-Path -LiteralPath $env:SPS_WORKBENCH_PID) -Message 'The cancellation fixture must reach its running state'
        $childProcessId = [int](Get-Content -LiteralPath $env:SPS_WORKBENCH_PID -Raw)
        while ($live.Output -notmatch 'fixture started' -and $startupTimer.Elapsed.TotalSeconds -lt 12) { Start-Sleep -Milliseconds 20 }
        Assert-SpsTest ($live.Output.StartsWith('[Earlier output truncated]') -and $live.Output.Length -lt 66000) 'Oversized partial lines are visible and bounded during execution'
        $cancelSource.Cancel()
        $cancelled = $pending.GetAwaiter().GetResult()
        Assert-SpsTest $cancelled.Cancelled 'Cancellation returns a partial result'
        Assert-SpsTest ($cancelled.Output -match 'fixture started' -and $cancelled.Error -match 'fixture diagnostic') 'Both partial streams survive cancellation'
        Assert-SpsTest -Condition ($null -eq (Get-Process -Id $childProcessId -ErrorAction SilentlyContinue)) -Message 'Cancellation must wait for the actual child process to exit'
    }
    finally { $cancelSource.Cancel(); $cancelSource.Dispose() }
}
finally {
    foreach ($name in $environmentNames) { [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name]) }
    $resolvedTemporaryRoot = [IO.Path]::GetFullPath($temporaryRoot)
    $tempPrefix = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar + 'sps-workbench '
    if (-not $resolvedTemporaryRoot.StartsWith($tempPrefix, [StringComparison]::OrdinalIgnoreCase)) { throw "Unexpected temporary cleanup path: $resolvedTemporaryRoot" }
    Remove-Item -LiteralPath $resolvedTemporaryRoot -Recurse -Force
}

if (-not (Complete-SpsTestSuite)) { exit 1 }
exit 0
