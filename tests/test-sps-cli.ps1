<#
.SYNOPSIS
    Validate the Superpower Shell command surface and argument forwarding.
.DESCRIPTION
    Checks module import, dynamic discovery, unique command names, JSON output,
    and transparent forwarding to a controlled PowerShell script fixture.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$moduleManifest = Join-Path $repoRoot 'windows/cli/SuperpowerShell/SuperpowerShell.psd1'
$temporaryRoot = Join-Path ([IO.Path]::GetTempPath()) "sps-cli-test-$([guid]::NewGuid().ToString('N'))"
$previousToolkitRoot = $env:SPS_TOOLKIT_ROOT
$previousExtensionRoot = $env:SPS_EXTENSION_ROOT
$previousUpdateCachePath = $env:SPS_UPDATE_CACHE_PATH
$previousDisableUpdateCheck = $env:SPS_DISABLE_UPDATE_CHECK
$previousArgumentShapeResult = $env:SPS_ARGUMENT_SHAPE_RESULT

function Assert-SpsCondition {
	param(
		[Parameter(Mandatory)][bool]$Condition,
		[Parameter(Mandatory)][string]$Message
	)

	if (-not $Condition) {
		throw $Message
	}
}

try {
	$env:SPS_EXTENSION_ROOT = $null
	$env:SPS_DISABLE_UPDATE_CHECK = '1'
	$env:SPS_UPDATE_CACHE_PATH = Join-Path $temporaryRoot 'update-status.json'
	$fixtureWindows = Join-Path $temporaryRoot 'windows/test'
	$fixtureRuntime = Join-Path $temporaryRoot 'script-style'
	New-Item -ItemType Directory -Path $fixtureWindows, $fixtureRuntime -Force | Out-Null
	Set-Content -LiteralPath (Join-Path $fixtureRuntime 'tool-runtime.ps1') -Value '# Test runtime sentinel.' -Encoding utf8
	Copy-Item -LiteralPath (Join-Path (Join-Path $PSScriptRoot '..') 'script-style/branding.ps1') -Destination (Join-Path $fixtureRuntime 'branding.ps1')

	$probeScript = @'
<#
.SYNOPSIS
    Controlled SPS argument forwarding probe.
#>
param(
    [Parameter(Mandatory)][string]$Value,
    [Parameter(Mandatory)][string]$ResultPath,
    [string[]]$Names,
    [switch]$Enabled,
    [bool]$Flag = $true
)
[pscustomobject]@{
    Value = $Value
    Names = $Names
    Enabled = $Enabled.IsPresent
    Flag = $Flag
} | ConvertTo-Json | Set-Content -LiteralPath $ResultPath -Encoding utf8
'@
	$probePath = Join-Path $fixtureWindows 'probe-command.ps1'
	Set-Content -LiteralPath $probePath -Value $probeScript -Encoding utf8
	$argumentShapeProbe = @'
<#
.SYNOPSIS
    Verify zero- and one-item SPS argument forwarding.
#>
param([string]$Value = 'no arguments')
Set-Content -LiteralPath $env:SPS_ARGUMENT_SHAPE_RESULT -Value $Value -Encoding utf8
'@
	$argumentShapeProbePath = Join-Path $fixtureWindows 'argument-shape-probe.ps1'
	Set-Content -LiteralPath $argumentShapeProbePath -Value $argumentShapeProbe -Encoding utf8

	$env:SPS_TOOLKIT_ROOT = $temporaryRoot
	$env:SPS_ARGUMENT_SHAPE_RESULT = Join-Path $temporaryRoot 'argument-shape.txt'
	Import-Module $moduleManifest -Force
	Assert-SpsCondition -Condition ([bool](Get-Command sps -ErrorAction SilentlyContinue)) -Message 'The sps function was not exported.'

	sps argument-shape-probe --no-animation --no-color
	$zeroArgumentResult = (Get-Content -LiteralPath $env:SPS_ARGUMENT_SHAPE_RESULT -Raw).Trim()
	Assert-SpsCondition -Condition ($zeroArgumentResult -eq 'no arguments') -Message "SPS did not preserve an empty argument collection; received '$zeroArgumentResult'."
	sps argument-shape-probe 'one argument' --no-animation --no-color
	$oneArgumentResult = (Get-Content -LiteralPath $env:SPS_ARGUMENT_SHAPE_RESULT -Raw).Trim()
	Assert-SpsCondition -Condition ($oneArgumentResult -eq 'one argument') -Message "SPS did not preserve a one-item argument collection; received '$oneArgumentResult'."

	$resultPath = Join-Path $temporaryRoot 'forwarded-value.txt'
	sps probe-command -Value 'forwarded correctly' -ResultPath $resultPath -Names @('first', 'second') -Enabled -Flag:$false --no-animation --no-color
	Assert-SpsCondition -Condition (Test-Path -LiteralPath $resultPath -PathType Leaf) -Message 'SPS did not execute the selected script.'
	$forwarded = Get-Content -LiteralPath $resultPath -Raw | ConvertFrom-Json
	Assert-SpsCondition -Condition ($forwarded.Value -eq 'forwarded correctly') -Message 'SPS did not preserve scalar parameters.'
	Assert-SpsCondition -Condition (($forwarded.Names -join ',') -eq 'first,second') -Message 'SPS did not preserve array parameters.'
	Assert-SpsCondition -Condition ($forwarded.Enabled -eq $true) -Message 'SPS did not preserve switch parameters.'
	Assert-SpsCondition -Condition ($forwarded.Flag -eq $false) -Message 'SPS did not preserve explicit Boolean parameters.'

	# Empty lookup output must reach the intentional diagnostic, not fail on Count.
	# These cover the UI's stale-catalog case and both supported command spellings.
	foreach ($missingName in @('missing-count-probe', 'test/missing-count-probe')) {
		foreach ($prefix in @('', 'run', 'help')) {
			$failureMessage = $null
			try {
				if ($prefix) { sps $prefix $missingName --no-animation --no-color }
				else { sps $missingName --no-animation --no-color }
			}
			catch { $failureMessage = $_.Exception.Message }
			Assert-SpsCondition -Condition ($failureMessage -like "Unknown SPS command '$missingName'.*") -Message "Missing command '$prefix $missingName' must produce the actionable lookup error; received '$failureMessage'."
		}
	}
	# Plain update intentionally omits the catalog; its zero-output branch must stay an array.
	sps update --no-animation --no-color

	# An empty source tree is valid during development and must remain browsable.
	Remove-Module SuperpowerShell -Force
	$emptyRoot = Join-Path $temporaryRoot 'empty-toolkit'
	New-Item -ItemType Directory -Path (Join-Path $emptyRoot 'windows'), (Join-Path $emptyRoot 'script-style') -Force | Out-Null
	Set-Content -LiteralPath (Join-Path $emptyRoot 'script-style/tool-runtime.ps1') -Value '# Empty catalog fixture.'
	$env:SPS_TOOLKIT_ROOT = $emptyRoot
	Import-Module $moduleManifest -Force
	Assert-SpsCondition -Condition ((sps list --json --no-animation --no-color).Trim() -eq '[]') -Message 'An empty catalog must serialize as an empty JSON array.'
	sps --no-animation --no-color
	sps status --json --no-animation --no-color | Out-Null

	Remove-Module SuperpowerShell -Force
	$env:SPS_TOOLKIT_ROOT = $repoRoot
	Import-Module $moduleManifest -Force
	$catalog = @(sps list --json --no-animation --no-color | ConvertFrom-Json)
	$expectedCount = @(
		Get-ChildItem -LiteralPath (Join-Path $repoRoot 'windows') -Recurse -File -Filter '*.ps1' |
			Where-Object { [IO.Path]::GetRelativePath((Join-Path $repoRoot 'windows'), $_.FullName) -notmatch '^(?i:cli|ui|purple|_restricted_red)[\\/]' }
	).Count

	Assert-SpsCondition -Condition ($catalog.Count -eq $expectedCount) -Message "SPS discovered $($catalog.Count) commands; expected $expectedCount."
	Assert-SpsCondition -Condition (@($catalog.Name | Group-Object | Where-Object Count -GT 1).Count -eq 0) -Message 'SPS contains duplicate command names.'
	Assert-SpsCondition -Condition ('get-system-info' -in $catalog.Name) -Message 'SPS did not discover get-system-info.'
	$manifestVersion = [string](Import-PowerShellDataFile -LiteralPath $moduleManifest).ModuleVersion
	Assert-SpsCondition -Condition ((sps version) -eq "Superpower Shell $manifestVersion") -Message 'SPS did not derive its version from the module manifest.'

	$categories = @(sps categories --json --no-animation --no-color | ConvertFrom-Json)
	Assert-SpsCondition -Condition ('system' -in $categories.Category) -Message 'SPS category navigation omitted the system category.'
	$searchResults = @(sps search firewall --json --no-animation --no-color | ConvertFrom-Json)
	Assert-SpsCondition -Condition ($searchResults.Count -gt 0) -Message 'SPS JSON search returned no firewall results.'

	# Cached Update Status
	# Exercise update-aware UI deterministically without depending on GitHub or
	# mutating a real user cache during the test suite.
	$env:SPS_DISABLE_UPDATE_CHECK = $null
	[pscustomobject]@{
		CurrentVersion = $manifestVersion
		EndpointKey    = [Convert]::ToBase64String([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes((Import-PowerShellDataFile $moduleManifest).PrivateData.SpsUpdate.ApiUri)))
		State         = 'UpdateAvailable'
		LatestVersion = '9.0.0'
		ReleaseUrl    = 'https://example.invalid/sps/9.0.0'
		CheckedAt     = [DateTimeOffset]::UtcNow.ToString('o')
		Message       = 'Version 9.0.0 is available.'
	} | ConvertTo-Json | Set-Content -LiteralPath $env:SPS_UPDATE_CACHE_PATH -Encoding utf8
	$status = sps status --json --no-animation --no-color | ConvertFrom-Json
	Assert-SpsCondition -Condition ($status.Version -eq $manifestVersion) -Message 'SPS status returned an unexpected installed version.'
	Assert-SpsCondition -Condition ($status.Update.UpdateAvailable -eq $true) -Message 'SPS status did not surface the cached available update.'
	$fixtureStatus = & (Get-Module SuperpowerShell) {
		$previousUri = $env:SPS_UPDATE_API_URI
		try {
			$env:SPS_UPDATE_API_URI = 'https://example.invalid/fixture/releases/latest'
			function Invoke-RestMethod { return @{ tag_name = '1.0.0'; html_url = 'https://example.invalid/fixture/1.0.0' } }
			$otherFeed = Get-SpsUpdateStatus
			$cache = Get-Content -LiteralPath $env:SPS_UPDATE_CACHE_PATH -Raw | ConvertFrom-Json
			$cache.CurrentVersion = '0.1.0'
			$cache | ConvertTo-Json | Set-Content -LiteralPath $env:SPS_UPDATE_CACHE_PATH
			$otherInstall = Get-SpsUpdateStatus
			$env:SPS_UPDATE_API_URI = $null
			function Invoke-RestMethod {
				$response = [Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]::NotFound)
				throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('No releases', $response)
			}
			$noRelease = Get-SpsUpdateStatus -Refresh
			function Invoke-RestMethod { throw 'Fixture offline' }
			$offline = Get-SpsUpdateStatus -Refresh
			return @($otherFeed,$otherInstall,$noRelease,$offline)
		}
		finally { $env:SPS_UPDATE_API_URI = $previousUri }
	}
	Assert-SpsCondition ($fixtureStatus[0].Source -eq 'Live' -and !$fixtureStatus[0].UpdateAvailable) 'A previous feed cache must not control another feed'
	Assert-SpsCondition ($fixtureStatus[1].Source -eq 'Live') 'A previous installed version must not control the release cache'
	Assert-SpsCondition ($fixtureStatus[2].State -eq 'NoPublishedRelease') 'An empty public release channel must have a distinct status'
	Assert-SpsCondition ($fixtureStatus[3].State -eq 'Unavailable') 'A transport failure must remain unavailable'
	Assert-SpsCondition -Condition ($status.Update.LatestVersion -eq '9.0.0') -Message 'SPS status returned an unexpected latest version.'
	sps --no-animation --no-color
	$env:SPS_DISABLE_UPDATE_CHECK = '1'

	Remove-Module SuperpowerShell -Force
	$installedToolkitRoot = Join-Path $temporaryRoot 'installed-toolkit'
	$installedModuleRoot = Join-Path $temporaryRoot 'isolated/installed-modules'
	$originalUserFile = Join-Path $installedToolkitRoot 'notes.txt'
	$null = New-Item -ItemType Directory -Path $installedToolkitRoot
	Set-Content -LiteralPath $originalUserFile -Value 'preserve before install'
	& (Join-Path $repoRoot 'windows/cli/install-sps.ps1') `
		-ToolkitRoot $installedToolkitRoot `
		-ModuleRoot $installedModuleRoot `
		-Force | Out-Null

	$installedManifest = Join-Path $installedModuleRoot "SuperpowerShell/$manifestVersion/SuperpowerShell.psd1"
	Assert-SpsCondition -Condition (Test-Path -LiteralPath $installedManifest -PathType Leaf) -Message 'The SPS installer did not register the module.'
	Assert-SpsCondition -Condition (Test-Path -LiteralPath (Join-Path $installedToolkitRoot 'script-style/tool-runtime.ps1') -PathType Leaf) -Message 'The SPS installer omitted the shared runtime.'

	Remove-Module SuperpowerShell -Force -ErrorAction SilentlyContinue
	$env:SPS_TOOLKIT_ROOT = $null
	Import-Module $installedManifest -Force
	$installedCatalog = @(sps list --json --no-animation --no-color | ConvertFrom-Json)
	Assert-SpsCondition -Condition ($installedCatalog.Count -eq $expectedCount) -Message 'The installed module did not resolve its staged toolkit.'

	# Installed banners must use the configured payload rather than assuming the
	# versioned module directory still has the repository's relative layout.
	# A fresh process also prevents a source console module cached by earlier
	# tests from hiding failures in the installed module's branding resolution.
	$installedProbe = Join-Path $temporaryRoot 'test-installed-banner.ps1'
	@'
param([string]$ManifestPath)
$ErrorActionPreference = 'Stop'
Import-Module $ManifestPath -Force
foreach ($arguments in @(@('--no-animation', '--no-color'), @('status', '--no-animation', '--no-color'))) {
    $rendered = (sps @arguments 6>&1 | Out-String)
    if ($rendered -notmatch 'S U P E R P O W E R') { throw 'Installed CLI branding was not rendered.' }
}
'@ | Set-Content -LiteralPath $installedProbe -Encoding utf8
	& (Get-Process -Id $PID).Path -NoProfile -File $installedProbe -ManifestPath $installedManifest
	Assert-SpsCondition -Condition ($LASTEXITCODE -eq 0) -Message 'The installed CLI banner failed in a fresh PowerShell session.'

	sps uninstall --what-if --yes --no-animation --no-color
	Assert-SpsCondition -Condition (Test-Path -LiteralPath $installedManifest -PathType Leaf) -Message 'The SPS uninstall preview removed the module.'
	Assert-SpsCondition -Condition (Test-Path -LiteralPath $installedToolkitRoot -PathType Container) -Message 'The SPS uninstall preview removed the toolkit.'

	$modifiedFile = Join-Path $installedToolkitRoot 'windows/README.md'
	Set-Content -LiteralPath $modifiedFile -Value 'operator edit'
	$addedModuleFile = Join-Path (Split-Path $installedManifest) 'keep.txt'
	Set-Content -LiteralPath $addedModuleFile -Value 'added after installation'
	sps uninstall --yes --no-animation --no-color
	Assert-SpsCondition -Condition (-not (Test-Path -LiteralPath $installedManifest)) -Message 'The SPS uninstaller did not remove the module.'
	Assert-SpsCondition (!(Test-Path (Join-Path $installedToolkitRoot 'script-style/tool-runtime.ps1'))) 'Matching owned toolkit files must be removed'
	Assert-SpsCondition ((Get-Content $originalUserFile -Raw).Trim() -eq 'preserve before install') 'Uninstall must preserve pre-existing files'
	Assert-SpsCondition ((Get-Content $modifiedFile -Raw).Trim() -eq 'operator edit') 'Uninstall must preserve modified files'
	Assert-SpsCondition (Test-Path -LiteralPath $addedModuleFile) 'Module uninstall must preserve files added by the user'

	# A second destination may fail after the first payload has been refreshed.
	# Exercise the real transaction and assert that the original bytes and receipt return.
	Import-Module (Join-Path $repoRoot 'windows/cli/SuperpowerShell/InstallOwnership.psm1') -Force
	$stage = Join-Path $temporaryRoot 'receipt-stage'
	$first = Join-Path $temporaryRoot 'receipt-first'
	$collision = Join-Path $temporaryRoot 'receipt-collision'
	$null = New-Item -ItemType Directory -Path $stage,$collision
	Set-Content (Join-Path $stage 'payload.txt') 'original'
	Invoke-SpsInstallTransaction { param($tx) Install-SpsOwnedPayload $tx $first $first $stage }
	$originalReceipt = (Get-FileHash (Join-Path $first '.sps-install-receipt.json')).Hash
	Set-Content (Join-Path $stage 'payload.txt') 'upgrade'
	Set-Content (Join-Path $collision 'payload.txt') 'user file'
	try {
		Invoke-SpsInstallTransaction {
			param($tx)
			Install-SpsOwnedPayload $tx $first $first $stage
			Install-SpsOwnedPayload $tx $collision $first $stage
		}
		throw 'Expected the unowned-file collision to block installation'
	}
	catch { if ($_ -notmatch 'outside this installation') { throw } }
	Assert-SpsCondition ((Get-Content (Join-Path $first 'payload.txt')) -eq 'original') 'A failed upgrade changed the previous payload'
	Assert-SpsCondition ((Get-FileHash (Join-Path $first '.sps-install-receipt.json')).Hash -eq $originalReceipt) 'A failed upgrade changed the previous receipt'
	Assert-SpsCondition ((Get-Content (Join-Path $collision 'payload.txt')) -eq 'user file') 'A failed upgrade changed an unowned file'
	try {
		Invoke-SpsInstallTransaction { param($tx) Remove-SpsOwnedPayload $tx $first $collision }
		throw 'Expected a different module version to be refused'
	}
	catch { if ($_ -notmatch 'different root or module version') { throw } }
	Invoke-SpsInstallTransaction { param($tx) Install-SpsOwnedPayload $tx $first $first $stage }
	Assert-SpsCondition ((Get-Content (Join-Path $first 'payload.txt')) -eq 'upgrade') 'Retry must upgrade the owned payload'
	Invoke-SpsInstallTransaction { param($tx) Remove-SpsOwnedPayload $tx $first $first }
	Assert-SpsCondition (!(Test-Path $first)) 'A clean installer-created directory must be removed'

	# External Toolkit Preservation
	# A SkipToolkitCopy install may point at a shared or source-controlled tree;
	# uninstalling it must remove only the registered module.
	Remove-Module SuperpowerShell -Force -ErrorAction SilentlyContinue
	$externalModuleRoot = Join-Path $temporaryRoot 'external-toolkit-modules'
	& (Join-Path $repoRoot 'windows/cli/install-sps.ps1') `
		-ToolkitRoot $repoRoot `
		-ModuleRoot $externalModuleRoot `
		-SkipToolkitCopy `
		-Force | Out-Null
	$externalManifest = Join-Path $externalModuleRoot "SuperpowerShell/$manifestVersion/SuperpowerShell.psd1"
	Import-Module $externalManifest -Force
	sps uninstall --yes --no-animation --no-color
	Assert-SpsCondition -Condition (-not (Test-Path -LiteralPath $externalManifest)) -Message 'The SPS uninstaller did not remove the external-toolkit module.'
	Assert-SpsCondition -Condition (Test-Path -LiteralPath (Join-Path $repoRoot 'README.md') -PathType Leaf) -Message 'The SPS uninstaller removed an unmanaged toolkit root.'

	Write-Host "SPS CLI checks passed with $($catalog.Count) discovered commands." -ForegroundColor Green
}
finally {
	Remove-Module SuperpowerShell -Force -ErrorAction SilentlyContinue
	$env:SPS_TOOLKIT_ROOT = $previousToolkitRoot
	$env:SPS_EXTENSION_ROOT = $previousExtensionRoot
	$env:SPS_UPDATE_CACHE_PATH = $previousUpdateCachePath
	$env:SPS_DISABLE_UPDATE_CHECK = $previousDisableUpdateCheck
	$env:SPS_ARGUMENT_SHAPE_RESULT = $previousArgumentShapeResult
	Remove-Item -LiteralPath $temporaryRoot -Recurse -Force -ErrorAction SilentlyContinue
}
