<#
.SYNOPSIS
    Summarize recent failed logon and security events.
.DESCRIPTION
    Queries the Security log for a bounded window of failed authentication activity
    and emits structured JSON and CSV artifacts for downstream reporting.
.PARAMETER LookbackHours
    How far back to query Security log failures.
.PARAMETER MaxEvents
    Maximum number of Security events to inspect.
.PARAMETER DetailLimit
    Maximum number of detailed events to include in the JSON and CSV outputs.
.PARAMETER OutputJson
    Path to the JSON artifact.
.PARAMETER OutputCsv
    Path to the CSV artifact.
.EXAMPLE
    .\windows\events\audit-logon-failures.ps1 -OutputJson out\logon.json -OutputCsv out\logon.csv
#>
param(
    [ValidateRange(1, 168)]
    [int]$LookbackHours = 24,

    [ValidateRange(1, 5000)]
    [int]$MaxEvents = 250,

    [ValidateRange(1, 500)]
    [int]$DetailLimit = 100,

    [string]$OutputJson = $null,

    [string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'audit-logon-failures/windows-logon-failures.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'audit-logon-failures/windows-logon-failures.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

function Get-LogonTypeName {
    param([string]$Value)

    switch ($Value) {
        '2' { 'Interactive' }
        '3' { 'Network' }
        '4' { 'Batch' }
        '5' { 'Service' }
        '7' { 'Unlock' }
        '8' { 'NetworkCleartext' }
        '9' { 'NewCredentials' }
        '10' { 'RemoteInteractive' }
        '11' { 'CachedInteractive' }
        default { if ([string]::IsNullOrWhiteSpace($Value)) { 'Unknown' } else { "LogonType_$Value" } }
    }
}

function Get-EventDataMap {
    param([System.Diagnostics.Eventing.Reader.EventRecord]$EventRecord)

    $map = @{}
    try {
        $xml = [xml]$EventRecord.ToXml()
        foreach ($node in $xml.Event.EventData.Data) {
            if ($node.Name) {
                $map[$node.Name] = [string]$node.'#text'
            }
        }
    }
    catch {
        # If the XML cannot be parsed, return an empty map and continue with best-effort fields.
    }

    return $map
}

function Get-FieldValue {
    param(
        [hashtable]$Map,
        [string[]]$Names
    )

    foreach ($name in $Names) {
        if ($Map.ContainsKey($name) -and -not [string]::IsNullOrWhiteSpace([string]$Map[$name])) {
            return [string]$Map[$name]
        }
    }

    return ''
}

function Truncate-Text {
    param(
        [string]$Text,
        [int]$MaxLength = 300
    )

    if ([string]::IsNullOrWhiteSpace($Text)) {
        return ''
    }

    $clean = ($Text -replace '\s+', ' ').Trim()
    if ($clean.Length -le $MaxLength) {
        return $clean
    }

    return $clean.Substring(0, $MaxLength - 3) + '...'
}

function Write-StructuredCsv {
    param(
        [object[]]$Rows,
        [string[]]$Columns,
        [string]$Path
    )

    if ($Rows.Count -gt 0) {
        $Rows | Select-Object $Columns | Export-Csv -Path $Path -NoTypeInformation
        return
    }

    Set-Content -Path $Path -Value ($Columns -join ',') -Encoding UTF8
}

$eventIds = @(4625, 4771, 4776)
$startTime = (Get-Date).AddHours(-$LookbackHours)
$sourceEvents = @()
$queryStatus = 'OK'
$queryError = ''

try {
    $sourceEvents = Get-WinEvent -FilterHashtable @{
        LogName = 'Security'
        Id = $eventIds
        StartTime = $startTime
    } -MaxEvents $MaxEvents -ErrorAction Stop | Sort-Object TimeCreated -Descending
}
catch {
    $queryStatus = 'Unavailable'
    $queryError = $_.Exception.Message
    Write-Warning "Security log query failed: $queryError"
}

$detailedEvents = foreach ($event in $sourceEvents | Select-Object -First $DetailLimit) {
    $dataMap = Get-EventDataMap -EventRecord $event
    $logonType = Get-FieldValue -Map $dataMap -Names @('LogonType')
    $account = Get-FieldValue -Map $dataMap -Names @('TargetUserName', 'AccountName', 'SubjectUserName', 'FailureAccountName')
    $domain = Get-FieldValue -Map $dataMap -Names @('TargetDomainName', 'AccountDomain', 'SubjectDomainName')
    $sourceIp = Get-FieldValue -Map $dataMap -Names @('IpAddress', 'SourceNetworkAddress', 'ClientAddress')
    $workstation = Get-FieldValue -Map $dataMap -Names @('WorkstationName', 'Workstation', 'ClientName')
    $status = Get-FieldValue -Map $dataMap -Names @('Status', 'FailureCode')
    $subStatus = Get-FieldValue -Map $dataMap -Names @('SubStatus', 'FailureReason')
    $failureReason = Get-FieldValue -Map $dataMap -Names @('FailureReason')
    $processName = Get-FieldValue -Map $dataMap -Names @('ProcessName', 'LogonProcessName', 'AuthenticationPackageName')

    [PSCustomObject]@{
        TimeCreated = $event.TimeCreated.ToUniversalTime().ToString('o')
        EventId = $event.Id
        ProviderName = $event.ProviderName
        AccountName = $account
        DomainName = $domain
        SourceIp = $sourceIp
        WorkstationName = $workstation
        LogonType = $logonType
        LogonTypeName = Get-LogonTypeName -Value $logonType
        Status = $status
        SubStatus = $subStatus
        FailureReason = $failureReason
        ProcessName = $processName
        Message = Truncate-Text -Text $event.Message -MaxLength 300
    }
}

$summaryEvents = @($detailedEvents)
$summary = [PSCustomObject]@{
    LookbackHours = $LookbackHours
    MaxEvents = $MaxEvents
    DetailLimit = $DetailLimit
    QueryStatus = $queryStatus
    QueryError = $queryError
    TotalEvents = @($sourceEvents).Count
    TotalDetails = $summaryEvents.Count
    ByEventId = @(
        $sourceEvents |
            Group-Object -Property Id |
                Sort-Object Count -Descending |
                    Select-Object -First 10 |
                        ForEach-Object { [PSCustomObject]@{ Name = [string]$_.Name; Count = $_.Count } }
    )
    ByAccount = @(
        $summaryEvents |
            Group-Object -Property AccountName |
                Sort-Object Count -Descending |
                    Select-Object -First 10 |
                        ForEach-Object { [PSCustomObject]@{ Name = if ($_.Name) { [string]$_.Name } else { '<unknown>' }; Count = $_.Count } }
    )
    BySourceIp = @(
        $summaryEvents |
            Group-Object -Property SourceIp |
                Sort-Object Count -Descending |
                    Select-Object -First 10 |
                        ForEach-Object { [PSCustomObject]@{ Name = if ($_.Name) { [string]$_.Name } else { '<unknown>' }; Count = $_.Count } }
    )
    ByLogonType = @(
        $summaryEvents |
            Group-Object -Property LogonTypeName |
                Sort-Object Count -Descending |
                    Select-Object -First 10 |
                        ForEach-Object { [PSCustomObject]@{ Name = [string]$_.Name; Count = $_.Count } }
    )
}

$result = [PSCustomObject]@{
    SchemaVersion = '1.0'
    Tool = 'audit-logon-failures'
    GeneratedAt = (Get-Date).ToUniversalTime().ToString('o')
    ComputerName = $env:COMPUTERNAME
    Query = [PSCustomObject]@{
        LogName = 'Security'
        EventIds = $eventIds
        LookbackHours = $LookbackHours
        MaxEvents = $MaxEvents
        DetailLimit = $DetailLimit
    }
    Summary = $summary
    Events = $summaryEvents
}

$result | ConvertTo-Json -Depth 6 | Set-Content -Path $OutputJson -Encoding UTF8
Write-StructuredCsv -Rows $summaryEvents -Columns @(
    'TimeCreated',
    'EventId',
    'ProviderName',
    'AccountName',
    'DomainName',
    'SourceIp',
    'WorkstationName',
    'LogonType',
    'LogonTypeName',
    'Status',
    'SubStatus',
    'FailureReason',
    'ProcessName',
    'Message'
) -Path $OutputCsv

Write-Host 'Superpower Shell · Windows logon-failure audit' -ForegroundColor Cyan
Write-Host "Computer: $env:COMPUTERNAME" -ForegroundColor Gray
Write-Host "Lookback: last $LookbackHours hour(s)" -ForegroundColor Gray
Write-Host "Events inspected: $(@($sourceEvents).Count)" -ForegroundColor Gray
Write-Host "Events exported: $($summaryEvents.Count)" -ForegroundColor Gray

if ($summary.ByAccount.Count -gt 0) {
    Write-Host ''
    Write-Host 'Top failed accounts:' -ForegroundColor Yellow
    $summary.ByAccount | Format-Table -AutoSize
}

if ($summary.BySourceIp.Count -gt 0) {
    Write-Host ''
    Write-Host 'Top source addresses:' -ForegroundColor Yellow
    $summary.BySourceIp | Format-Table -AutoSize
}

if ($queryStatus -ne 'OK') {
    Write-Host ''
    Write-Host "Query status: $queryStatus" -ForegroundColor Yellow
    if ($queryError) {
        Write-Host $queryError -ForegroundColor DarkYellow
    }
}

$result
