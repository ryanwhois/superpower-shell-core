<#
.SYNOPSIS
    Validate the shared-runtime Windows standalone tools distribution.
.DESCRIPTION
    Optionally builds from a pinned local PowerShell archive, validates package
    manifests and hashes, exercises every native launcher, runs safe representative
    tools, and proves that independent tampering is rejected.
#>
[CmdletBinding()]
param(
	[string]$PackagePath,
	[string]$PowerShellArchivePath
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$version = (Get-Content -LiteralPath (Join-Path $repositoryRoot 'VERSION') -Raw).Trim()
$failures = [Collections.Generic.List[string]]::new()
$temporaryRoot = Join-Path ([IO.Path]::GetTempPath()) "sps standalone test $([Guid]::NewGuid().ToString('N'))"
$extractRoot = Join-Path $temporaryRoot 'Relocated Package With Spaces'
$testOutputRoot = Join-Path $temporaryRoot 'Output Root With Spaces'
$expectedZipHash = ''

function Assert-Standalone {
	param([Parameter(Mandatory)][bool]$Condition, [Parameter(Mandatory)][string]$Message)
	if (-not $Condition) { $failures.Add($Message) }
}

function Invoke-Launcher {
	param([Parameter(Mandatory)][string]$Path, [Parameter()][string[]]$ArgumentList = @())
	$output = @(& $Path @ArgumentList 2>&1 | ForEach-Object ToString)
	return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $output; Text = ($output -join [Environment]::NewLine) }
}

function Assert-TamperRejected {
	param(
		[Parameter(Mandatory)][string]$Label,
		[Parameter(Mandatory)][string]$Path,
		[Parameter(Mandatory)][string]$LauncherPath
	)
	$original = [IO.File]::ReadAllBytes($Path)
	try {
		$stream = [IO.File]::Open($Path, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::Read)
		try { $stream.WriteByte(0) } finally { $stream.Dispose() }
		$result = Invoke-Launcher -Path $LauncherPath -ArgumentList '--sps-launcher-diagnostics'
		Assert-Standalone ($result.ExitCode -ne 0 -and $result.Text -match '(?i)(integrity|hash|SHA-256|manifest|catalog)') "$Label tampering was not rejected clearly."
	}
	finally { [IO.File]::WriteAllBytes($Path, $original) }
}

try {
	New-Item -ItemType Directory -Path $temporaryRoot, $testOutputRoot -Force | Out-Null
	if ([string]::IsNullOrWhiteSpace($PackagePath)) {
		if ([string]::IsNullOrWhiteSpace($PowerShellArchivePath)) {
			throw 'Provide -PackagePath or -PowerShellArchivePath.'
		}
		$buildDirectory = Join-Path $temporaryRoot 'build'
		$builderOutput = @(& (Join-Path $repositoryRoot 'windows/cli/build-windows-standalone-tools.ps1') `
			-Version $version -OutputDirectory $buildDirectory -PowerShellArchivePath $PowerShellArchivePath
		)
		$buildResult = $builderOutput | Where-Object { $_.PSObject.Properties.Name -contains 'ArtifactPath' } | Select-Object -Last 1
		if (-not $buildResult) {
			throw "Standalone builder did not return an artifact result: $($builderOutput -join [Environment]::NewLine)"
		}
		$PackagePath = $buildResult.ArtifactPath
	}
	$PackagePath = (Resolve-Path -LiteralPath $PackagePath).Path
	Assert-Standalone ([IO.Path]::GetFileName($PackagePath) -eq "superpower-shell-tools-$version-windows-x64.zip") 'Standalone artifact name/version is incorrect.'

	$checksumPath = "$PackagePath.sha256"
	Assert-Standalone (Test-Path -LiteralPath $checksumPath -PathType Leaf) 'Standalone checksum sidecar is missing.'
	if (Test-Path -LiteralPath $checksumPath -PathType Leaf) {
		$expectedZipHash = ((Get-Content -LiteralPath $checksumPath -Raw).Trim() -split '\s+')[0]
		$actualZipHash = (Get-FileHash -LiteralPath $PackagePath -Algorithm SHA256).Hash.ToLowerInvariant()
		Assert-Standalone ($expectedZipHash -eq $actualZipHash) 'Standalone ZIP checksum does not match its sidecar.'
	}

	Expand-Archive -LiteralPath $PackagePath -DestinationPath $extractRoot
	$manifestPath = Join-Path $extractRoot 'standalone-tools-manifest.json'
	$catalogPath = Join-Path $extractRoot 'standalone-tools.cat'
	$runtimePath = Join-Path $extractRoot 'runtime/pwsh/pwsh.exe'
	$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -Depth 20
	Assert-Standalone ([int]$manifest.schemaVersion -eq 1) 'Standalone manifest schema is not 1.'
	Assert-Standalone ([string]$manifest.version -eq $version) 'Standalone manifest version is incorrect.'
	Assert-Standalone ([string]$manifest.architecture -eq 'windows-x64') 'Standalone manifest architecture is incorrect.'
	Assert-Standalone ([string]$manifest.runtimeVersion -eq '7.6.5') 'Standalone runtime is not exactly PowerShell 7.6.5.'
	$sourceTools = @(Get-ChildItem -LiteralPath (Join-Path $repositoryRoot 'windows') -Recurse -File -Filter '*.ps1' | Where-Object {
		[IO.Path]::GetRelativePath((Join-Path $repositoryRoot 'windows'), $_.FullName) -notmatch '^(?i:cli|ui|purple|_restricted_red)[\\/]'
	} | ForEach-Object BaseName | Sort-Object)
	$packagedTools = @($manifest.tools | ForEach-Object name | Sort-Object)
	Assert-Standalone ([int]$manifest.toolCount -eq $sourceTools.Count -and ($packagedTools -join '|') -ceq ($sourceTools -join '|')) 'Standalone catalog differs from the current core source command set.'
	Assert-Standalone (Test-Path -LiteralPath $catalogPath -PathType Leaf) 'Standalone file catalog is missing.'

	$observedRuntimeVersion = (& $runtimePath -NoLogo -NoProfile -Command '$PSVersionTable.PSVersion.ToString()').Trim()
	Assert-Standalone ($LASTEXITCODE -eq 0 -and $observedRuntimeVersion -eq '7.6.5') 'Packaged runtime did not report PowerShell 7.6.5.'
	$runtimeSignature = Get-AuthenticodeSignature -LiteralPath $runtimePath
	Assert-Standalone ($runtimeSignature.Status -eq 'Valid' -and $runtimeSignature.SignerCertificate.Subject -match '(?i)Microsoft') 'Packaged runtime does not have a valid Microsoft signature.'
	Assert-Standalone ((Get-FileHash -LiteralPath $runtimePath -Algorithm SHA256).Hash.ToLowerInvariant() -eq [string]$manifest.runtimeExecutableSha256) 'Runtime executable hash does not match the manifest.'
	foreach ($supportFile in @($manifest.supportFiles)) {
		$supportPath = Join-Path $extractRoot ($supportFile.path -replace '/', [IO.Path]::DirectorySeparatorChar)
		Assert-Standalone ((Test-Path -LiteralPath $supportPath -PathType Leaf) -and (Get-FileHash -LiteralPath $supportPath -Algorithm SHA256).Hash.ToLowerInvariant() -eq [string]$supportFile.sha256) "Support-file hash mismatch: $($supportFile.path)"
	}

	$diagnosticFailures = [Collections.Generic.List[string]]::new()
	foreach ($tool in @($manifest.tools)) {
		$scriptPath = Join-Path $extractRoot ($tool.scriptPath -replace '/', [IO.Path]::DirectorySeparatorChar)
		$exePath = Join-Path $extractRoot ($tool.exePath -replace '/', [IO.Path]::DirectorySeparatorChar)
		if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf) -or -not (Test-Path -LiteralPath $exePath -PathType Leaf)) {
			$diagnosticFailures.Add("$($tool.name): staged files are missing")
			continue
		}
		if ((Get-FileHash -LiteralPath $scriptPath -Algorithm SHA256).Hash.ToLowerInvariant() -ne [string]$tool.sourceSha256) {
			$diagnosticFailures.Add("$($tool.name): source hash mismatch")
			continue
		}
		if ((Get-FileHash -LiteralPath $exePath -Algorithm SHA256).Hash.ToLowerInvariant() -ne [string]$tool.launcherSha256) {
			$diagnosticFailures.Add("$($tool.name): launcher hash mismatch")
			continue
		}
		$result = Invoke-Launcher -Path $exePath -ArgumentList '--sps-launcher-diagnostics'
		try { $diagnostics = $result.Text | ConvertFrom-Json -ErrorAction Stop } catch { $diagnostics = $null }
		if ($result.ExitCode -ne 0 -or -not $diagnostics -or $diagnostics.tool -ne $tool.name -or $diagnostics.runtimeVersion -ne '7.6.5') {
			$diagnosticFailures.Add("$($tool.name): diagnostics failed with exit $($result.ExitCode): $($result.Text)")
		}
	}
	Assert-Standalone ($diagnosticFailures.Count -eq 0) "Launcher diagnostic failures: $($diagnosticFailures -join ' | ')"

	if ([bool]$manifest.releaseReady) {
		$catalogSignature = Get-AuthenticodeSignature -LiteralPath $catalogPath
		Assert-Standalone ($catalogSignature.Status -eq 'Valid' -and $catalogSignature.TimeStamperCertificate) 'Release package catalog is not validly timestamp-signed.'
		$firstLauncher = Join-Path $extractRoot ($manifest.tools[0].exePath -replace '/', [IO.Path]::DirectorySeparatorChar)
		$launcherSignature = Get-AuthenticodeSignature -LiteralPath $firstLauncher
		Assert-Standalone ($launcherSignature.Status -eq 'Valid' -and $launcherSignature.TimeStamperCertificate) 'Release launcher is not validly timestamp-signed.'
	}
	else {
		Assert-Standalone (-not [bool]$manifest.launcherSigned -and -not [bool]$manifest.catalogSigned) 'Unsigned local package has inconsistent signature metadata.'
	}

	$oldOutputRoot = [Environment]::GetEnvironmentVariable('SPS_OUTPUT_ROOT', 'Process')
	$oldProfileSentinel = [Environment]::GetEnvironmentVariable('SPS_PROFILE_SENTINEL', 'Process')
	$oldPackagedRoot = [Environment]::GetEnvironmentVariable('SPS_PACKAGED_ROOT', 'Process')
	$oldUserProfile = [Environment]::GetEnvironmentVariable('USERPROFILE', 'Process')
	$oldHome = [Environment]::GetEnvironmentVariable('HOME', 'Process')
	try {
		[Environment]::SetEnvironmentVariable('SPS_OUTPUT_ROOT', $testOutputRoot, 'Process')
		$profileSentinel = Join-Path $temporaryRoot 'profile-loaded.txt'
		[Environment]::SetEnvironmentVariable('SPS_PROFILE_SENTINEL', $profileSentinel, 'Process')
		$fakeHome = Join-Path $temporaryRoot 'Fake User Home With Spaces'
		$fakeProfile = Join-Path $fakeHome 'Documents/PowerShell/Microsoft.PowerShell_profile.ps1'
		New-Item -ItemType Directory -Path (Split-Path -Parent $fakeProfile) -Force | Out-Null
		"Set-Content -LiteralPath `$env:SPS_PROFILE_SENTINEL -Value 'profile-loaded'" | Set-Content -LiteralPath $fakeProfile -Encoding utf8
		[Environment]::SetEnvironmentVariable('USERPROFILE', $fakeHome, 'Process')
		[Environment]::SetEnvironmentVariable('HOME', $fakeHome, 'Process')

		$fixtureDirectory = Join-Path $temporaryRoot 'Input Fixture With Spaces'
		New-Item -ItemType Directory -Path $fixtureDirectory -Force | Out-Null
		Set-Content -LiteralPath (Join-Path $fixtureDirectory 'small file.txt') -Value 'fixture' -Encoding utf8
		$findLargeFiles = Join-Path $extractRoot 'windows/utils/find-large-files.exe'
		$defaultOutput = Join-Path $testOutputRoot 'find-large-files/large-files.csv'
		$result = Invoke-Launcher -Path $findLargeFiles -ArgumentList @('-Path', $fixtureDirectory, '-MinSizeMB', '1')
		Assert-Standalone ($result.ExitCode -eq 0 -and (Test-Path -LiteralPath $defaultOutput -PathType Leaf)) 'Omitted packaged output did not stay beneath SPS_OUTPUT_ROOT.'
		Assert-Standalone (-not (Test-Path -LiteralPath $profileSentinel)) 'Portable PowerShell loaded profile.ps1 despite -NoProfile.'

		[IO.File]::Delete($defaultOutput)
		$explicitOutput = Join-Path $temporaryRoot 'Explicit Output With Spaces/results.csv'
		$result = Invoke-Launcher -Path $findLargeFiles -ArgumentList @('-Path', $fixtureDirectory, '-MinSizeMB', '1', '-OutputCsv', $explicitOutput)
		Assert-Standalone ($result.ExitCode -eq 0 -and (Test-Path -LiteralPath $explicitOutput -PathType Leaf) -and -not (Test-Path -LiteralPath $defaultOutput)) 'Explicit output path did not override SPS_OUTPUT_ROOT.'

		$scheduler = Join-Path $extractRoot 'windows/tasks/schedule-suite-runbook.exe'
		$scheduleJson = Join-Path $temporaryRoot 'Schedule Output With Spaces/plan.json'
		$scheduleCsv = Join-Path $temporaryRoot 'Schedule Output With Spaces/plan.csv'
		$result = Invoke-Launcher -Path $scheduler -ArgumentList @('-PlanOnly', '-TaskPrefix', 'Sps Test With Spaces', '-RunElevated:$false', '-OutputJson', $scheduleJson, '-OutputCsv', $scheduleCsv)
		$schedule = if (Test-Path -LiteralPath $scheduleJson) { Get-Content -LiteralPath $scheduleJson -Raw | ConvertFrom-Json } else { $null }
		Assert-Standalone ($result.ExitCode -eq 0 -and $schedule -and @($schedule.Tasks | Where-Object RunLevel -NE 'Limited').Count -eq 0) 'Switch, false Boolean, or spaced-string argument forwarding failed.'
		Assert-Standalone (@($schedule.Tasks | Where-Object { $_.Execute -notmatch '\.exe$' }).Count -eq 0) 'Packaged scheduler did not target sibling EXEs directly.'

		$peripheral = Join-Path $extractRoot 'windows/peripherals/get-peripheral-diagnostics.exe'
		$result = Invoke-Launcher -Path $peripheral -ArgumentList @('-Class', 'Keyboard', 'Mouse', '-IncludeDeviceProperties:$false', '-MaxEvents', '1', '-OutputJson', (Join-Path $temporaryRoot 'peripheral.json'), '-OutputCsv', (Join-Path $temporaryRoot 'peripheral.csv'))
		Assert-Standalone ($result.ExitCode -eq 0) 'Multi-value, false Boolean, or integer forwarding failed for peripheral diagnostics.'

		$bluetooth = Join-Path $extractRoot 'windows/bluetooth/reset-bluetooth-adapter.exe'
		$result = Invoke-Launcher -Path $bluetooth -ArgumentList @('-WhatIf')
		$bluetoothSafe = ($result.ExitCode -eq 0 -and $result.Text -match '(?i)(Preview|What if)') -or
			($result.ExitCode -ne 0 -and $result.Text -match '(?i)(No physical Bluetooth adapters|PnpDevice command.+unavailable)')
		Assert-Standalone $bluetoothSafe 'Bluetooth reset EXE did not preserve a safe WhatIf/no-hardware contract.'

		$aliasExe = Join-Path $extractRoot 'windows/utils/register-windows-command-aliases.exe'
		$aliasScript = Join-Path $temporaryRoot 'Alias Output With Spaces/aliases.ps1'
		$result = Invoke-Launcher -Path $aliasExe -ArgumentList @('-EmitScriptPath', $aliasScript, '-Force')
		$aliasContent = if (Test-Path -LiteralPath $aliasScript) { Get-Content -LiteralPath $aliasScript -Raw } else { '' }
		Assert-Standalone ($result.ExitCode -eq 0 -and $aliasContent -match '\.exe'' @args' -and $result.Text -match [regex]::Escape(". '$aliasScript'")) 'Packaged alias emission or dot-source guidance failed.'

		$isolatedProfile = Join-Path $temporaryRoot 'Isolated Profile/Microsoft.PowerShell_profile.ps1'
		$packagedAliasScript = Join-Path $extractRoot 'windows/utils/register-windows-command-aliases.ps1'
		[Environment]::SetEnvironmentVariable('SPS_PACKAGED_ROOT', $extractRoot, 'Process')
		[Environment]::SetEnvironmentVariable('SPS_TEST_PROFILE', $isolatedProfile, 'Process')
		[Environment]::SetEnvironmentVariable('SPS_TEST_ALIAS_TOOL', $packagedAliasScript, 'Process')
		[Environment]::SetEnvironmentVariable('SPS_TEST_ALIAS_OUTPUT', $aliasScript, 'Process')
		$profileCommand = '$PROFILE=$env:SPS_TEST_PROFILE; & $env:SPS_TEST_ALIAS_TOOL -EmitScriptPath $env:SPS_TEST_ALIAS_OUTPUT -PersistProfile -Force | Out-Null'
		& $runtimePath -NoLogo -NoProfile -Command $profileCommand
		& $runtimePath -NoLogo -NoProfile -Command $profileCommand
		$profileLines = @(if (Test-Path -LiteralPath $isolatedProfile) {
			Get-Content -LiteralPath $isolatedProfile | Where-Object { $_ -eq ". '$aliasScript'" }
		})
		Assert-Standalone ($profileLines.Count -eq 1) 'Packaged -PersistProfile did not add exactly one idempotent emitted-wrapper entry.'
	}
	finally {
		[Environment]::SetEnvironmentVariable('SPS_OUTPUT_ROOT', $oldOutputRoot, 'Process')
		[Environment]::SetEnvironmentVariable('SPS_PROFILE_SENTINEL', $oldProfileSentinel, 'Process')
		[Environment]::SetEnvironmentVariable('SPS_PACKAGED_ROOT', $oldPackagedRoot, 'Process')
		[Environment]::SetEnvironmentVariable('SPS_TEST_PROFILE', $null, 'Process')
		[Environment]::SetEnvironmentVariable('SPS_TEST_ALIAS_TOOL', $null, 'Process')
		[Environment]::SetEnvironmentVariable('SPS_TEST_ALIAS_OUTPUT', $null, 'Process')
		[Environment]::SetEnvironmentVariable('USERPROFILE', $oldUserProfile, 'Process')
		[Environment]::SetEnvironmentVariable('HOME', $oldHome, 'Process')
	}

	$schedulerPath = Join-Path $extractRoot 'windows/tasks/schedule-suite-runbook.exe'
	$missingSibling = Join-Path $extractRoot 'windows/system/get-system-info.exe'
	$missingBackup = "$missingSibling.missing"
	Move-Item -LiteralPath $missingSibling -Destination $missingBackup
	try {
		$result = Invoke-Launcher -Path $schedulerPath -ArgumentList @('-PlanOnly', '-OutputJson', (Join-Path $temporaryRoot 'missing.json'), '-OutputCsv', (Join-Path $temporaryRoot 'missing.csv'))
		Assert-Standalone ($result.ExitCode -ne 0 -and $result.Text -match '(?i)(missing|incomplete)') 'Aggregate command did not reject an incomplete sibling package.'
	}
	finally { Move-Item -LiteralPath $missingBackup -Destination $missingSibling }

	$mixedRoot = Join-Path $temporaryRoot 'Mixed Version Package'
	New-Item -ItemType Directory -Path (Join-Path $mixedRoot 'windows/test') -Force | Out-Null
	foreach ($name in 'first', 'second') {
		Set-Content -LiteralPath (Join-Path $mixedRoot "windows/test/$name.ps1") -Value '# fixture' -Encoding utf8
		Set-Content -LiteralPath (Join-Path $mixedRoot "windows/test/$name.exe") -Value 'fixture' -Encoding ascii
	}
	$mixedManifest = [ordered]@{
		schemaVersion = 1; version = $version; toolCount = 2
		tools = @(
			[ordered]@{ name = 'first'; category = 'test'; version = $version; scriptPath = 'windows/test/first.ps1'; exePath = 'windows/test/first.exe' },
			[ordered]@{ name = 'second'; category = 'test'; version = '0.0.0'; scriptPath = 'windows/test/second.ps1'; exePath = 'windows/test/second.exe' }
		)
	}
	$mixedManifest | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $mixedRoot 'standalone-tools-manifest.json') -Encoding utf8
	$oldMixedPackageRoot = [Environment]::GetEnvironmentVariable('SPS_PACKAGED_ROOT', 'Process')
	$oldMixedOutputRoot = [Environment]::GetEnvironmentVariable('SPS_OUTPUT_ROOT', 'Process')
	try {
		[Environment]::SetEnvironmentVariable('SPS_PACKAGED_ROOT', $mixedRoot, 'Process')
		[Environment]::SetEnvironmentVariable('SPS_OUTPUT_ROOT', $testOutputRoot, 'Process')
		. (Join-Path $repositoryRoot 'script-style/tool-runtime.ps1')
		$mixedMessage = ''
		try { Get-SpsPackagedToolCatalog | Out-Null } catch { $mixedMessage = $_.Exception.Message }
		Assert-Standalone ($mixedMessage -match '(?i)mixed-version') 'Shared command resolution did not reject a mixed-version manifest.'
	}
	finally {
		[Environment]::SetEnvironmentVariable('SPS_PACKAGED_ROOT', $oldMixedPackageRoot, 'Process')
		[Environment]::SetEnvironmentVariable('SPS_OUTPUT_ROOT', $oldMixedOutputRoot, 'Process')
	}

	$diagnosticLauncher = Join-Path $extractRoot 'windows/utils/find-large-files.exe'
	Assert-TamperRejected -Label 'Launcher' -Path $diagnosticLauncher -LauncherPath $diagnosticLauncher
	Assert-TamperRejected -Label 'Script' -Path (Join-Path $extractRoot 'windows/utils/find-large-files.ps1') -LauncherPath $diagnosticLauncher
	foreach ($support in @('cloud-inventory.ps1', 'local-investigation.ps1')) {
        Assert-TamperRejected -Label $support -Path (Join-Path $extractRoot "script-style/$support") -LauncherPath $diagnosticLauncher
    }
    Assert-TamperRejected -Label 'Runtime' -Path $runtimePath -LauncherPath $diagnosticLauncher
	Assert-TamperRejected -Label 'Manifest' -Path $manifestPath -LauncherPath $diagnosticLauncher

	$tamperedZip = Join-Path $temporaryRoot 'tampered.zip'
	Copy-Item -LiteralPath $PackagePath -Destination $tamperedZip
	$stream = [IO.File]::Open($tamperedZip, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::None)
	try { $stream.WriteByte(0) } finally { $stream.Dispose() }
	Assert-Standalone ((Get-FileHash -LiteralPath $tamperedZip -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expectedZipHash) 'ZIP tampering did not invalidate the published checksum.'
}
catch {
	$failures.Add($_.Exception.Message)
}
finally {
	if (Test-Path -LiteralPath $temporaryRoot -PathType Container) {
		[IO.Directory]::Delete($temporaryRoot, $true)
	}
}

if ($failures.Count) {
	$failures | ForEach-Object { Write-Host "FAIL: $_" -ForegroundColor Red }
	exit 1
}

Write-Host 'Standalone tools package checks passed.' -ForegroundColor Green
