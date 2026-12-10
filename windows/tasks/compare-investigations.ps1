<#
.SYNOPSIS
    Compare locally saved investigation manifests and their collected evidence.
.DESCRIPTION
    Compares software, performance, scheduled task and update service data when both
    runs declare compatible artifacts. Unavailable or incomplete sections retain
    their coverage and timestamps.
.PARAMETER BaselineManifest
    Earlier investigation.json file.
.PARAMETER CurrentManifest
    Later investigation.json file from the same computer.
.PARAMETER OutputJson
    New comparison report. Defaults to a unique file under the SPS output root.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$BaselineManifest,
    [Parameter(Mandatory)][string]$CurrentManifest,
    [string]$OutputJson
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) { throw "Shared tool runtime not found: $toolRuntimePath" }
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $OutputJson) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath ("compare-investigations/" + [guid]::NewGuid().ToString('N') + '.json') }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputJson)

function Read-Run([string]$Path) {
    $file = Get-Item -LiteralPath $Path
    $data = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json
    if ($data.SchemaVersion -ne '1.0' -or -not $data.RunId -or -not $data.ComputerName -or $data.Steps -isnot [array]) { throw "Unsupported investigation manifest: $Path" }
    return @{Directory=$file.DirectoryName; Data=$data}
}

function Get-Coverage($Run, $Definition) {
    $steps = @($Run.Data.Steps | Where-Object Script -eq $Definition.Script)
    if ($steps.Count -ne 1) { return @{Status=if ($steps.Count) {'Ambiguous'} else {'Missing'}; StartedAt=$null; EndedAt=$null} }
    return @{Status=$steps[0].Status; StartedAt=$steps[0].StartedAt; EndedAt=$steps[0].EndedAt}
}

function Get-DeclaredArtifact($Run, $Definition) {
    $step = $Run.Data.Steps | Where-Object Script -eq $Definition.Script
    $names = @($step.Artifacts | Where-Object { [IO.Path]::GetFileName($_) -like $Definition.Pattern })
    if ($names.Count -ne 1) { throw 'Required artifact is missing or ambiguous.' }
    $name = $names[0]
    if ([IO.Path]::IsPathRooted($name) -or $name -match '(^|[\\/])\.\.([\\/]|$)|:') { throw 'Invalid relative artifact path.' }
    $path = $Run.Directory
    foreach ($segment in ($name -split '[\\/]')) {
        $path = Join-Path $path $segment
        if ((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked artifacts require separate review.' }
    }
    if (-not [IO.File]::Exists($path)) { throw 'Declared artifact is unavailable.' }
    return $path
}

function Get-SoftwareMap([string]$Path) {
    $map = @{}
    foreach ($app in (Import-Csv -LiteralPath $Path)) {
        if (-not $app.Name) { throw 'Software row has no name.' }
        $key = @($app.Name, $app.Publisher, $app.Source) | ConvertTo-Json -Compress -AsArray
        if (-not $map.ContainsKey($key)) { $map[$key] = [Collections.Generic.List[string]]::new() }
        $map[$key].Add([string]$app.Version)
    }
    return $map
}

function Compare-Software([string]$BeforePath, [string]$AfterPath) {
    $left = Get-SoftwareMap $BeforePath
    $right = Get-SoftwareMap $AfterPath
    foreach ($key in @(@($left.Keys) + @($right.Keys) | Sort-Object -Unique)) {
        $before = @($left[$key] | Where-Object { $null -ne $_ } | Sort-Object)
        $after = @($right[$key] | Where-Object { $null -ne $_ } | Sort-Object)
        $kind = if (-not $left.ContainsKey($key)) {'Appeared'} elseif (-not $right.ContainsKey($key)) {'Disappeared'}
            elseif ((ConvertTo-Json -InputObject $before -Compress) -cne (ConvertTo-Json -InputObject $after -Compress)) {'Changed'}
        if ($kind) { [pscustomobject]@{Kind=$kind; Key=(($key | ConvertFrom-Json) -join ' / '); Before=$before; After=$after} }
    }
}

function Compare-Domain($Definition, [string]$BeforePath, [string]$AfterPath, [string]$ScratchPath) {
    if ($Definition.Name -eq 'Software') { Compare-Software $BeforePath $AfterPath; return }
    $comparator = Resolve-SpsToolCommand -Name $Definition.Compare
    if ($Definition.Name -eq 'Performance') {
        $parameters = @{BaselineJson=$BeforePath; CurrentJson=$AfterPath; OutputDirectory=$ScratchPath}
        $reportFile = Join-Path $ScratchPath 'performance-evidence-comparison.json'
    } else {
        $reportFile = Join-Path $ScratchPath 'drift.json'
        $parameters = @{BaselineCsv=$BeforePath; CurrentCsv=$AfterPath; OutputJson=$reportFile; OutputCsv=(Join-Path $ScratchPath 'drift.csv')}
    }
    $global:LASTEXITCODE = 0
    if ($SpsPackagedMode) {
        $tokens = foreach ($key in $parameters.Keys) { "-$key"; $parameters[$key] }
        & $comparator @tokens | Out-Null
    } else { & $comparator @parameters | Out-Null }
    if ($LASTEXITCODE -ne 0) { throw 'The domain comparator failed.' }
    $details = Get-Content -LiteralPath $reportFile -Raw | ConvertFrom-Json
    if ($Definition.Name -eq 'Performance') {
        foreach ($metric in $details.Metrics) {
            if ($metric.Assessment -eq 'CannotCompare' -or $metric.AbsoluteDelta -ne 0) {
                [pscustomobject]@{Kind=if ($metric.Assessment -eq 'CannotCompare') {'CannotCompare'} else {'Changed'}; Key=$metric.Metric; Before=$metric.BaselineAverage; After=$metric.CurrentAverage}
            }
        }
        return
    }
    foreach ($row in $details.Findings) {
        if ($null -eq $row) { continue }
        $kind = switch ($row.DriftType) { Added {'Appeared'} Removed {'Disappeared'} default {'Changed'} }
        $key = if ($Definition.Name -eq 'ScheduledTasks') { "$($row.TaskPath)$($row.TaskName)" } else { $row.Service }
        $before = [ordered]@{}
        $after = [ordered]@{}
        foreach ($property in $row.PSObject.Properties) {
            if ($property.Name.StartsWith('Baseline')) { $before[$property.Name.Substring(8)] = $property.Value }
            if ($property.Name.StartsWith('Current')) { $after[$property.Name.Substring(7)] = $property.Value }
        }
        [pscustomobject]@{Kind=$kind; Key=$key; Before=$before; After=$after}
    }
}

$baseline = Read-Run $BaselineManifest
$current = Read-Run $CurrentManifest
$definitions = @(
    @{Name='Software'; Script='audit-installed-software'; Pattern='*.csv'}
    @{Name='Performance'; Script='collect-performance-evidence'; Pattern='performance-evidence.json'; Compare='compare-performance-evidence'}
    @{Name='ScheduledTasks'; Script='export-scheduled-task-inventory'; Pattern='*.csv'; Compare='compare-scheduled-task-inventory'}
    @{Name='UpdatePosture'; Script='test-windows-update-service-posture'; Pattern='*.csv'; Compare='compare-windows-update-service-posture'}
)
$sections = foreach ($def in $definitions) {
    $left = Get-Coverage $baseline $def
    $right = Get-Coverage $current $def
    $section = [ordered]@{ Name=$def.Name; BaselineCoverage=$left; CurrentCoverage=$right; Status='CannotCompare'; Message=''; Changes=@() }
    $scratch = $null
    try {
        if ($baseline.Data.ComputerName -ne $current.Data.ComputerName) { throw 'Investigations identify different computers.' }
        $usable = if ($def.Name -eq 'Performance') { @('Completed','Partial') } else { @('Completed','Empty') }
        if ($left.Status -notin $usable -or $right.Status -notin $usable) { throw "Collection coverage: $($left.Status) / $($right.Status)." }
        $beforePath = Get-DeclaredArtifact $baseline $def
        $afterPath = Get-DeclaredArtifact $current $def
        if ($def.Name -eq 'Performance') {
            foreach ($path in @($beforePath,$afterPath)) {
                if ((Get-Content -Raw -LiteralPath $path | ConvertFrom-Json).ComputerName -ne $baseline.Data.ComputerName) { throw 'Performance data identifies a different computer.' }
            }
        } else {
            foreach ($pair in @(@($beforePath,$left),@($afterPath,$right))) {
                $rows = @(Import-Csv -LiteralPath $pair[0])
                if (-not $rows.Count -and $pair[1].Status -ne 'Empty') { throw 'Completed collection has no rows.' }
                if ($rows.Count -and $pair[1].Status -eq 'Empty') { throw 'Rows conflict with empty collection coverage.' }
            }
        }
        $scratch = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N')))
        $section.Changes = @(Compare-Domain $def $beforePath $afterPath $scratch.FullName)
        $section.Status = 'Compared'
    } catch { $section.Message = $_.Exception.Message }
    finally {
        if ($scratch) {
            foreach ($file in [IO.Directory]::EnumerateFiles($scratch.FullName)) { [IO.File]::Delete($file) }
            [IO.Directory]::Delete($scratch.FullName)
        }
    }
    [pscustomobject]$section
}
$report = [pscustomobject]@{
    SchemaVersion='1.0'
    Baseline=$baseline.Data | Select-Object RunId,ComputerName,StartedAt,EndedAt
    Current=$current.Data | Select-Object RunId,ComputerName,StartedAt,EndedAt
    Sections=@($sections)
}
$stream = [IO.File]::Open([IO.Path]::GetFullPath($OutputJson), [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
try {
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes(($report | ConvertTo-Json -Depth 12))
    $stream.Write($bytes, 0, $bytes.Length)
} finally { $stream.Dispose() }
$report
