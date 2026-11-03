<#
.SYNOPSIS
    Exercise deterministic report and file transformations with local fixtures.
.DESCRIPTION
    Covers backup, Bluetooth, scheduled-task, Windows Update, hashing, ZIP, and
    suite-summary tools without network access, elevation, or machine mutation.
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'Fixture-backed data transformation checks'

$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$temporaryRoot = New-SpsTestDirectory -Prefix 'sps transformation fixtures'
$pwshPath = (Get-Command pwsh).Source

function Invoke-FixtureTool {
    param(
        [Parameter(Mandatory)][string]$RelativePath,
        [Parameter(Mandatory)][string[]]$ArgumentList
    )

    $scriptPath = Join-Path $repositoryRoot $RelativePath
    $result = Invoke-SpsTestProcess -FilePath $pwshPath -WorkingDirectory $repositoryRoot -TimeoutSeconds 60 -ArgumentList (@(
            '-NoLogo', '-NoProfile', '-File', $scriptPath
        ) + $ArgumentList)
    if ($result.ExitCode -ne 0) {
        throw "$RelativePath exited $($result.ExitCode): $($result.CombinedOutput)"
    }
    return $result
}

function Invoke-FixtureCase {
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][scriptblock]$Action)
    try {
        & $Action
        Assert-SpsTest -Condition $true -Message "$Name completed"
    }
    catch {
        Assert-SpsTest -Condition $false -Message "$Name failed: $($_.Exception.Message)"
    }
}

try {
    Invoke-FixtureCase -Name 'Directory hash comparison' -Action {
        $caseRoot = Join-Path $temporaryRoot 'directory hash'
        $pathA = Join-Path $caseRoot 'A'
        $pathB = Join-Path $caseRoot 'B'
        [void](New-Item -ItemType Directory -Path (Join-Path $pathA 'nested'), (Join-Path $pathB 'nested') -Force)
        Set-Content -LiteralPath (Join-Path $pathA 'same.txt'), (Join-Path $pathB 'same.txt') -Value 'same' -Encoding utf8
        Set-Content -LiteralPath (Join-Path $pathA 'changed.txt') -Value 'before' -Encoding utf8
        Set-Content -LiteralPath (Join-Path $pathB 'changed.txt') -Value 'after' -Encoding utf8
        Set-Content -LiteralPath (Join-Path $pathA 'nested/only-a.txt') -Value 'A' -Encoding utf8
        Set-Content -LiteralPath (Join-Path $pathB 'nested/only-b.txt') -Value 'B' -Encoding utf8
        $outputCsv = Join-Path $caseRoot 'comparison.csv'
        [void](Invoke-FixtureTool -RelativePath 'windows/utils/compare-directory-hash.ps1' -ArgumentList @('-PathA', $pathA, '-PathB', $pathB, '-OutputCsv', $outputCsv))
        $rows = @(Import-Csv -LiteralPath $outputCsv)
        Assert-SpsEqual -Actual $rows.Count -Expected 4 -Message 'Directory comparison must emit every relative path once'
        Assert-SpsEqual -Actual (($rows | Group-Object Status | Sort-Object Name | ForEach-Object { "$($_.Name):$($_.Count)" }) -join '|') -Expected 'Different:1|Match:1|OnlyInA:1|OnlyInB:1' -Message 'Directory comparison statuses must be correct'
    }

    Invoke-FixtureCase -Name 'Filtered and flattened ZIP extraction' -Action {
        $caseRoot = Join-Path $temporaryRoot 'zip extraction'
        [void](New-Item -ItemType Directory -Path $caseRoot -Force)
        $zipPath = Join-Path $caseRoot 'fixture.zip'
        $stream = [IO.File]::Open($zipPath, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try {
            $archive = [IO.Compression.ZipArchive]::new($stream, [IO.Compression.ZipArchiveMode]::Create, $false)
            try {
                foreach ($entryDefinition in @(
                        @{ Path = 'nested/note.txt'; Content = 'note' },
                        @{ Path = 'nested/data.bin'; Content = 'binary' }
                    )) {
                    $entry = $archive.CreateEntry($entryDefinition.Path)
                    $writer = [IO.StreamWriter]::new($entry.Open())
                    try { $writer.Write($entryDefinition.Content) } finally { $writer.Dispose() }
                }
            }
            finally { $archive.Dispose() }
        }
        finally { $stream.Dispose() }

        $destination = Join-Path $caseRoot 'normal'
        $logPath = Join-Path $caseRoot 'extract.log'
        [void](Invoke-FixtureTool -RelativePath 'windows/utils/extract-zip-advanced.ps1' -ArgumentList @('-ZipPath', $zipPath, '-Destination', $destination, '-Filter', '*.txt', '-LogFile', $logPath))
        Assert-SpsTest -Condition (Test-Path -LiteralPath (Join-Path $destination 'nested/note.txt') -PathType Leaf) -Message 'Filtered extraction must preserve matching nested paths'
        Assert-SpsTest -Condition (-not (Test-Path -LiteralPath (Join-Path $destination 'nested/data.bin'))) -Message 'Filtered extraction must omit nonmatching entries'
        Assert-SpsTest -Condition ((Get-Content -LiteralPath $logPath -Raw) -match 'nested\\note.txt') -Message 'ZIP extraction must log extracted files'

        $flatDestination = Join-Path $caseRoot 'flat'
        [void](Invoke-FixtureTool -RelativePath 'windows/utils/extract-zip-advanced.ps1' -ArgumentList @('-ZipPath', $zipPath, '-Destination', $flatDestination, '-Filter', '*.txt', '-Flatten'))
        Assert-SpsTest -Condition (Test-Path -LiteralPath (Join-Path $flatDestination 'note.txt') -PathType Leaf) -Message 'Flattened extraction must place files at the destination root'

        $maliciousZipPath = Join-Path $caseRoot 'traversal.zip'
        $maliciousStream = [IO.File]::Open($maliciousZipPath, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try {
            $maliciousArchive = [IO.Compression.ZipArchive]::new($maliciousStream, [IO.Compression.ZipArchiveMode]::Create, $false)
            try {
                $maliciousEntry = $maliciousArchive.CreateEntry('../escape.txt')
                $maliciousWriter = [IO.StreamWriter]::new($maliciousEntry.Open())
                try { $maliciousWriter.Write('must not escape') } finally { $maliciousWriter.Dispose() }
            }
            finally { $maliciousArchive.Dispose() }
        }
        finally { $maliciousStream.Dispose() }
        $traversalDestination = Join-Path $caseRoot 'contained'
        $traversalResult = Invoke-SpsTestProcess -FilePath $pwshPath -WorkingDirectory $repositoryRoot -TimeoutSeconds 60 -ArgumentList @(
            '-NoLogo', '-NoProfile', '-File', (Join-Path $repositoryRoot 'windows/utils/extract-zip-advanced.ps1'),
            '-ZipPath', $maliciousZipPath, '-Destination', $traversalDestination
        )
        Assert-SpsTest -Condition ($traversalResult.ExitCode -ne 0 -and $traversalResult.CombinedOutput -match 'escapes the extraction destination') -Message 'ZIP traversal entries must fail clearly'
        Assert-SpsTest -Condition (-not (Test-Path -LiteralPath (Join-Path $caseRoot 'escape.txt'))) -Message 'ZIP traversal entries must never write outside the destination'
    }

    Invoke-FixtureCase -Name 'Backup manifest drift comparison' -Action {
        $caseRoot = Join-Path $temporaryRoot 'backup manifests'
        $older = Join-Path $caseRoot 'Backup_20260801_010000'
        $newer = Join-Path $caseRoot 'Backup_20260808_010000'
        [void](New-Item -ItemType Directory -Path $older, $newer -Force)
        @{ Results = @(
                @{ Source = 'C:\Data\A'; Success = $true; SizeMB = 10 },
                @{ Source = 'C:\Data\B'; Success = $true; SizeMB = 20 }
            )
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $older 'backup-manifest.json') -Encoding utf8
        @{ Results = @(
                @{ Source = 'C:\Data\A'; Success = $true; SizeMB = 15 },
                @{ Source = 'C:\Data\C'; Success = $false; SizeMB = 5 }
            )
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $newer 'backup-manifest.json') -Encoding utf8
        $outputJson = Join-Path $caseRoot 'result.json'
        $outputCsv = Join-Path $caseRoot 'result.csv'
        [void](Invoke-FixtureTool -RelativePath 'windows/backup/compare-backup-manifests.ps1' -ArgumentList @('-BackupPath', $caseRoot, '-OutputJson', $outputJson, '-OutputCsv', $outputCsv))
        $result = Get-Content -LiteralPath $outputJson -Raw | ConvertFrom-Json
        Assert-SpsEqual -Actual $result.Summary.SourceCount -Expected 3 -Message 'Backup comparison must union all sources'
        Assert-SpsEqual -Actual $result.Summary.DriftCount -Expected 2 -Message 'Backup comparison must report missing-source drift'
        Assert-SpsEqual -Actual ($result.Findings | Where-Object Source -EQ 'C:\Data\A').SizeDeltaMB -Expected 5 -Message 'Backup comparison must calculate size deltas'
    }

    Invoke-FixtureCase -Name 'Bluetooth report drift and posture summary' -Action {
        $caseRoot = Join-Path $temporaryRoot 'bluetooth reports'
        [void](New-Item -ItemType Directory -Path $caseRoot -Force)
        $baselinePath = Join-Path $caseRoot 'baseline.json'
        $currentPath = Join-Path $caseRoot 'current.json'
        @{ Nodes = @(
                @{ Id = 'A'; Name = 'Adapter'; Kind = 'Adapter'; Status = 'OK'; Transport = 'USB' },
                @{ Id = 'B'; Name = 'Old Device'; Kind = 'Peripheral'; Status = 'OK'; Transport = 'Bluetooth' }
            ); Edges = @(); Findings = @()
        } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $baselinePath -Encoding utf8
        @{ Nodes = @(
                @{ Id = 'A'; Name = 'Adapter'; Kind = 'Adapter'; Status = 'Error'; Transport = 'USB' },
                @{ Id = 'C'; Name = 'New Device'; Kind = 'Peripheral'; Status = 'OK'; Transport = 'Bluetooth' }
            ); Edges = @(@{ From = 'A'; To = 'C' }); Findings = @(@{ Severity = 'WARNING'; Message = 'fixture' })
        } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $currentPath -Encoding utf8

        $driftJson = Join-Path $caseRoot 'drift.json'
        $driftCsv = Join-Path $caseRoot 'drift.csv'
        [void](Invoke-FixtureTool -RelativePath 'windows/bluetooth/compare-bluetooth-surface-reports.ps1' -ArgumentList @('-BaselineJson', $baselinePath, '-CurrentJson', $currentPath, '-OutputJson', $driftJson, '-OutputCsv', $driftCsv))
        $drift = Get-Content -LiteralPath $driftJson -Raw | ConvertFrom-Json
        Assert-SpsEqual -Actual $drift.Summary.DriftEvents -Expected 3 -Message 'Bluetooth comparison must detect added, removed, and changed nodes'
        Assert-SpsEqual -Actual (($drift.Findings.DriftType | Sort-Object) -join '|') -Expected 'Added|Removed|StatusChanged' -Message 'Bluetooth drift types must be stable'

        $summaryJson = Join-Path $caseRoot 'summary.json'
        $summaryCsv = Join-Path $caseRoot 'summary.csv'
        [void](Invoke-FixtureTool -RelativePath 'windows/bluetooth/export-bluetooth-posture-summary.ps1' -ArgumentList @('-ReportJson', $currentPath, '-OutputJson', $summaryJson, '-OutputCsv', $summaryCsv))
        $summary = Get-Content -LiteralPath $summaryJson -Raw | ConvertFrom-Json
        Assert-SpsEqual -Actual $summary.Summary.TotalNodes -Expected 2 -Message 'Bluetooth posture summary must count nodes'
        Assert-SpsEqual -Actual $summary.Summary.RiskLevel -Expected 'Medium' -Message 'Warning findings must produce medium risk'
    }

    Invoke-FixtureCase -Name 'Scheduled task inventory drift comparison' -Action {
        $caseRoot = Join-Path $temporaryRoot 'task inventory'
        [void](New-Item -ItemType Directory -Path $caseRoot -Force)
        $baselineCsv = Join-Path $caseRoot 'baseline.csv'
        $currentCsv = Join-Path $caseRoot 'current.csv'
        @(
            [pscustomobject]@{ TaskPath = '\'; TaskName = 'Stable'; State = 'Ready'; PrincipalUserId = 'SYSTEM' },
            [pscustomobject]@{ TaskPath = '\SPS\'; TaskName = 'Changed'; State = 'Ready'; PrincipalUserId = 'SYSTEM' },
            [pscustomobject]@{ TaskPath = '\SPS\'; TaskName = 'Removed'; State = 'Ready'; PrincipalUserId = 'SYSTEM' }
        ) | Export-Csv -LiteralPath $baselineCsv -NoTypeInformation
        @(
            [pscustomobject]@{ TaskPath = '\'; TaskName = 'Stable'; State = 'Ready'; PrincipalUserId = 'SYSTEM' },
            [pscustomobject]@{ TaskPath = '\SPS\'; TaskName = 'Changed'; State = 'Disabled'; PrincipalUserId = 'User' },
            [pscustomobject]@{ TaskPath = '\SPS\'; TaskName = 'Added'; State = 'Ready'; PrincipalUserId = 'SYSTEM' }
        ) | Export-Csv -LiteralPath $currentCsv -NoTypeInformation
        $outputJson = Join-Path $caseRoot 'drift.json'
        $outputCsv = Join-Path $caseRoot 'drift.csv'
        [void](Invoke-FixtureTool -RelativePath 'windows/tasks/compare-scheduled-task-inventory.ps1' -ArgumentList @('-BaselineCsv', $baselineCsv, '-CurrentCsv', $currentCsv, '-OutputJson', $outputJson, '-OutputCsv', $outputCsv))
        $result = Get-Content -LiteralPath $outputJson -Raw | ConvertFrom-Json
        Assert-SpsEqual -Actual $result.Summary.DriftEvents -Expected 4 -Message 'Task comparison must report add, remove, state, and principal drift'
        Assert-SpsEqual -Actual $result.Summary.PrincipalChanged -Expected 1 -Message 'Task comparison must detect principal changes'
    }

    Invoke-FixtureCase -Name 'Windows suite manifest summary' -Action {
        $caseRoot = Join-Path $temporaryRoot 'suite summary'
        [void](New-Item -ItemType Directory -Path $caseRoot -Force)
        $suitePath = Join-Path $caseRoot 'suite.json'
        @{ Results = @(
                @{ Script = 'fast.ps1'; Status = 'OK'; DurationSeconds = 0.5 },
                @{ Script = 'failed.ps1'; Status = 'ERROR'; DurationSeconds = 3.25 },
                @{ Script = 'skipped.ps1'; Status = 'SKIPPED'; DurationSeconds = 1.0 }
            )
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $suitePath -Encoding utf8
        $outputJson = Join-Path $caseRoot 'summary.json'
        $outputCsv = Join-Path $caseRoot 'summary.csv'
        [void](Invoke-FixtureTool -RelativePath 'windows/tasks/export-windows-suite-manifest-summary.ps1' -ArgumentList @('-SuiteJson', $suitePath, '-OutputJson', $outputJson, '-OutputCsv', $outputCsv))
        $result = Get-Content -LiteralPath $outputJson -Raw | ConvertFrom-Json
        Assert-SpsEqual -Actual $result.Summary.Steps -Expected 3 -Message 'Suite summary must count steps'
        Assert-SpsEqual -Actual $result.Summary.Failed -Expected 1 -Message 'Suite summary must count failures'
        Assert-SpsEqual -Actual $result.Summary.TotalDurationSeconds -Expected 4.75 -Message 'Suite summary must total step durations'
    }

    Invoke-FixtureCase -Name 'Windows Update history and service drift' -Action {
        $caseRoot = Join-Path $temporaryRoot 'update drift'
        [void](New-Item -ItemType Directory -Path $caseRoot -Force)
        $historyBaseline = Join-Path $caseRoot 'history-baseline.csv'
        $historyCurrent = Join-Path $caseRoot 'history-current.csv'
        @(
            [pscustomobject]@{ Date = '2026-08-01'; Title = 'Stable'; Operation = 'Install'; ResultCode = '2' },
            [pscustomobject]@{ Date = '2026-08-02'; Title = 'Removed'; Operation = 'Install'; ResultCode = '2' }
        ) | Export-Csv -LiteralPath $historyBaseline -NoTypeInformation
        @(
            [pscustomobject]@{ Date = '2026-08-01'; Title = 'Stable'; Operation = 'Install'; ResultCode = '2' },
            [pscustomobject]@{ Date = '2026-08-03'; Title = 'Added'; Operation = 'Install'; ResultCode = '2' }
        ) | Export-Csv -LiteralPath $historyCurrent -NoTypeInformation
        $historyJson = Join-Path $caseRoot 'history.json'
        [void](Invoke-FixtureTool -RelativePath 'windows/updates/compare-windows-update-history.ps1' -ArgumentList @('-BaselineCsv', $historyBaseline, '-CurrentCsv', $historyCurrent, '-OutputJson', $historyJson, '-OutputCsv', (Join-Path $caseRoot 'history.csv')))
        $history = Get-Content -LiteralPath $historyJson -Raw | ConvertFrom-Json
        Assert-SpsEqual -Actual $history.Summary.Added -Expected 1 -Message 'Update history comparison must detect additions'
        Assert-SpsEqual -Actual $history.Summary.Removed -Expected 1 -Message 'Update history comparison must detect removals'

        $serviceBaseline = Join-Path $caseRoot 'service-baseline.csv'
        $serviceCurrent = Join-Path $caseRoot 'service-current.csv'
        @(
            [pscustomobject]@{ Name = 'wuauserv'; State = 'Running'; StartMode = 'Manual'; Risk = 'Low' },
            [pscustomobject]@{ Name = 'bits'; State = 'Running'; StartMode = 'Manual'; Risk = 'Low' }
        ) | Export-Csv -LiteralPath $serviceBaseline -NoTypeInformation
        @(
            [pscustomobject]@{ Name = 'wuauserv'; State = 'Stopped'; StartMode = 'Disabled'; Risk = 'High' },
            [pscustomobject]@{ Name = 'UsoSvc'; State = 'Running'; StartMode = 'Manual'; Risk = 'Low' }
        ) | Export-Csv -LiteralPath $serviceCurrent -NoTypeInformation
        $serviceJson = Join-Path $caseRoot 'services.json'
        [void](Invoke-FixtureTool -RelativePath 'windows/updates/compare-windows-update-service-posture.ps1' -ArgumentList @('-BaselineCsv', $serviceBaseline, '-CurrentCsv', $serviceCurrent, '-OutputJson', $serviceJson, '-OutputCsv', (Join-Path $caseRoot 'services.csv')))
        $services = Get-Content -LiteralPath $serviceJson -Raw | ConvertFrom-Json
        Assert-SpsEqual -Actual $services.Summary.DriftEvents -Expected 5 -Message 'Service posture comparison must emit all independent drift events'
        Assert-SpsEqual -Actual $services.Summary.RiskChanged -Expected 1 -Message 'Service posture comparison must detect risk changes'
    }
}
finally {
    if (Test-Path -LiteralPath $temporaryRoot -PathType Container) {
        [IO.Directory]::Delete($temporaryRoot, $true)
    }
}

if (-not (Complete-SpsTestSuite)) { exit 1 }
exit 0
