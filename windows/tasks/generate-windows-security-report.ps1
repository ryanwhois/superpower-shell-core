<#
.SYNOPSIS
    Generate a markdown report from Windows security suite artifacts.
.DESCRIPTION
    Reads JSON and CSV outputs from the Windows suite, summarizes the important
    counts, and writes a concise markdown report for human review.
.PARAMETER InputDirectory
    Directory containing the suite artifacts.
.PARAMETER OutputMarkdown
    Markdown file to write.
.PARAMETER OutputJson
    JSON summary file to write.
.PARAMETER OutputCsv
    CSV artifact inventory file to write.
.EXAMPLE
    .\windows\tasks\generate-windows-security-report.ps1 -InputDirectory .\output\run-windows-security-suite
#>
param(
	[string]$InputDirectory = $null,

	[string]$OutputMarkdown,

	[string]$OutputJson,

	[string]$OutputCsv
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('InputDirectory')) { $InputDirectory = Resolve-SpsToolOutputPath -RelativePath 'run-windows-security-suite' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson, $OutputMarkdown)

function Escape-Markdown {
	param([string]$Text)

	if ($null -eq $Text) {
		return ''
	}

	return ($Text -replace '\|', '\|' -replace '\r?\n', ' ')
}

function ConvertTo-MarkdownTable {
	param(
		[object[]]$Rows,
		[string[]]$Columns
	)

	if (-not $Rows -or @($Rows).Count -eq 0) {
		return @('| Value |', '| --- |', '| _No data_ |')
	}

	$lines = @()
	$lines += '| ' + ($Columns -join ' | ') + ' |'
	$lines += '| ' + (($Columns | ForEach-Object { '---' }) -join ' | ') + ' |'

	foreach ($row in $Rows) {
		$values = foreach ($column in $Columns) {
			Escape-Markdown ([string]($row.$column))
		}
		$lines += '| ' + ($values -join ' | ') + ' |'
	}

	return $lines
}

function Add-MarkdownLines {
	param(
		[System.Collections.Generic.List[string]]$Target,
		[object[]]$Lines
	)

	foreach ($line in $Lines) {
		$Target.Add([string]$line)
	}
}

function Get-JsonArtifact {
	param([string]$Path)

	if (-not (Test-Path $Path)) {
		return $null
	}

	try {
		return Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
	}
	catch {
		return [PSCustomObject]@{
			Error = $_.Exception.Message
			Path  = $Path
		}
	}
}

function Get-CsvRowCount {
	param([string]$Path)

	if (-not (Test-Path $Path)) {
		return 0
	}

	try {
		return @(Import-Csv -LiteralPath $Path).Count
	}
	catch {
		return 0
	}
}

function Get-JsonRowCount {
	param([object]$Value)

	if ($null -eq $Value) {
		return 0
	}

	if ($Value -is [System.Array]) {
		return @($Value).Count
	}

	foreach ($propertyName in @('Results', 'Events', 'Artifacts', 'Findings', 'Rows', 'Items')) {
		if ($Value.PSObject.Properties.Match($propertyName).Count -gt 0) {
			$propertyValue = $Value.$propertyName
			if ($propertyValue -is [System.Array]) {
				return @($propertyValue).Count
			}
		}
	}

	return 1
}

function Get-TopCountRows {
	param(
		[object[]]$Items,
		[string]$NameProperty = 'Name',
		[string]$CountProperty = 'Count',
		[int]$Top = 5
	)

	@($Items) | Select-Object -First $Top | ForEach-Object {
		[PSCustomObject]@{
			Name  = [string]($_.$NameProperty)
			Count = [int]($_.$CountProperty)
		}
	}
}

if (-not (Test-Path $InputDirectory)) {
	throw "Input directory not found: $InputDirectory"
}

if (-not $OutputMarkdown) {
	$OutputMarkdown = Join-Path $InputDirectory 'windows-security-report.md'
}

if (-not $OutputJson) {
	$OutputJson = Join-Path $InputDirectory 'windows-security-report.json'
}

if (-not $OutputCsv) {
	$OutputCsv = Join-Path $InputDirectory 'windows-security-report.csv'
}

$InputRoot = (Resolve-Path -LiteralPath $InputDirectory).Path.TrimEnd('\')
$suiteJsonPath = Join-Path $InputDirectory 'windows-security-suite.json'
$suiteCsvPath = Join-Path $InputDirectory 'windows-security-suite.csv'
# Collect-incident-bundle Manifest Paths
$bundleManifestPath = Join-Path $InputDirectory 'incident-bundle\manifest.json'
$bundleManifestCsvPath = Join-Path $InputDirectory 'incident-bundle\manifest.csv'
# Audit-logon-failures Artifact Paths
$logonJsonPath = Join-Path $InputDirectory 'artifacts\windows-logon-failures.json'
$logonCsvPath = Join-Path $InputDirectory 'artifacts\windows-logon-failures.csv'

$suite = Get-JsonArtifact -Path $suiteJsonPath
$bundleManifest = Get-JsonArtifact -Path $bundleManifestPath
$logonFailures = Get-JsonArtifact -Path $logonJsonPath

$reportPaths = @($OutputJson, $OutputCsv, $OutputMarkdown) | Where-Object { $_ } | ForEach-Object { [IO.Path]::GetFullPath($_) }
$allArtifacts = Get-ChildItem -LiteralPath $InputDirectory -Recurse -File -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -notin $reportPaths } |
	Where-Object { $_.Extension -in @('.json', '.csv') } |
	Sort-Object FullName

$markdown = New-Object System.Collections.Generic.List[string]
$markdown.Add('# Windows Security Report')
$markdown.Add('')
$markdown.Add("Generated at: $((Get-Date).ToUniversalTime().ToString('o'))")
$markdown.Add("Input directory: `"$InputDirectory`"")
$markdown.Add("Output markdown: `"$OutputMarkdown`"")
$markdown.Add('')

$markdown.Add('## Suite Summary')
if ($suite -and $suite.Summary) {
	$suiteSummaryRows = @(
		[PSCustomObject]@{ Metric = 'Total steps'; Value = $suite.Summary.TotalSteps }
		[PSCustomObject]@{ Metric = 'Succeeded'; Value = $suite.Summary.Succeeded }
		[PSCustomObject]@{ Metric = 'Failed'; Value = $suite.Summary.Failed }
		[PSCustomObject]@{ Metric = 'Skipped'; Value = $suite.Summary.Skipped }
		[PSCustomObject]@{ Metric = 'Output directory'; Value = $suite.Summary.OutputDirectory }
	)
	Add-MarkdownLines -Target $markdown -Lines (ConvertTo-MarkdownTable -Rows $suiteSummaryRows -Columns @('Metric', 'Value'))
	$markdown.Add('')

	$suiteRows = @($suite.Results) | Select-Object -First 20
	$markdown.Add('### Steps')
	Add-MarkdownLines -Target $markdown -Lines (ConvertTo-MarkdownTable -Rows $suiteRows -Columns @('Script', 'Status', 'DurationSeconds', 'Message'))
	$markdown.Add('')
}
else {
	$markdown.Add('_Suite manifest not found or unreadable._')
	$markdown.Add('')
}

$markdown.Add('## Failed Logons')
if ($logonFailures -and $logonFailures.Summary) {
	$logonSummaryRows = @(
		[PSCustomObject]@{ Metric = 'Lookback hours'; Value = $logonFailures.Summary.LookbackHours }
		[PSCustomObject]@{ Metric = 'Query status'; Value = $logonFailures.Summary.QueryStatus }
		[PSCustomObject]@{ Metric = 'Total events'; Value = $logonFailures.Summary.TotalEvents }
		[PSCustomObject]@{ Metric = 'Exported details'; Value = $logonFailures.Summary.TotalDetails }
		[PSCustomObject]@{ Metric = 'Query error'; Value = $logonFailures.Summary.QueryError }
	)
	Add-MarkdownLines -Target $markdown -Lines (ConvertTo-MarkdownTable -Rows $logonSummaryRows -Columns @('Metric', 'Value'))
	$markdown.Add('')

	$topAccounts = Get-TopCountRows -Items $logonFailures.Summary.ByAccount -Top 10
	$topSourceIp = Get-TopCountRows -Items $logonFailures.Summary.BySourceIp -Top 10

	$markdown.Add('### Top Failed Accounts')
	Add-MarkdownLines -Target $markdown -Lines (ConvertTo-MarkdownTable -Rows $topAccounts -Columns @('Name', 'Count'))
	$markdown.Add('')

	$markdown.Add('### Top Source Addresses')
	Add-MarkdownLines -Target $markdown -Lines (ConvertTo-MarkdownTable -Rows $topSourceIp -Columns @('Name', 'Count'))
	$markdown.Add('')
}
else {
	$markdown.Add('_No failed logon artifact found._')
	$markdown.Add('')
}

$markdown.Add('## Incident Bundle')
if ($bundleManifest -and $bundleManifest.Summary) {
	$bundleSummaryRows = @(
		[PSCustomObject]@{ Metric = 'Total artifacts'; Value = $bundleManifest.Summary.TotalArtifacts }
		[PSCustomObject]@{ Metric = 'Succeeded'; Value = $bundleManifest.Summary.Succeeded }
		[PSCustomObject]@{ Metric = 'Failed'; Value = $bundleManifest.Summary.Failed }
		[PSCustomObject]@{ Metric = 'Output directory'; Value = $bundleManifest.Summary.OutputDirectory }
	)
	Add-MarkdownLines -Target $markdown -Lines (ConvertTo-MarkdownTable -Rows $bundleSummaryRows -Columns @('Metric', 'Value'))
	$markdown.Add('')

	$bundleArtifacts = @($bundleManifest.Artifacts) | Select-Object Name, Kind, Status, ItemCount, Path, Notes
	$markdown.Add('### Bundle Artifacts')
	Add-MarkdownLines -Target $markdown -Lines (ConvertTo-MarkdownTable -Rows $bundleArtifacts -Columns @('Name', 'Kind', 'Status', 'ItemCount', 'Path'))
	$markdown.Add('')
}
else {
	$markdown.Add('_Incident bundle manifest not found or unreadable._')
	$markdown.Add('')
}

$markdown.Add('## Artifact Inventory')
$inventoryRows = foreach ($artifact in $allArtifacts) {
	$rowCount = if ($artifact.Extension -eq '.csv') {
		Get-CsvRowCount -Path $artifact.FullName
	}
	else {
		Get-JsonRowCount -Value (Get-JsonArtifact -Path $artifact.FullName)
	}

	[PSCustomObject]@{
		FileName = $artifact.FullName.Substring($InputRoot.Length).TrimStart('\')
		Type     = $artifact.Extension.TrimStart('.')
		SizeKB   = [math]::Round($artifact.Length / 1KB, 2)
		Rows     = $rowCount
	}
}

Add-MarkdownLines -Target $markdown -Lines (ConvertTo-MarkdownTable -Rows $inventoryRows -Columns @('FileName', 'Type', 'SizeKB', 'Rows'))
$markdown.Add('')

$markdown.Add('## Notes')
if ($suite -and $suite.Results) {
	$failedSteps = @($suite.Results | Where-Object Status -NE 'OK')
	if ($failedSteps.Count -gt 0) {
		$markdown.Add("The suite recorded $($failedSteps.Count) non-OK step(s).")
	}
	else {
		$markdown.Add('All recorded suite steps completed successfully.')
	}
}
else {
	$markdown.Add('The suite manifest was missing, so no execution summary was available.')
}

if (-not (Test-Path (Split-Path -Parent $OutputMarkdown))) {
	New-Item -ItemType Directory -Path (Split-Path -Parent $OutputMarkdown) -Force | Out-Null
}

$reportObject = [PSCustomObject]@{
	SchemaVersion     = '1.0'
	Tool              = 'generate-windows-security-report'
	GeneratedAt       = (Get-Date).ToUniversalTime().ToString('o')
	InputDirectory    = $InputDirectory
	Summary           = [PSCustomObject]@{
		ArtifactCount = @($allArtifacts).Count
		SuiteSteps    = if ($suite -and $suite.Summary) { $suite.Summary.TotalSteps } else { 0 }
		NonOkSteps    = if ($suite -and $suite.Results) { @($suite.Results | Where-Object Status -NE 'OK').Count } else { 0 }
	}
	ArtifactInventory = $inventoryRows
}

$markdown -join "`r`n" | Set-Content -Path $OutputMarkdown -Encoding UTF8
$reportObject | ConvertTo-Json -Depth 8 | Set-Content -Path $OutputJson -Encoding UTF8
$inventoryRows | Export-Csv -Path $OutputCsv -NoTypeInformation

Write-Host 'Superpower Shell · Windows security report generated' -ForegroundColor Cyan
Write-Host "Report: $OutputMarkdown" -ForegroundColor Gray
Write-Host "JSON summary: $OutputJson" -ForegroundColor Gray
Write-Host "CSV summary: $OutputCsv" -ForegroundColor Gray
Write-Host "Artifacts scanned: $(@($allArtifacts).Count)" -ForegroundColor Gray

$reportObject
