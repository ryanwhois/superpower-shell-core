# Shared by the quick-triage CLI and the desktop investigation profile.
function Invoke-SpsLocalInvestigation {
    param([string]$Directory, [string]$SummaryJson, [string]$SummaryCsv, [switch]$IncludeDriftInventories)
    $Directory = [IO.Path]::GetFullPath($Directory)
    # A run always owns a new directory. No previous artifact can satisfy this run.
    # Summary copies cannot collide with the source evidence, each other, or an earlier run.
    $runId = [guid]::NewGuid().ToString()
    $manifestPath = Join-Path $Directory 'investigation.json'
    $definitions = @(
        @{ Name='collect-host-facts'; Args=@{OutputJson='host.json';OutputCsv='host.csv'}; Files=@('host.json','host.csv') }
        @{ Name='audit-installed-software'; Args=@{OutputCsv='software.csv';OutputCoverageJson='software-coverage.json'}; Files=@('software.csv','software-coverage.json') }
        @{ Name='audit-service-startup-posture'; Args=@{MaxServices=300;OutputJson='services.json';OutputCsv='services.csv'}; Files=@('services.json','services.csv') }
        @{ Name='collect-performance-evidence'; Args=@{IntervalSeconds=2;DurationSeconds=10;TopProcessCount=10;OutputDirectory='performance'}; Files=@('performance/performance-evidence.json','performance/system-samples.csv','performance/process-samples.csv') }
    )
    if ($IncludeDriftInventories) {
        $definitions += @(
            @{Name='export-scheduled-task-inventory'; Args=@{IncludeDisabled=$true;OutputJson='scheduled-tasks.json';OutputCsv='scheduled-tasks.csv'};Files=@('scheduled-tasks.json','scheduled-tasks.csv')}
            @{Name='test-windows-update-service-posture';Args=@{OutputJson='update-posture.json';OutputCsv='update-posture.csv'};Files=@('update-posture.json','update-posture.csv')}
        )
    }
    $destinations = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($definition in $definitions) {
        foreach ($file in $definition.Files) { [void]$destinations.Add([IO.Path]::GetFullPath((Join-Path $Directory $file))) }
    }
    [void]$destinations.Add($manifestPath)
    if ($SummaryJson -and [IO.Path]::GetFullPath($SummaryJson) -eq $manifestPath) { $SummaryJson = $null }
    foreach ($summaryFile in @($SummaryJson,$SummaryCsv)) {
        if (-not $summaryFile) { continue }
        $destination = [IO.Path]::GetFullPath($summaryFile)
        if (-not $destinations.Add($destination) -or (Test-Path -LiteralPath $destination)) { throw "Summary destination already exists or overlaps investigation evidence: $destination" }
    }
    New-Item -ItemType Directory -Path $Directory -ErrorAction Stop | Out-Null
    $steps = foreach ($definition in $definitions) {
        [ordered]@{ Script=$definition.Name; Status='Pending'; StartedAt=$null; EndedAt=$null; Message=''; ExpectedArtifacts=$definition.Files; Artifacts=@() }
    }
    $manifest = [ordered]@{ SchemaVersion='1.0'; Profile='InvestigateThisPC'; RunId=$runId; ComputerName=$env:COMPUTERNAME; StartedAt=[DateTimeOffset]::UtcNow.ToString('o'); EndedAt=$null; Status='Running'; Steps=$steps }
    function Save-Checkpoint {
        $temporary = "$manifestPath.$runId.tmp"
        [IO.File]::WriteAllText($temporary, ($manifest | ConvertTo-Json -Depth 8))
        [IO.File]::Move($temporary, $manifestPath, $true)
    }
    Save-Checkpoint
    for ($i=0; $i -lt $steps.Count; $i++) {
        $definition = $definitions[$i]
        $step = $steps[$i]
        $step.StartedAt = [DateTimeOffset]::UtcNow.ToString('o')
        $step.Status = 'Running'
        Save-Checkpoint
        Write-Host "[$($i+1)/$($steps.Count)] $($step.Script)"
        try {
            $tool = Resolve-SpsToolCommand -Name $step.Script
            if (-not $tool) { throw "Required collector unavailable: $($step.Script)" }
            $arguments = $definition.Args.Clone()
            foreach ($key in @($arguments.Keys)) {
                if ($key -like 'Output*') { $arguments[$key] = Join-Path $Directory $arguments[$key] }
            }
            $global:LASTEXITCODE = 0
            if ([IO.Path]::GetExtension([string]$tool) -ieq '.exe') {
                $tokens = foreach ($key in $arguments.Keys) {
                    "-$key"
                    if ($arguments[$key] -isnot [bool]) { $arguments[$key] }
                }
                & $tool @tokens | Out-Host
            } else { & $tool @arguments | Out-Host }
            if ($LASTEXITCODE -ne 0) { throw "Collector exited with code $LASTEXITCODE" }
            $missing = @($definition.Files | Where-Object { -not [IO.File]::Exists((Join-Path $Directory $_)) })
            if ($missing.Count) { throw "Missing output: $($missing -join ', ')" }
            $step.Status = 'Completed'
            if ($arguments.ContainsKey('OutputCoverageJson')) {
                $coverage = Get-Content -Raw -LiteralPath $arguments.OutputCoverageJson | ConvertFrom-Json
                if ($coverage.Status -notin 'Completed','Empty','Partial','Denied','Failed') { throw 'Unrecognised software coverage status.' }
                $step.Status = $coverage.Status
                $step.Message = "$($coverage.Records) software records; $(@($coverage.Sources).Count) sources checked"
            } elseif ($arguments.ContainsKey('OutputJson')) {
                $report = Get-Content -Raw -LiteralPath $arguments.OutputJson | ConvertFrom-Json
                $unavailable = @($report.Findings | Where-Object Status -In 'ERROR','SKIPPED','DENIED','UNKNOWN','TRUNCATED')
                $step.Message = "$(@($report.Findings).Count) findings, $($unavailable.Count) unavailable"
                if ($unavailable.Count -and @($report.Findings | Where-Object Status -ne 'DENIED').Count -eq 0) { $step.Status='Denied' }
                elseif ($unavailable.Count) { $step.Status='Partial' }
                elseif (@($report.Findings).Count -eq 0) { $step.Status='Empty' }
            } else {
                $performance = Get-Content -Raw -LiteralPath (Join-Path $arguments.OutputDirectory 'performance-evidence.json') | ConvertFrom-Json
                $samples = @($performance.SystemSamples)
                if (-not $samples.Count) { throw 'Performance collection produced no samples.' }
                $sampleStatus = @($samples | ForEach-Object { $_.Availability.Status })
                if (@($sampleStatus | Where-Object { $_ -notin 'Completed','Partial','Denied','Failed' }).Count) { throw 'Unrecognised performance coverage status.' }
                if (@($sampleStatus | Where-Object { $_ -ne 'Denied' }).Count -eq 0) { $step.Status='Denied' }
                elseif (@($sampleStatus | Where-Object { $_ -ne 'Failed' }).Count -eq 0) { $step.Status='Failed' }
                elseif (@($sampleStatus | Where-Object { $_ -ne 'Completed' }).Count) { $step.Status='Partial' }
                $step.Message = "$($samples.Count) performance samples; $(@($sampleStatus | Where-Object { $_ -ne 'Completed' }).Count) incomplete"
            }
        } catch {
            $step.Status = if ($_.Exception -is [UnauthorizedAccessException]) { 'Denied' } else { 'Failed' }
            $step.Message = $_.Exception.Message
        } finally {
            $step.Artifacts = @($definition.Files | Where-Object { [IO.File]::Exists((Join-Path $Directory $_)) })
            $step.EndedAt = [DateTimeOffset]::UtcNow.ToString('o')
            Save-Checkpoint
        }
    }
    $manifest.EndedAt = [DateTimeOffset]::UtcNow.ToString('o')
    $manifest.Status = if (@($steps | Where-Object { $_.Status -notin 'Completed','Empty' }).Count) { 'Partial' } else { 'Completed' }
    Save-Checkpoint
    if ($SummaryJson -and [IO.Path]::GetFullPath($SummaryJson) -ne $manifestPath) { [IO.File]::Copy($manifestPath,[IO.Path]::GetFullPath($SummaryJson),$false) }
    if ($SummaryCsv) { $steps | ForEach-Object { [pscustomobject]$_ } | Export-Csv -LiteralPath $SummaryCsv -NoTypeInformation -NoClobber }
    Write-Host "Investigation $($manifest.Status): $manifestPath"
    return ($manifest.Status -eq 'Completed')
}
