<#
.SYNOPSIS
    Check that a CLI candidate reflects the committed source and excludes untracked files.
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repository = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$scratch = [IO.Directory]::CreateTempSubdirectory('sps-candidate-test-').FullName
try {
    $fixture = Join-Path $scratch 'source'
    $null = [IO.Directory]::CreateDirectory($fixture)
    foreach ($path in @('windows/cli','windows/cli/standalone-launcher','windows/cli/SuperpowerShell','windows/utils','script-style','packaging','docs','tests')) {
        $null = [IO.Directory]::CreateDirectory((Join-Path $fixture $path))
    }
    foreach ($path in @('packaging/build-candidate.ps1','windows/cli/build-windows-cli-package.ps1','windows/cli/SuperpowerShell/SuperpowerShell.psd1',
        'VERSION','LICENSE','THIRD-PARTY-NOTICES.md','README.md','INSTALLATION.md','CHANGELOG.md')) {
        Copy-Item -LiteralPath (Join-Path $repository $path) -Destination (Join-Path $fixture $path)
    }
    Set-Content -LiteralPath (Join-Path $fixture 'script-style/tool-runtime.ps1') -Value 'function Initialize-SpsTool { param($ScriptPath) }'
    foreach ($path in @('windows/utils/example.ps1','docs/guide.md','windows/cli/build-windows-standalone-tools.ps1','windows/cli/standalone-launcher/source.txt')) {
        Set-Content -LiteralPath (Join-Path $fixture $path) -Value 'committed fixture'
    }
    git -C $fixture init -q
    if ($LASTEXITCODE) { throw 'Fixture git init failed.' }
    git -C $fixture -c core.autocrlf=false add -- .
    if ($LASTEXITCODE) { throw 'Fixture git add failed.' }
    git -C $fixture -c user.name=Fixture -c user.email=fixture@example.invalid -c commit.gpgsign=false -c core.hooksPath=NUL commit -qm fixture
    if ($LASTEXITCODE) { throw 'Fixture git commit failed.' }
    Set-Content (Join-Path $fixture 'windows/utils/example.ps1') 'uncommitted edit'
    Set-Content (Join-Path $fixture 'windows/utils/private-notes.txt') 'untracked sentinel'
    $output = Join-Path $scratch 'output'
    $run = & (Join-Path $fixture 'packaging/build-candidate.ps1') -Product Cli -OutputDirectory $output
    $receipt = Get-Content -LiteralPath (Join-Path $run 'candidate.json') -Raw | ConvertFrom-Json
    if ($receipt.commit -ne (git -C $fixture rev-parse HEAD) -or $receipt.products[0].status -ne 'verified' -or $receipt.releaseReady) { throw 'Incorrect candidate provenance.' }
    $zip = [IO.Compression.ZipFile]::OpenRead((Join-Path $run $receipt.products[0].artifact))
    try {
        if ($zip.GetEntry('windows/utils/private-notes.txt')) { throw 'Untracked data entered the package.' }
        $reader = [IO.StreamReader]::new($zip.GetEntry('windows/utils/example.ps1').Open())
        try { if ($reader.ReadToEnd().Trim() -ne 'committed fixture') { throw 'Staged bytes differed from the selected commit.' } }
        finally { $reader.Dispose() }
    }
    finally { $zip.Dispose() }
    Write-Output 'Committed snapshot, archive inventory, checksum, source bytes and untracked-file isolation passed.'
}
finally {
    if ([IO.Path]::GetDirectoryName($scratch) -eq [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetTempPath()) -and
        [IO.Path]::GetFileName($scratch).StartsWith('sps-candidate-test-')) { Remove-Item -LiteralPath $scratch -Recurse -Force }
}
