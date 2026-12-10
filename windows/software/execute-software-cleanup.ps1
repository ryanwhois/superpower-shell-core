<#
.SYNOPSIS
    Execute approved remediation actions from a Windows software cleanup plan.
.DESCRIPTION
    Applies selected plan actions with strong safety guardrails. Default behavior
    is dry-run. Execution requires a confirmation token.
.PARAMETER PlanJson
    Path to plan JSON produced by plan-software-cleanup.ps1.
.PARAMETER ActionIds
    Optional list of action IDs to execute. If omitted, all non-review actions are targeted.
.PARAMETER Execute
    Switch that enables real execution. Without this switch, actions are simulated.
.PARAMETER ConfirmToken
    Required token when Execute is used. Must match I_UNDERSTAND_THE_RISK.
.PARAMETER AllowRegistryChanges
    Permit RemoveRegistryEntry actions.
.EXAMPLE
    .\windows\software\execute-software-cleanup.ps1 -PlanJson windows-software-cleanup-plan.json
.EXAMPLE
    .\windows\software\execute-software-cleanup.ps1 -PlanJson windows-software-cleanup-plan.json -ActionIds WIN-ACT-10 -Execute -ConfirmToken I_UNDERSTAND_THE_RISK
#>
param(
	[string]$PlanJson = $null,
	[string[]]$ActionIds,
	[switch]$Execute,
	[string]$ConfirmToken,
	[switch]$AllowRegistryChanges
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('PlanJson')) { $PlanJson = Resolve-SpsToolOutputPath -RelativePath 'plan-software-cleanup/windows-software-cleanup-plan.json' }
Initialize-SpsTool -ScriptPath $PSCommandPath

if (-not (Test-Path -LiteralPath $PlanJson -PathType Leaf)) { throw "Plan file not found: $PlanJson" }
if ($Execute -and $ConfirmToken -ne 'I_UNDERSTAND_THE_RISK') { throw 'Execution requires the confirmation token.' }

$plan = Get-Content -LiteralPath $PlanJson -Raw | ConvertFrom-Json -AsHashtable
if ($plan.Tool -ne 'plan-software-cleanup' -or $plan.SchemaVersion -notin @('1.0','2.0') -or $plan.Actions -isnot [array]) {
    throw 'Unrecognised cleanup plan.'
}
$legacy = $plan.SchemaVersion -eq '1.0'
if ($Execute -and $legacy) { throw 'Legacy plans are view-only. Regenerate the plan from saved inventory to execute.' }
if (-not $legacy -and $plan.Platform -ne 'Windows') { throw 'Expected a Windows cleanup plan.' }

# Verify every action before dispatch, including actions outside the selected subset.
$ids = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
foreach ($action in $plan.Actions) {
    if ($action.ActionId -notmatch '^WIN-ACT-[1-9][0-9]*$' -or -not $ids.Add($action.ActionId)) { throw 'Invalid or duplicate action ID.' }
    if ($legacy) { continue }
    if ($action.RequiresReview -isnot [bool]) { throw "Invalid review flag for $($action.ActionId)." }
    switch ($action.ActionType) {
        'WingetUpgrade' {
            if ($action.PackageId -notmatch '^[A-Za-z0-9][A-Za-z0-9.+_-]*\z' -or
                $action.TargetVersion -notmatch '^[A-Za-z0-9][A-Za-z0-9.+_:-]*\z') { throw 'Invalid package identifier or target version.' }
            $action.CommandPreview = "winget upgrade --id '$($action.PackageId)' --exact --version '$($action.TargetVersion)'"
        }
        'RemoveRegistryEntry' {
            # Accept a single literal uninstall-key child from the three registry views collected by the inventory.
            $hive = '(?:HKLM:|HKCU:|(?:Microsoft\.PowerShell\.Core\\)?Registry::HKEY_(?:LOCAL_MACHINE|CURRENT_USER))'
            if ($action.RegistryPath -notmatch "^$hive\\SOFTWARE\\(?:WOW6432Node\\)?Microsoft\\Windows\\CurrentVersion\\Uninstall\\(?<leaf>[^\\/:*?\[\]\x00-\x1f]+)\z" -or
                $Matches.leaf -in @('.','..') -or $Matches.leaf.Trim() -ne $Matches.leaf -or -not $action.RequiresReview) {
                throw 'Expected a literal uninstall registry key requiring review.'
            }
            $action.CommandPreview = "Remove uninstall key '$($action.RegistryPath)'"
        }
        'ReviewDuplicates' { $action.CommandPreview = 'Manually review duplicate records' }
        default { throw "Unsupported operation: $($action.ActionType)" }
    }
}
foreach ($id in $ActionIds) { if (-not $ids.Contains($id)) { throw "Unknown action ID: $id" } }

$results = @(foreach ($action in $plan.Actions) {
    if ($ActionIds -and $action.ActionId -notin $ActionIds) { continue }
    $status = 'Simulated'
    $exitCode = $null
    $message = [string]$action.CommandPreview
    if ($Execute) {
        try {
            if (($action.RequiresReview -and -not $ActionIds) -or $action.ActionType -eq 'ReviewDuplicates') {
                $status = 'Skipped'
                $message = 'Requires explicit review.'
            }
            elseif ($action.ActionType -eq 'WingetUpgrade') {
                $PSNativeCommandUseErrorActionPreference = $false
                & winget upgrade --id $action.PackageId --exact --version $action.TargetVersion --accept-source-agreements --accept-package-agreements --disable-interactivity | Out-Host
                $exitCode = $LASTEXITCODE
                if ($exitCode -ne 0) { throw "winget failed with exit code $exitCode." }
                $status = 'Success'
            }
            else {
                if (-not $AllowRegistryChanges) { throw 'Registry cleanup requires -AllowRegistryChanges.' }
                if (Test-Path -LiteralPath $action.RegistryPath) {
                    Remove-Item -LiteralPath $action.RegistryPath -Recurse -Force -ErrorAction Stop
                    $status = 'Success'
                }
                else { $status = 'Skipped'; $message = 'Registry key is absent.' }
            }
        }
        catch { $status = 'Failed'; $message = $_.Exception.Message }
    }
    [pscustomobject]@{
        ActionId = $action.ActionId; Name = $action.Name; ActionType = $action.ActionType
        Risk = $action.Risk; Status = $status; Message = $message; ExitCode = $exitCode
    }
})
$failed = @($results | Where-Object Status -eq 'Failed').Count
$outcome = if ($failed) { 'Failed' } elseif ($Execute) { 'Completed' } else { 'Preview' }
$report = [ordered]@{ SchemaVersion = '2.0'; Status = $outcome; FailedCount = $failed; Results = $results }
$resultsPath = [IO.Path]::ChangeExtension((Resolve-Path -LiteralPath $PlanJson).ProviderPath, '.execution-results.json')
$report | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $resultsPath -Encoding utf8
$results | Format-Table -AutoSize
Write-Host "Execution report written to $resultsPath"
if ($failed) { throw "One or more cleanup actions failed. Inspect $resultsPath." }
