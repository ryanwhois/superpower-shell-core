<#
.SYNOPSIS
    Check saved package inventory and typed dispatch using an inert winget stub.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'Typed software cleanup'
$software = Join-Path $PSScriptRoot '../windows/software'
$scratch = Join-Path ([IO.Path]::GetTempPath()) ('sps-software-fixture-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($scratch)
$inventory = Join-Path $scratch 'source inventory.json'
$audit = Join-Path $scratch 'audit.json'
$planPath = Join-Path $scratch 'cleanup plan.json'
$report = [IO.Path]::ChangeExtension($planPath,'.execution-results.json')
$calls = [Collections.Generic.List[string]]::new()
$fakeCode = 0
function winget { $calls.Add(($args -join ' ')); $global:LASTEXITCODE = $fakeCode }
function Invoke-Plan([hashtable]$Options) {
    & (Join-Path $software 'execute-software-cleanup.ps1') -PlanJson $planPath @Options | Out-Null
}
function Assert-Rejected([scriptblock]$Operation,[string]$Pattern) {
    $message = ''
    try { & $Operation } catch { $message = $_.Exception.Message }
    Assert-SpsTest -Condition ($message -match $Pattern) -Message "Expected '$Pattern', received '$message'."
}
try {
    @{ Findings=@() } | ConvertTo-Json | Set-Content -LiteralPath $inventory
    @{ Findings=@(@{ Id='Fixture.App'; Name='Fixture'; InstalledVersion='1.0'; AvailableVersion='1.1'; BreakingRisk='Low' }) } |
        ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $audit
    & (Join-Path $software 'plan-software-cleanup.ps1') -ProgramInventoryJson $inventory -PackageAuditJson $audit -OutputPlanJson $planPath -OutputPlanCsv (Join-Path $scratch 'plan.csv') | Out-Null
    $plan = Get-Content -LiteralPath $planPath -Raw | ConvertFrom-Json -AsHashtable
    Assert-SpsEqual -Actual $plan.Actions[0].PackageId -Expected 'Fixture.App' -Message 'Planner stores the package identifier'
    $plan.Actions[0].CommandPreview = 'incorrect display text'
    $plan | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $planPath
    Invoke-Plan @{}
    Assert-SpsEqual -Actual $calls.Count -Expected 0 -Message 'Preview never calls the fake package manager'
    $apply = @{ Execute=$true; ConfirmToken='I_UNDERSTAND_THE_RISK' }
    Invoke-Plan $apply
    Assert-SpsTest -Condition ($calls[0] -match '--id Fixture.App --exact --version 1.1') -Message 'Typed fields select the exact package and version'
    $fakeCode = 12
    Assert-Rejected { Invoke-Plan $apply } 'actions failed'
    $receipt = Get-Content -LiteralPath $report -Raw | ConvertFrom-Json
    Assert-SpsEqual -Actual $receipt.Status -Expected Failed -Message 'Nonzero exit yields an overall failure'
    Assert-SpsEqual -Actual $receipt.Results[0].ExitCode -Expected 12 -Message 'Action preserves native exit'
    $plan.Actions += @{ ActionId='WIN-ACT-2'; Name='bad'; ActionType='RemoveRegistryEntry'; RegistryPath='C:\NoSuchFolder'; RequiresReview=$true }
    $plan | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $planPath
    $before = $calls.Count
    Assert-Rejected { Invoke-Plan ($apply + @{ ActionIds=@('WIN-ACT-1') }) } 'literal uninstall registry key'
    Assert-SpsEqual -Actual $calls.Count -Expected $before -Message 'Invalid last row blocks the full batch before dispatch'
    $plan.Actions[1].RegistryPath = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\FixtureKey'
    $plan.Actions[1].Risk = 'High'
    $plan | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $planPath
    Invoke-Plan @{ActionIds=@('WIN-ACT-2')}
    Assert-Rejected { Invoke-Plan ($apply + @{ActionIds=@('WIN-ACT-2')}) } 'actions failed'
    $legacy = @{ Tool='plan-software-cleanup'; SchemaVersion='1.0'; Actions=@($plan.Actions[0]) }
    $legacy | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $planPath
    Invoke-Plan @{}
    Assert-Rejected { Invoke-Plan $apply } 'view-only'
}
finally {
    if ((Split-Path -Parent $scratch) -eq [IO.Path]::GetTempPath().TrimEnd('\','/') -and
        (Split-Path -Leaf $scratch) -match '^sps-software-fixture-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $scratch -Recurse -Force
    }
}
if (-not (Complete-SpsTestSuite)) { exit 1 }
