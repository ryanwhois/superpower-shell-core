<#
.SYNOPSIS
    Compare fabricated software, performance, scheduled task and update evidence.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$compare = Join-Path $root 'windows/tasks/compare-investigations.ps1'
$scratch = Join-Path $root ("output/tests/investigation-comparison/" + [guid]::NewGuid().ToString('N'))
$paths = foreach ($side in 'baseline','current') {
    $dir = New-Item -ItemType Directory -Path (Join-Path $scratch $side) -Force
    $v = if ($side -eq 'baseline') {'1'} else {'2'}
    $exclusive = if ($side -eq 'baseline') {'Retired'} else {'New'}
    $state = if ($side -eq 'baseline') {'Ready'} else {'Disabled'}
    @([pscustomobject]@{Name='App'; Version=$v; Publisher='SPS'; Source='Fixture'},
      [pscustomobject]@{Name=$exclusive; Version='1'; Publisher='SPS'; Source='Fixture'}) | Export-Csv (Join-Path $dir 'software.csv')
    [pscustomobject]@{TaskPath='\';TaskName='fixture';State=$state;PrincipalUserId='fixture'} | Export-Csv (Join-Path $dir 'tasks.csv')
    [pscustomobject]@{Name='svc';State=$state;StartMode='Auto';Risk='OK'} | Export-Csv (Join-Path $dir 'updates.csv')
    @{SchemaVersion='1.0'; Tool='collect-performance-evidence'; ComputerName='FIXTURE'; CounterAvailability='NullWhenUnavailable'
      Collection=@{SampleCount=1;IntervalSeconds=5}; SystemSamples=@(@{CpuPercent=[int]$v;DiskActivePercent=$null;NetworkMbps=0})} |
        ConvertTo-Json -Depth 8 | Set-Content (Join-Path $dir 'performance-evidence.json')
    $steps = foreach ($pair in @(
        @('audit-installed-software','software.csv'), @('collect-performance-evidence','performance-evidence.json'),
        @('export-scheduled-task-inventory','tasks.csv'), @('test-windows-update-service-posture','updates.csv'))) {
        @{Script=$pair[0];Status='Completed';StartedAt='2026-03-01T10:00:00Z';EndedAt='2026-03-01T10:00:05Z';Artifacts=@($pair[1])}
    }
    $path = Join-Path $dir 'investigation.json'
    @{SchemaVersion='1.0';RunId=$side;ComputerName='FIXTURE';StartedAt='2026-03-01T10:00:00Z';EndedAt='2026-03-01T10:00:10Z';Steps=$steps} |
        ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $path
    $path
}
function Invoke-Fixture([string]$Name) {
    $out = Join-Path $scratch "$Name.json"
    & $compare -BaselineManifest $paths[0] -CurrentManifest $paths[1] -OutputJson $out | Out-Null
    (Get-Content -Raw -LiteralPath $out | ConvertFrom-Json).Sections
}
$sections = Invoke-Fixture 'complete'
foreach ($section in $sections) { if ($section.Status -ne 'Compared') { throw "$($section.Name): $($section.Message)" } }
$software = $sections | Where-Object Name -eq Software
if (($software.Changes.Kind | Sort-Object) -join ',' -ne 'Appeared,Changed,Disappeared') { throw 'Software deltas lost additions, changes or removals.' }
$metrics = ($sections | Where-Object Name -eq Performance).Changes
if (@($metrics | Where-Object { $_.Key -eq 'DiskActivePercent' -and $_.Kind -eq 'CannotCompare' }).Count -ne 1) { throw 'An unavailable counter became comparable.' }
if (@($metrics | Where-Object Key -eq 'NetworkMbps').Count) { throw 'Measured stable zero should be comparable.' }
if (@($metrics | Where-Object { $_.Key -eq 'CpuPercent' -and $_.Kind -eq 'Changed' }).Count -ne 1) { throw 'Measured CPU change was lost.' }
foreach ($name in 'ScheduledTasks','UpdatePosture') {
    if (@(($sections | Where-Object Name -eq $name).Changes | Where-Object Kind -eq Changed).Count -ne 1) { throw "$name native comparator did not forward change." }
}
$currentData = Get-Content -LiteralPath $paths[1] -Raw | ConvertFrom-Json
$currentData.Steps[0].Status='Partial'
$currentData.Steps[1].Artifacts=@('../baseline/performance-evidence.json')
$currentData.Steps[2].Artifacts=@('missing.csv')
$currentData.Steps[3].Status='Denied'
$currentData | ConvertTo-Json -Depth 8 | Set-Content $paths[1]
$sections = Invoke-Fixture 'incomplete'
foreach ($section in $sections) { if ($section.Status -ne 'CannotCompare' -or $section.Changes.Count) { throw "Incomplete evidence became actionable drift: $($section.Name)" } }
if ($sections[0].CurrentCoverage.Status -ne 'Partial' -or -not $sections[0].BaselineCoverage.EndedAt) { throw 'Coverage or timestamps were lost.' }

# Test the sampling layer without contacting CIM or enumerating real processes.
$source = Join-Path $root 'windows/performance/collect-performance-evidence.ps1'
$ast = [Management.Automation.Language.Parser]::ParseFile($source,[ref]$null,[ref]$null)
foreach ($name in 'Get-SystemSnapshot','Get-SampleValue') {
    $definition = $ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
    . ([scriptblock]::Create($definition.Extent.Text))
}
function Get-CimInstance { [CmdletBinding()]param($ClassName,$Filter); if ($ClassName -like '*PerfOS_Processor') { [pscustomobject]@{PercentProcessorTime=0} } }
function Get-Process { [CmdletBinding()]param() }
$observed = Get-SystemSnapshot
if ($null -ne $observed.NetworkMbps -or $null -ne $observed.DiskActivePercent -or $null -ne $observed.AvailableMemoryMB -or $observed.CpuPercent -ne 0 -or $null -eq $observed.CpuPercent) { throw 'Unavailable providers and measured zero were conflated.' }
if ($observed.Availability.Status -ne 'Partial' -or 'NetworkMbps' -notin $observed.Availability.UnavailableMetrics) { throw 'Degraded performance collection was reported complete.' }
function Get-CimInstance { [CmdletBinding()]param($ClassName,$Filter); Write-Error -Exception ([UnauthorizedAccessException]::new('Fixture denied')) -Category PermissionDenied }
function Get-Process { [CmdletBinding()]param(); Write-Error -Exception ([UnauthorizedAccessException]::new('Fixture denied')) -Category PermissionDenied }
if ((Get-SystemSnapshot).Availability.Status -ne 'Denied') { throw 'Denied performance providers were reported as an empty collection.' }
$dashboard = Join-Path $root 'windows/performance/monitor-performance-dashboard.ps1'
$dashboardAst = [Management.Automation.Language.Parser]::ParseFile($dashboard,[ref]$null,[ref]$null)
foreach ($name in 'Get-DashboardCounter','Get-DashboardStatistic','Get-PerformanceSnapshot') {
    $definition = $dashboardAst.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
    . ([scriptblock]::Create($definition.Extent.Text))
}
function Get-Counter {
    [CmdletBinding()]param([string]$Path)
    if ($Path -like '*Processor Time') { [pscustomobject]@{ CounterSamples=@([pscustomobject]@{Status=0;CookedValue=0}) }; return }
    throw 'Fixture unavailable'
}
function Get-NetAdapter { [CmdletBinding()]param([switch]$Physical); return }
$screen = Get-PerformanceSnapshot
if ($null -ne $screen.NetworkMbps -or $null -ne $screen.DiskReadMBps -or $null -eq $screen.CpuPercent -or $screen.CpuPercent -ne 0) { throw 'Dashboard replaced unavailable data with a numeric reading.' }
if ((Get-DashboardStatistic @() 'Average') -ne 'Unavailable') { throw 'An empty dashboard statistic appeared numeric.' }
Remove-Item Function:\Get-Process
Remove-Item Function:\Get-CimInstance

# Load the actual software entry point with every registry read replaced.
function Get-ItemProperty {
    [CmdletBinding()]param($Path)
    if ($registryCase -eq 'Denied' -or ($registryCase -eq 'Partial' -and $Path -like '*WOW6432Node*')) {
        Write-Error -Exception ([UnauthorizedAccessException]::new('Fixture denied')) -Category PermissionDenied
    } elseif ($registryCase -eq 'Partial') { [pscustomobject]@{DisplayName='Fixture app'; DisplayVersion='1'} }
}
foreach ($registryCase in 'Empty','Partial','Denied') {
    $csv = Join-Path $scratch "$registryCase-software.csv"
    $receipt = Join-Path $scratch "$registryCase-coverage.json"
    & (Join-Path $root 'windows/system/audit-installed-software.ps1') -OutputCsv $csv -OutputCoverageJson $receipt | Out-Null
    $state = Get-Content $receipt -Raw | ConvertFrom-Json
    if ($state.Status -ne $registryCase -or $state.Sources.Count -ne 3) { throw "Software coverage fixture $registryCase returned $($state.Status)." }
}
# Exercise the exact sample parsing and path segments used by the WinUI renderer.
# The adapter just serialises geometry for comparison against independent coordinates.
$chartSource = [IO.File]::ReadAllText((Join-Path $root 'windows/ui/winui3/SuperpowerShell.UI/Services/InvestigationChartSeries.cs'))
$adapter = @'
public static class ChartFixture
{
    public static string Render(string json, string metric, bool explicitAvailability)
    {
        using var document = JsonDocument.Parse(json);
        var values = InvestigationChartSeries.Read(document.RootElement, metric, explicitAvailability);
        var paths = new List<List<double[]>>();
        foreach (var segment in InvestigationChartSeries.Segments(values, 100, 40, 100))
        {
            var points = new List<double[]>();
            foreach (var (x, y) in segment) points.Add(new[] {x, y});
            paths.Add(points);
        }
        return JsonSerializer.Serialize(paths);
    }
}
'@
Add-Type -TypeDefinition ($chartSource + [Environment]::NewLine + $adapter)
$chart = [SuperpowerShell.UI.Services.ChartFixture]
$chartJson = '[{"DiskActivePercent":0},{"DiskActivePercent":null},{"DiskActivePercent":0},{"DiskActivePercent":50},{}]'
if ($chart::Render($chartJson, 'DiskActivePercent', $true) -ne '[[[2,42]],[[52,42],[77,22]]]') { throw 'Measured zeros, gaps or original chart positions were lost.' }
if ($chart::Render($chartJson, 'DiskActivePercent', $false) -ne '[[[77,22]]]') { throw 'Ambiguous legacy disk zeros became chart points.' }
if ($chart::Render('[{},{"CpuPercent":null},{"CpuPercent":"0"},{"CpuPercent":-4}]', 'CpuPercent', $true) -ne '[]') { throw 'Unavailable or invalid readings became a visible line.' }
Write-Host 'Investigation comparison and chart geometry fixtures passed.'
