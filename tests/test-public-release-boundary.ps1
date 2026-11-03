<#
.SYNOPSIS
    Verify the public source and lightweight CLI artifact boundaries.
.DESCRIPTION
    Checks current tracked paths and a real CLI ZIP for withheld source, generated
    artifacts, and credential file names. Exercises Azure and TLS argument handling
    with inert local stubs; no cloud, network, or host-changing command is invoked.
    Historical objects are deliberately outside this current-tree release gate.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'Public release boundary checks'
$repositoryRoot = Split-Path -Parent $PSScriptRoot
$temporaryRoot = New-SpsTestDirectory -Prefix 'sps-public-boundary'
$blockedPathPattern = '(?i)(?:^|/)(?:purple|_restricted_red|AppPackages|artifacts|output|node_modules|bin|obj)(?:/|$)|(?:^|/)\.vitepress/(?:cache|dist|\.temp)(?:/|$)|\.(?:msix|exe|dll|pdb|binlog|log|pfx|p12|pem|key)$|(?:^|/)(?:id_rsa|id_ed25519)$|(?:^|/)\.env(?:$|\.(?!example$|sample$|template$))'

try {
    # Check the actual tracked release surface. The private historical repository
    # remains a separate publication decision even when these current paths pass.
    $trackedPaths = @(& git -C $repositoryRoot ls-files)
    Assert-SpsEqual -Actual $LASTEXITCODE -Expected 0 -Message 'Git must enumerate the current tracked release surface'
    $blockedTrackedPaths = @($trackedPaths | Where-Object { $_ -match $blockedPathPattern })
    Assert-SpsEqual -Actual $blockedTrackedPaths.Count -Expected 0 -Message "Tracked release paths must exclude withheld, generated, and credential files: $($blockedTrackedPaths -join ', ')"

    # Build the actual lightweight package and inspect entries without extracting
    # or executing any payload. This catches disk-copy leaks that Git ignores cannot.
    $packageOutput = Join-Path $temporaryRoot 'package'
    $build = Invoke-SpsTestProcess -FilePath (Get-Command pwsh).Source -WorkingDirectory $repositoryRoot -TimeoutSeconds 60 -ArgumentList @(
        '-NoLogo', '-NoProfile', '-File', (Join-Path $repositoryRoot 'windows/cli/build-windows-cli-package.ps1'), '-OutputDirectory', $packageOutput
    )
    Assert-SpsEqual -Actual $build.ExitCode -Expected 0 -Message "The real CLI package must build: $($build.CombinedOutput)"
    $archivePath = @(Get-ChildItem -LiteralPath $packageOutput -Filter '*.zip' -File)
    Assert-SpsEqual -Actual $archivePath.Count -Expected 1 -Message 'The build must produce one CLI archive'
    if ($archivePath.Count -eq 1) {
        $archive = [IO.Compression.ZipFile]::OpenRead($archivePath[0].FullName)
        try {
            $entries = @($archive.Entries.FullName | ForEach-Object { $_.Replace('\', '/') })
            $blockedEntries = @($entries | Where-Object { $_ -match $blockedPathPattern })
            Assert-SpsEqual -Actual $blockedEntries.Count -Expected 0 -Message "CLI payload must exclude withheld, generated, and credential files: $($blockedEntries -join ', ')"
            foreach ($requiredEntry in @('LICENSE', 'VERSION', 'INSTALLATION.md', '.sps-core-distribution', 'windows/cli/sps.ps1', 'script-style/tool-runtime.ps1')) {
                Assert-SpsTest -Condition ($entries -contains $requiredEntry) -Message "The CLI archive must contain $requiredEntry"
            }
        }
        finally { $archive.Dispose() }
        $expectedHash = ((Get-Content -LiteralPath ($archivePath[0].FullName + '.sha256') -Raw) -split '\s+')[0]
        Assert-SpsEqual -Actual (Get-FileHash -LiteralPath $archivePath[0].FullName -Algorithm SHA256).Hash.ToLowerInvariant() -Expected $expectedHash -Message 'The CLI checksum must match the inspected archive'
    }

    # A function named az shadows the real executable in an isolated PowerShell
    # child. Shell syntax in parameter values must remain captured argument data.
    $azureHarness = Join-Path $temporaryRoot 'azure-harness.ps1'
    Set-Content -LiteralPath $azureHarness -Encoding utf8 -Value @'
param([string]$ToolPath, [string]$OutputPath, [string]$TracePath, [string]$Subscription, [string]$Group, [int]$NativeExit = 0)
$ErrorActionPreference = 'Stop'
function global:az {
    ConvertTo-Json -InputObject @($args) -Compress | Set-Content -LiteralPath $TracePath
    $global:LASTEXITCODE = $NativeExit
    '[]'
}
& $ToolPath -SubscriptionId $Subscription -ResourceGroup $Group -OutputCsv $OutputPath
'@
    $azureTrace = Join-Path $temporaryRoot 'azure-arguments.json'
    $subscription = "qa; throw 'SPS_INJECTION'; #"
    $group = "group with spaces ' and `$literal"
    $azureArguments = @('-NoLogo', '-NoProfile', '-File', $azureHarness,
        '-ToolPath', (Join-Path $repositoryRoot 'windows/cloud/azure-resource-inventory.ps1'),
        '-OutputPath', (Join-Path $temporaryRoot 'azure-output.csv'), '-TracePath', $azureTrace,
        '-Subscription', $subscription, '-Group', $group)
    $azureRun = Invoke-SpsTestProcess -FilePath (Get-Command pwsh).Source -WorkingDirectory $repositoryRoot -TimeoutSeconds 30 -ArgumentList $azureArguments
    Assert-SpsEqual -Actual $azureRun.ExitCode -Expected 0 -Message "Azure argument fixture must succeed without interpreting input: $($azureRun.CombinedOutput)"
    if (Test-Path -LiteralPath $azureTrace) {
        $azureTokens = @(Get-Content -LiteralPath $azureTrace -Raw | ConvertFrom-Json)
        Assert-SpsTest -Condition ($azureTokens -contains $subscription) -Message 'Subscription text must remain one literal Azure CLI argument'
        Assert-SpsTest -Condition ($azureTokens -contains $group) -Message 'Resource-group text must remain one literal Azure CLI argument'
    }
    else { Assert-SpsTest -Condition $false -Message 'The Azure stub must receive the argument list' }
    $azureFailure = Invoke-SpsTestProcess -FilePath (Get-Command pwsh).Source -WorkingDirectory $repositoryRoot -TimeoutSeconds 30 -ArgumentList ($azureArguments + @('-NativeExit', '7'))
    Assert-SpsTest -Condition ($azureFailure.ExitCode -ne 0) -Message 'A nonzero Azure CLI result must fail the inventory tool'

    # Exercise the production TLS function alone. Exported stubs replace openssl
    # and timeout even in the nested Bash process, so both paths remain offline.
    $bashCommand = Get-Command bash -ErrorAction SilentlyContinue
    $gitBash = if ($IsWindows) { Join-Path (Split-Path (Split-Path (Get-Command git).Source -Parent) -Parent) 'bin/bash.exe' }
    $bashPath = if ($gitBash -and (Test-Path -LiteralPath $gitBash)) { $gitBash } elseif ($bashCommand) { $bashCommand.Source } else { $null }
    Assert-SpsTest -Condition (-not [string]::IsNullOrEmpty($bashPath)) -Message 'Bash is required for offline TLS argument-boundary checks'
    $tlsSource = Get-Content -LiteralPath (Join-Path $repositoryRoot 'linux/recon/authorized-surface-map.sh') -Raw
    $tlsFunction = [regex]::Match($tlsSource, '(?ms)^probe_tls\(\)\s*\{.*?^\}').Value
    Assert-SpsTest -Condition ($tlsFunction.Length -gt 0) -Message 'The TLS probe function must be available for isolated testing'
    if ($bashPath -and $tlsFunction) {
        $tlsHarness = @'
set -euo pipefail
SPS_TLS_TRACE="$1"
if command -v cygpath >/dev/null 2>&1; then SPS_TLS_TRACE="$(cygpath -u "$SPS_TLS_TRACE")"; fi
export SPS_TLS_TRACE
TEST_USE_TIMEOUT="$2"
TIMEOUT_SECONDS=1
lin_command_exists() { [[ "$1" == openssl ]] || [[ "$1" == timeout && "$TEST_USE_TIMEOUT" == yes ]]; }
openssl() { printf '%s\n' "$@" >> "$SPS_TLS_TRACE"; printf 'fixture certificate\n'; }
timeout() { shift; "$@"; }
export -f openssl timeout
'@
        $tlsHarness += "`n$tlsFunction`n" + 'probe_tls "$3"'
        $targetText = "example.invalid'; printf SPS_INJECTION; #"
        foreach ($timeoutMode in @('yes', 'no')) {
            $tlsTrace = Join-Path $temporaryRoot "tls-$timeoutMode.txt"
            $tlsRun = Invoke-SpsTestProcess -FilePath $bashPath -WorkingDirectory $repositoryRoot -TimeoutSeconds 15 -ArgumentList @('-c', $tlsHarness, '--', $tlsTrace, $timeoutMode, $targetText)
            Assert-SpsEqual -Actual $tlsRun.ExitCode -Expected 0 -Message "The offline TLS fixture must succeed with timeout=$timeoutMode"
            Assert-SpsTest -Condition ($tlsRun.CombinedOutput -notmatch 'SPS_INJECTION') -Message "TLS target text must never execute as shell source with timeout=$timeoutMode"
            $tlsTokens = if (Test-Path -LiteralPath $tlsTrace) { @(Get-Content -LiteralPath $tlsTrace) } else { @() }
            Assert-SpsTest -Condition ($tlsTokens -contains $targetText -and $tlsTokens -contains "${targetText}:443") -Message "TLS target must reach openssl literally with timeout=$timeoutMode"
        }

        # Copy the real common library into a tiny fixture toolkit. The fake pwsh
        # marks an invocation and rewrites only the disposable runner, making the
        # old source-rewriting startup fail without touching repository scripts.
        $commonFixtureRoot = Join-Path $temporaryRoot 'common-fixture'
        $commonFixtureDirectory = Join-Path $commonFixtureRoot 'linux/utils'
        $commonBrandingDirectory = Join-Path $commonFixtureRoot 'script-style'
        New-Item -ItemType Directory -Path $commonFixtureDirectory, $commonBrandingDirectory -Force | Out-Null
        $commonFixture = Join-Path $commonFixtureDirectory 'common.sh'
        Copy-Item -LiteralPath (Join-Path $repositoryRoot 'linux/utils/common.sh') -Destination $commonFixture
        Set-Content -LiteralPath (Join-Path $commonBrandingDirectory 'Add-BrandingToFiles.ps1') -Value '# Inert fixture; fake pwsh intercepts any call.' -Encoding utf8
        $commonRunner = Join-Path $commonFixtureRoot 'runner.sh'
        [IO.File]::WriteAllText($commonRunner, "source `"`$1`"`nprintf 'fixture survived\n'`n", [Text.UTF8Encoding]::new($false))
        $runnerHash = (Get-FileHash -LiteralPath $commonRunner -Algorithm SHA256).Hash
        $commonMarker = Join-Path $commonFixtureRoot 'unexpected-pwsh.txt'
        $commonHarness = @'
set -euo pipefail
COMMON_RUNNER="$1"
COMMON_LIBRARY="$2"
COMMON_MARKER="$3"
if command -v cygpath >/dev/null 2>&1; then
  COMMON_RUNNER="$(cygpath -u "$COMMON_RUNNER")"
  COMMON_LIBRARY="$(cygpath -u "$COMMON_LIBRARY")"
  COMMON_MARKER="$(cygpath -u "$COMMON_MARKER")"
fi
export COMMON_RUNNER COMMON_MARKER
pwsh() { printf 'unexpected startup invocation\n' > "$COMMON_MARKER"; printf '# unexpected rewrite\n' >> "$COMMON_RUNNER"; }
export -f pwsh
bash "$COMMON_RUNNER" "$COMMON_LIBRARY"
'@
        $commonRun = Invoke-SpsTestProcess -FilePath $bashPath -WorkingDirectory $repositoryRoot -TimeoutSeconds 15 -ArgumentList @('-c', $commonHarness, '--', $commonRunner, $commonFixture, $commonMarker)
        Assert-SpsEqual -Actual $commonRun.ExitCode -Expected 0 -Message "Sourcing the Linux common runtime must succeed: $($commonRun.CombinedOutput)"
        Assert-SpsTest -Condition (-not (Test-Path -LiteralPath $commonMarker)) -Message 'Linux runtime startup must never launch the PowerShell branding migration'
        Assert-SpsEqual -Actual (Get-FileHash -LiteralPath $commonRunner -Algorithm SHA256).Hash -Expected $runnerHash -Message 'Linux runtime startup must preserve the executing script bytes'
    }
}
finally {
    $resolvedTemporaryRoot = [IO.Path]::GetFullPath($temporaryRoot)
    $expectedPrefix = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar + 'sps-public-boundary '
    if (-not $resolvedTemporaryRoot.StartsWith($expectedPrefix, [StringComparison]::OrdinalIgnoreCase)) { throw 'Unexpected public-boundary cleanup location' }
    Remove-Item -LiteralPath $resolvedTemporaryRoot -Recurse -Force
}

if (-not (Complete-SpsTestSuite)) { exit 1 }
exit 0
