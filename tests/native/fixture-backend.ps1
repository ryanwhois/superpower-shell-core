# Backend for the native application fixture. List/status use the real public catalog.
$ErrorActionPreference = 'Stop'
if ($env:SPS_NATIVE_FIXTURE_SCENARIO -eq 'Extension' -and $args[0] -eq 'list') {
    $catalog = & (Join-Path $env:SPS_TOOLKIT_ROOT 'windows/cli/sps.ps1') @args | Out-String | ConvertFrom-Json
    ConvertTo-Json -InputObject @($catalog | Where-Object Name -eq 'assert-task-baseline') -Depth 10
    return
}
if ($args[0] -in @('list','status')) {
    & (Join-Path $env:SPS_TOOLKIT_ROOT 'windows/cli/sps.ps1') @args
    exit $LASTEXITCODE
}
if ($args[0] -notin @('run-windows-quick-triage','tasks/run-windows-quick-triage')) { throw 'Unexpected fixture command.' }
$pathIndex = [array]::IndexOf($args, '-OutputDirectory')
if ($pathIndex -lt 0 -or 'InvestigateThisPC' -notin $args) { throw 'Missing guided investigation arguments.' }
$folder = [IO.Path]::GetFullPath($args[$pathIndex + 1])
$expected = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'SuperpowerShell/investigations'
if ((Split-Path -Parent $folder) -ne $expected -or (Split-Path -Leaf $folder) -notmatch '^[0-9a-f]{32}$' -or (Test-Path -LiteralPath $folder)) {
    throw 'Expected a fresh guided investigation directory.'
}
[void][IO.Directory]::CreateDirectory($folder)
$marker = Join-Path $folder '.fixture-id'
Set-Content -LiteralPath $marker -Value $env:SPS_NATIVE_FIXTURE_ID
Set-Content -LiteralPath (Join-Path $env:SPS_NATIVE_FIXTURE_DIR 'last-run.txt') -Value $folder
$manifest = @{
    Profile='InvestigateThisPC'; SchemaVersion='1.0'; RunId=[guid]::NewGuid().ToString()
    Status='Running'; StartedAt=[datetimeoffset]::UtcNow.ToString('o')
    Steps=@(@{Script='synthetic local collector'; Status='Running'; Message='Fixture collection'
        Artifacts=@('fixture.json'); ExpectedArtifacts=@('fixture.json')})
}
Set-Content -LiteralPath (Join-Path $folder 'fixture.json') -Value '{"message":"Synthetic evidence for native UI verification"}'
$manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $folder 'investigation.json')
[Console]::WriteLine('Synthetic collection in progress')
[Console]::Out.Flush()
if ($env:SPS_NATIVE_FIXTURE_SCENARIO -eq 'Cancelled') { Start-Sleep -Seconds 30 }
else { Start-Sleep -Seconds 1 }
$manifest.Steps[0].Status='Completed'
$manifest.Status='Completed'
$manifest.EndedAt=[datetimeoffset]::UtcNow.ToString('o')
if ($env:SPS_NATIVE_FIXTURE_SCENARIO -eq 'Unavailable') {
    $manifest.Status='Partial'
    $manifest.Steps += @{Script='synthetic optional provider'; Status='Denied'; Message='fixture provider unavailable'; Artifacts=@(); ExpectedArtifacts=@()}
}
$manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $folder 'investigation.json')
if ($manifest.Status -eq 'Partial') { exit 1 }
