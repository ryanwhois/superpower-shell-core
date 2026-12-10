<#
.SYNOPSIS
    Check the desktop investigation profile using four inert collectors.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'Local investigation'
. (Join-Path $PSScriptRoot '../script-style/local-investigation.ps1')
$fixture = New-SpsTestDirectory -Prefix 'sps-local-investigation'
function Resolve-SpsToolCommand([string]$Name) { Join-Path $fixture "$Name.ps1" }
$findingsFixture = @'
param($OutputJson,$OutputCsv,$MaxServices,[switch]$IncludeDisabled)
@{ Findings=@(@{Status='OK'}) } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $OutputJson
'Name,Status' | Set-Content -LiteralPath $OutputCsv
'@
Set-Content (Join-Path $fixture 'collect-host-facts.ps1') $findingsFixture
Set-Content (Join-Path $fixture 'audit-service-startup-posture.ps1') $findingsFixture
$software = Join-Path $fixture 'audit-installed-software.ps1'
Set-Content $software @'
param($OutputCsv,$OutputCoverageJson)
"Name,Version" | Set-Content -LiteralPath $OutputCsv
@{Status='Empty';Records=0;Sources=@(@{Status='Empty'})} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $OutputCoverageJson
'@
$performance = Join-Path $fixture 'collect-performance-evidence.ps1'
Set-Content $performance @'
param($OutputDirectory,$DurationSeconds,$IntervalSeconds,$TopProcessCount)
[IO.Directory]::CreateDirectory($OutputDirectory) | Out-Null
@{SystemSamples=@(@{Availability=@{Status='Completed'}})} | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $OutputDirectory 'performance-evidence.json')
foreach ($f in 'process-samples.csv','system-samples.csv') { [IO.File]::WriteAllText((Join-Path $OutputDirectory $f),'{}') }
'@
$dir = Join-Path $fixture 'first run'
Assert-SpsTest (Invoke-SpsLocalInvestigation $dir) 'Complete run succeeds'
$m=Get-Content -Raw -LiteralPath (Join-Path $dir 'investigation.json') | ConvertFrom-Json
Assert-SpsEqual $m.Status 'Completed' 'Completed investigation is labelled'
Assert-SpsEqual $m.Steps[1].Status 'Empty' 'An empty software inventory remains visible'
Assert-SpsEqual $m.Steps[3].Artifacts.Count 3 'All performance artifacts recorded'
Set-Content (Join-Path $fixture 'export-scheduled-task-inventory.ps1') $findingsFixture
Set-Content (Join-Path $fixture 'test-windows-update-service-posture.ps1') $findingsFixture
$overlap = Join-Path $fixture 'overlap'
Assert-SpsThrow { Invoke-SpsLocalInvestigation $overlap -SummaryCsv (Join-Path $overlap 'investigation.json') } 'Summary copy cannot overwrite the run manifest'
Assert-SpsTest (-not (Test-Path -LiteralPath $overlap)) 'Reject overlapping outputs before collection'
$withDrift = Join-Path $fixture 'optional drift'
Assert-SpsTest (Invoke-SpsLocalInvestigation $withDrift -IncludeDriftInventories) 'Optional passive task and service data collected'
$optional = Get-Content -Raw -LiteralPath (Join-Path $withDrift 'investigation.json') | ConvertFrom-Json
Assert-SpsEqual $optional.Steps.Count 6 'Optional collectors append two steps'
Assert-SpsEqual $optional.Steps[4].Artifacts.Count 2 'Task JSON and CSV declared'
Assert-SpsEqual $optional.Steps[5].Status 'Completed' 'Update collection coverage retained'
Assert-SpsThrow { Invoke-SpsLocalInvestigation $dir } 'Existing directories cannot supply stale results'
Set-Content $software 'param($OutputCsv); throw [UnauthorizedAccessException]::new("Fixture denial")'
Set-Content $performance 'param($OutputDirectory,$DurationSeconds,$IntervalSeconds,$TopProcessCount)'
$partial=Join-Path $fixture 'second run'
Assert-SpsTest (-not (Invoke-SpsLocalInvestigation $partial)) 'Unavailable evidence returns incomplete'
$m=Get-Content -Raw -LiteralPath (Join-Path $partial 'investigation.json') | ConvertFrom-Json
Assert-SpsEqual $m.Steps[1].Status 'Denied' 'Provider denial survives serialisation'
Assert-SpsEqual $m.Steps[3].Status 'Failed' 'A successful child cannot claim missing artifacts'
Assert-SpsEqual $m.Steps[3].Artifacts.Count 0 'Missing artifacts cannot be opened'
if (-not (Complete-SpsTestSuite)) { exit 1 }
