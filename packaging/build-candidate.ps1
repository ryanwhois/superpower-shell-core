<#
.SYNOPSIS
    Build and verify unsigned SPS package candidates from one committed source revision.
.DESCRIPTION
    Exports Git's tracked source, runs the existing product builders from that isolated
    tree, checks archive payloads and checksums, and records the commit and results.
    Each attempt has its own output directory. No signing material is requested.
#>
[CmdletBinding()]
param(
    [string]$Revision = 'HEAD',
    [ValidateSet('Cli','Standalone','Portable','Linux')]
    [string[]]$Product = @('Cli','Standalone','Portable','Linux'),
    [string]$OutputDirectory,
    [string]$PowerShellArchivePath,
    [string]$LinuxDistribution
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repository = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
if (!$OutputDirectory) { $OutputDirectory = Join-Path $repository 'output/candidates' }
if ($PowerShellArchivePath) { $PowerShellArchivePath = (Resolve-Path -LiteralPath $PowerShellArchivePath).Path }
$commit = git -C $repository rev-parse --verify --end-of-options "$Revision^{commit}"
if ($LASTEXITCODE -or $commit -notmatch '^[a-f0-9]{40,64}$') { throw 'Could not resolve the candidate revision.' }
$attempt = [guid]::NewGuid().ToString('N')
$resultRoot = [IO.Directory]::CreateDirectory((Join-Path $OutputDirectory "$commit/$attempt")).FullName
$scratch = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) "sps-candidate-$attempt")).FullName
$source = [IO.Directory]::CreateDirectory((Join-Path $scratch 'source')).FullName
$sourceTar = Join-Path $scratch 'source.tar'
$receipts = [Collections.Generic.List[object]]::new()

function Invoke-CandidateProcess([string]$Command, [string[]]$Arguments) {
    & $Command @Arguments | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "$Command exited with code $LASTEXITCODE." }
}

function Get-CandidateZipFiles([string]$Path) {
    $archive = [IO.Compression.ZipFile]::OpenRead($Path)
    try { foreach ($entry in $archive.Entries) { if ($entry.Name) { $entry.FullName.Replace('\','/') } } }
    finally { $archive.Dispose() }
}

function Test-CandidateInventory([string]$Kind, [string[]]$Entries, [string[]]$Tracked, [string]$Artifact) {
    $actual = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($entry in $Entries) {
        $path = $entry -replace '^\./',''
        if (!$path -or $path.EndsWith('/')) { continue }
        if ($path -match '(^/|\\|(^|/)\.\.(/|$)|(^|/)(purple|_restricted_red|\.git|\.env|node_modules)(/|$))' -or
            !$actual.Add($path)) { throw "Unexpected or duplicate archive path: $path" }
    }
    $expected = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($path in $Tracked) {
        $shared = $path.StartsWith('script-style/')
        $notices = $path -in @('LICENSE','VERSION','THIRD-PARTY-NOTICES.md')
        $windowsPayload = $path -match '^windows/(?!ui/|purple/|_restricted_red/|cli/(?:build-windows-standalone-tools\.ps1$|standalone-launcher/))'
        $guides = $path -match '^docs/[^/]+\.md$' -or $path -in @('README.md','INSTALLATION.md','CHANGELOG.md')
        $include = switch ($Kind) {
            'Cli' { $shared -or $notices -or $guides -or ($windowsPayload -and $path -ne 'windows/cli/build-windows-cli-package.ps1') }
            'Linux' { $shared -or $notices -or $guides -or $path -eq 'windows/cli/install-toolkit.ps1' -or $path -match '^linux/(?!purple/|_restricted_red/|build-linux-package\.sh$)' }
            'Portable' { $shared -or $notices -or $windowsPayload }
            'Standalone' { $shared -or $notices }
        }
        if ($include) { $null = $expected.Add($path) }
    }
    if ($Kind -ne 'Standalone') { $null = $expected.Add('.sps-core-distribution') }
    foreach ($path in $expected) {
        if (!$actual.Contains($path)) { throw "$Kind archive is missing $path" }
    }
    if ($Kind -ne 'Linux') {
        $archive = [IO.Compression.ZipFile]::OpenRead($Artifact)
        $hasher = [Security.Cryptography.SHA256]::Create()
        try {
            foreach ($path in $expected) {
                if ($path -eq '.sps-core-distribution') { continue }
                $inputStream = $archive.GetEntry($path).Open()
                try { $actualHash = [BitConverter]::ToString($hasher.ComputeHash($inputStream)).Replace('-','') }
                finally { $inputStream.Dispose() }
                $sourceHash = (Get-FileHash -LiteralPath (Join-Path $source $path)).Hash
                if ($actualHash -ne $sourceHash) { throw "$Kind archive differs from the committed bytes of $path" }
            }
        }
        finally { $archive.Dispose(); $hasher.Dispose() }
    }
    if ($Kind -in @('Cli','Linux')) {
        foreach ($path in $actual) { if (!$expected.Contains($path)) { throw "$Kind archive contains unexpected file $path" } }
    }
    if ($Kind -eq 'Portable') {
        foreach ($path in $actual) {
            if ($path -match '^(windows|script-style)/' -and !$expected.Contains($path)) { throw "Unexpected portable backend file $path" }
        }
        foreach ($asset in @('Assets/Sps.ico','Assets/Square44x44Logo.png')) {
            if (!$actual.Contains($asset)) { throw "Portable UI asset is missing: $asset" }
        }
        if (!$actual.Contains('SuperpowerShell.UI.exe')) { throw 'Portable UI executable is missing.' }
    }
}

try {
    Invoke-CandidateProcess 'git' @('-C',$repository,'archive','--format=tar',"-o",$sourceTar,$commit)
    Invoke-CandidateProcess 'tar' @('-xf',$sourceTar,'-C',$source)
    $tracked = @(git -C $repository -c core.quotepath=false ls-tree -r --name-only $commit)
    if ($LASTEXITCODE) { throw 'Could not read the committed file inventory.' }
    $version = (Get-Content -LiteralPath (Join-Path $source 'VERSION') -Raw).Trim()
    foreach ($kind in ($Product | Select-Object -Unique)) {
        $entry = [ordered]@{ product = $kind; status = 'failed'; artifact = $null; sha256 = $null; error = $null }
        try {
            switch ($kind) {
                'Cli' {
                    $name = "superpower-shell-cli-$version-windows-x64.zip"
                    Invoke-CandidateProcess 'pwsh' @('-NoProfile','-File',"$source/windows/cli/build-windows-cli-package.ps1",'-OutputDirectory',$resultRoot)
                }
                'Standalone' {
                    $name = "superpower-shell-tools-$version-windows-x64.zip"
                    $parameters = @('-NoProfile','-File',"$source/windows/cli/build-windows-standalone-tools.ps1",'-OutputDirectory',$resultRoot)
                    if ($PowerShellArchivePath) { $parameters += @('-PowerShellArchivePath',$PowerShellArchivePath) }
                    Invoke-CandidateProcess 'pwsh' $parameters
                    Invoke-CandidateProcess 'pwsh' @('-NoProfile','-File',"$source/tests/test-standalone-tools.ps1",'-PackagePath',(Join-Path $resultRoot $name))
                }
                'Portable' {
                    $name = "superpower-shell-ui-$version-windows-x64-portable.zip"
                    Invoke-CandidateProcess 'pwsh' @('-NoProfile','-File',"$source/windows/ui/winui3/build-winui3.ps1",'-Publish','-Zip')
                    foreach ($file in @($name, "$name.sha256")) {
                        Copy-Item -LiteralPath (Join-Path $source "windows/ui/winui3/artifacts/$file") -Destination $resultRoot
                    }
                }
                'Linux' {
                    $name = "superpower-shell-$version-linux.tar.gz"
                    if ($IsWindows) {
                        $wslFlags = if ($LinuxDistribution) { @('-d',$LinuxDistribution) } else { @() }
                        $archiveArg = (& wsl.exe @wslFlags --exec wslpath -a $sourceTar).Trim()
                        if ($LASTEXITCODE) { throw 'WSL could not map the source archive path.' }
                        $outputArg = (& wsl.exe @wslFlags --exec wslpath -a $resultRoot).Trim()
                        if ($LASTEXITCODE) { throw 'WSL could not map the candidate output directory.' }
                        $helper = (& wsl.exe @wslFlags --exec wslpath -a "$source/packaging/build-linux-snapshot.sh").Trim()
                        if ($LASTEXITCODE) { throw 'WSL could not map the Linux builder path.' }
                        Invoke-CandidateProcess 'wsl.exe' (@($wslFlags | Where-Object { $_ }) + @('--exec','bash',$helper,$archiveArg,$outputArg))
                    }
                    else { Invoke-CandidateProcess 'bash' @("$source/packaging/build-linux-snapshot.sh",$sourceTar,$resultRoot) }
                }
            }
            $artifact = Join-Path $resultRoot $name
            $hash = (Get-FileHash -LiteralPath $artifact -Algorithm SHA256).Hash.ToLowerInvariant()
            $checksum = (Get-Content -LiteralPath "$artifact.sha256" -Raw).Trim()
            if ($checksum -cne "$hash  $name") { throw "Checksum verification failed for $name" }
            $entries = if ($kind -eq 'Linux') {
                tar -tzf $artifact
                if ($LASTEXITCODE) { throw 'Could not list Linux archive.' }
            }
            else { Get-CandidateZipFiles $artifact }
            Test-CandidateInventory $kind $entries $tracked $artifact
            $entry.artifact = $name
            $entry.sha256 = $hash
            $entry.status = 'verified'
        }
        catch { $entry.error = $_.Exception.Message; Write-Warning "$kind candidate failed: $($entry.error)" }
        $receipts.Add($entry)
        [ordered]@{ schemaVersion = 1; commit = $commit; version = $version; releaseReady = $false; products = $receipts } |
            ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $resultRoot 'candidate.json') -Encoding utf8
    }
    Write-Output $resultRoot
    if (@($receipts | Where-Object status -ne 'verified').Count) { throw "Candidate verification failed. See $resultRoot/candidate.json" }
}
finally {
    if ([IO.Path]::GetDirectoryName($scratch) -eq [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetTempPath()) -and
        [IO.Path]::GetFileName($scratch) -eq "sps-candidate-$attempt") { [IO.Directory]::Delete($scratch,$true) }
}
