<#
.SYNOPSIS
    Check baseline findings against inert Windows provider fixtures.
#>
$ErrorActionPreference = 'Stop'
$root = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString()))
$json = Join-Path $root 'baseline.json'
$csv = Join-Path $root 'baseline.csv'
$original = $env:COMPUTERNAME
function Get-NetFirewallProfile {
    param($PolicyStore)
    if ($PolicyStore -ne 'ActiveStore') { throw 'Wrong firewall store' }
    [pscustomobject]@{ Name='Private'; Enabled='False'; DefaultInboundAction='Block'; DefaultOutboundAction='Allow' }
}
function Get-NetTCPConnection { param($State) }
function Get-Service { param($Name) [pscustomobject]@{Status='Stopped'; StartType='Manual'} }
function Get-MpComputerStatus {
    if ($case -eq 'Denied') { throw 'Access denied' }
    [pscustomobject]@{ AMRunningMode=$case; AntivirusEnabled=$true; RealTimeProtectionEnabled=$false }
}
try {
    foreach ($case in 'Normal','Passive','Denied') {
        $env:COMPUTERNAME = if ($case -ne 'Denied') { 'Fixture' }
        & "$PSScriptRoot/../windows/system/system-security-baseline.ps1" -OutputJson $json -OutputCsv $csv
        $report = Get-Content $json -Raw | ConvertFrom-Json
        $expected = @{
            ComputerName = if ($case -eq 'Denied') { 'ERROR' } else { 'OK' }
            OSVersion = 'INFO'
            PowerShellVersion = 'INFO'
            WinRM = 'INFO'
            EventLog = 'WARNING'
            Private = 'WARNING'
            Protection = switch ($case) { Normal {'WARNING'} Passive {'INFO'} Denied {'SKIPPED'} }
        }
        foreach ($rows in @($report.Findings, (Import-Csv $csv))) {
            foreach ($item in $expected.Keys) {
                $row = @($rows | Where-Object Item -EQ $item)
                if ($row.Count -ne 1 -or $row[0].Status -ne $expected[$item]) { throw "Unexpected $item finding for $case" }
            }
        }
    }
}
finally {
    $env:COMPUTERNAME = $original
    Remove-Item -LiteralPath $root.FullName -Recurse -Force
}
