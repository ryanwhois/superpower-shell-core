<#
.SYNOPSIS
    Verify cloud selection, classification and native exits using synthetic executables.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$entry = Join-Path $root 'windows/cloud/cloud-inventory-suite.ps1'
$scratch = Join-Path $root ("output/tests/cloud-scope/" + [guid]::NewGuid().ToString('N'))
$bin = New-Item -ItemType Directory -Path (Join-Path $scratch 'bin') -Force
$log = Join-Path $scratch 'calls.txt'
$oldPath = $env:PATH
$oldLog = $env:SPS_CLOUD_FIXTURE_LOG
$oldCase = $env:SPS_CLOUD_FIXTURE_CASE
$pwsh = (Get-Process -Id $PID).Path
$fixture = Join-Path $scratch 'provider.ps1'
@'
param($Name)
$arguments = @($args)
"$Name $($arguments -join ' ')" | Add-Content -LiteralPath $env:SPS_CLOUD_FIXTURE_LOG
switch ($env:SPS_CLOUD_FIXTURE_CASE) {
    denied { [Console]::Error.WriteLine('AuthorizationFailed'); exit 7 }
    credentials { [Console]::Error.WriteLine('Unable to locate credentials'); exit 3 }
    failure { 'not-json'; exit 0 }
    partial { [Console]::Error.WriteLine('partial results'); '[{"id":"test","name":"n","type":"vm","location":"test"}]'; exit 1 }
}
if ($Name -eq 'aws') { '{"Reservations":[]}' } else { '[]' }
'@ | Set-Content -LiteralPath $fixture
try {
    foreach ($name in 'aws','az','gcloud') {
        if ($IsWindows) {
            "@echo off`r`n`"$pwsh`" -NoLogo -NoProfile -File `"$fixture`" $name %*" | Set-Content -LiteralPath (Join-Path $bin "$name.cmd")
        } else {
            $shim = Join-Path $bin $name
            "#!/bin/sh`nexec '$pwsh' -NoLogo -NoProfile -File '$fixture' '$name' `"`$@`"" | Set-Content -LiteralPath $shim
            & chmod +x $shim
        }
    }
    $env:PATH = $bin.FullName
    $env:SPS_CLOUD_FIXTURE_LOG = $log
    $sub = '11111111-2222-3333-4444-555555555555'
    foreach ($case in 'empty','denied','credentials','failure','partial') {
        $env:SPS_CLOUD_FIXTURE_CASE = $case
        $expected = @{empty='Empty'; denied='Denied'; credentials='MissingCredentials'; failure='Failed'; partial='Partial'}[$case]
        $dir = Join-Path $scratch $case
        $failed = $false
        try { & $entry -Provider Azure -SubscriptionId $sub -ResourceGroup fixture -OutputDirectory $dir | Out-Null }
        catch { $failed = $true }
        $receipt = Get-Content -Raw -LiteralPath (Join-Path $dir 'azure.json') | ConvertFrom-Json
        if ($receipt.Status -ne $expected -or $failed -ne ($case -ne 'empty')) { throw "$case failed: $($receipt.Status)" }
        if ($case -eq 'partial' -and $receipt.Count -ne 1) { throw 'Partial run lost returned rows.' }
        if ((Get-Content $log | Where-Object { $_ -notlike "az resource list --subscription $sub*--resource-group fixture" })) {
            throw 'An unselected CLI ran or selected scope was omitted.'
        }
    }
    $env:SPS_CLOUD_FIXTURE_CASE = 'empty'
    $dir = Join-Path $scratch 'multiple'
    & $entry -Provider AWS,GCP -AwsProfile fixture -AwsRegion eu-west-1 -Project fixture-project -OutputDirectory $dir | Out-Null
    $calls = Get-Content $log -Raw
    if ($calls -notmatch 'aws ec2 describe-instances --profile fixture --region eu-west-1' -or $calls -notmatch 'gcloud compute instances list --project fixture-project') { throw 'Provider scopes not forwarded.' }
    $manifest = Get-Content (Join-Path $dir 'inventory.json') -Raw | ConvertFrom-Json
    if ($manifest.Providers.Count -ne 2 -or $manifest.Status -ne 'Completed') { throw 'Selected scopes did not produce two receipts.' }
    $before = [IO.File]::ReadAllText($log)
    foreach ($request in @(@{Provider='AWS'}, @{Provider='Azure'}, @{Provider='GCP'}, @{})) {
        $rejected = $false
        try { & $entry @request -OutputDirectory (Join-Path $scratch 'invalid') | Out-Null } catch { $rejected = $true }
        if (-not $rejected) { throw 'Selection without required scope succeeded.' }
    }
    if ($before -cne [IO.File]::ReadAllText($log)) { throw 'Invalid scope invoked a CLI.' }
    $env:PATH = (New-Item -ItemType Directory -Path (Join-Path $scratch 'empty-bin')).FullName
    $missing = Join-Path $scratch 'missing'
    try { & $entry -Provider GCP -Project fixture-project -OutputDirectory $missing | Out-Null } catch { }
    if ((Get-Content (Join-Path $missing 'gcp.json') -Raw | ConvertFrom-Json).Status -ne 'MissingCli') { throw 'Missing CLI was reported as an empty inventory.' }
} finally {
    $env:PATH = $oldPath
    $env:SPS_CLOUD_FIXTURE_LOG = $oldLog
    $env:SPS_CLOUD_FIXTURE_CASE = $oldCase
}
Write-Host 'Scoped cloud inventory fixtures passed.'
