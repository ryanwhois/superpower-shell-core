<#
.SYNOPSIS
    Build the shared-runtime Windows x64 standalone tools distribution.
.DESCRIPTION
    Compiles one native launcher, stages one EXE per SPS-discoverable command,
    adds the pinned portable PowerShell runtime, creates a SHA-256 file catalog,
    and writes a deterministic ZIP plus checksum. Local unsigned builds are
    supported but are marked non-release in the internal manifest.
#>
[CmdletBinding()]
param(
	[ValidatePattern('^\d+\.\d+\.\d+$')]
	[string]$Version,
	[string]$OutputDirectory,
	[string]$PowerShellArchivePath,
	[string]$SigningCertificateThumbprint,
	[switch]$RequireSignature,
	[switch]$PlanOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
Initialize-SpsTool -ScriptPath $PSCommandPath

$repositoryRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$windowsRoot = Join-Path $repositoryRoot 'windows'
$runtimeVersion = '7.6.5'
$runtimeArchiveName = "PowerShell-$runtimeVersion-win-x64.zip"
$runtimeArchiveUrl = "https://github.com/PowerShell/PowerShell/releases/download/v$runtimeVersion/$runtimeArchiveName"
$runtimeArchiveSha256 = '32eb8f6cdce08f86e987d625a2733e54ac3e289ae7e1621b14c0b5bcec2434ea'
$timestampUrl = 'http://timestamp.digicert.com'

function Get-StandaloneSynopsis {
	param([Parameter(Mandatory)][string]$Path)

	$content = Get-Content -LiteralPath $Path -Raw
	$match = [regex]::Match($content, '(?ms)\.SYNOPSIS\s*(?<synopsis>.*?)(?=\r?\n\s*\.(?:DESCRIPTION|PARAMETER|EXAMPLE|INPUTS|OUTPUTS|NOTES)|\r?\n\s*#>)')
	if (-not $match.Success) {
		return 'No synopsis is available.'
	}
	return (($match.Groups['synopsis'].Value -split '\r?\n' | ForEach-Object Trim | Where-Object { $_ }) -join ' ')
}

function Get-StandaloneCatalog {
	$commands = foreach ($file in Get-ChildItem -LiteralPath $windowsRoot -Recurse -File -Filter '*.ps1') {
		$relativePath = [IO.Path]::GetRelativePath($windowsRoot, $file.FullName)
		if ($relativePath -match '^(?i:cli|ui|purple|_restricted_red)[\\/]') {
			continue
		}
		$tokens = $null
		$parseErrors = $null
		$ast = [Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$parseErrors)
		if ($parseErrors.Count) {
			throw "Cannot package a script with parse errors: $relativePath"
		}
		$parameters = if ($ast.ParamBlock) {
			@($ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
		}
		else { @() }
		if ($parameters -contains '--sps-launcher-diagnostics') {
			throw "Tool parameter conflicts with the reserved launcher option: $relativePath"
		}
		$content = Get-Content -LiteralPath $file.FullName -Raw
		$strictPosition = $content.IndexOf('Set-StrictMode -Version Latest', [StringComparison]::Ordinal)
		$errorPosition = $content.IndexOf("`$ErrorActionPreference = 'Stop'", [StringComparison]::Ordinal)
		$runtimePosition = $content.IndexOf('$toolRuntimePath', [StringComparison]::Ordinal)
		if ($strictPosition -lt 0 -or $errorPosition -lt 0 -or $runtimePosition -lt 0 -or $strictPosition -gt $runtimePosition -or $errorPosition -gt $runtimePosition) {
			throw "Tool startup contract is not package-safe: $relativePath"
		}
		if ($content -match "\.\./\.\./output/") {
			throw "Tool retains a source-tree output default: $relativePath"
		}

		[pscustomobject]@{
			Name = $file.BaseName
			Category = $file.Directory.Name
			SourcePath = $file.FullName
			RelativeScriptPath = ('windows/' + $relativePath.Replace('\', '/'))
			RelativeExePath = ('windows/' + ([IO.Path]::ChangeExtension($relativePath, '.exe')).Replace('\', '/'))
			Synopsis = Get-StandaloneSynopsis -Path $file.FullName
			Parameters = @($parameters)
		}
	}

	$duplicates = @($commands | Group-Object Name | Where-Object Count -GT 1)
	if ($duplicates.Count) {
		throw "SPS command names must be unique: $($duplicates.Name -join ', ')"
	}
	return @($commands | Sort-Object Category, Name)
}

function Get-MsBuildPath {
	$vswherePath = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
	if (-not (Test-Path -LiteralPath $vswherePath -PathType Leaf)) {
		throw 'Visual Studio Installer vswhere.exe is required to build the native launcher.'
	}
	$msbuild = @(& $vswherePath -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -find 'MSBuild\**\Bin\MSBuild.exe' | Select-Object -First 1)
	if ($msbuild.Count -ne 1 -or -not (Test-Path -LiteralPath $msbuild[0] -PathType Leaf)) {
		throw 'MSVC and MSBuild with the x64 C++ toolchain are required to build the native launcher.'
	}
	return [string]$msbuild[0]
}

function Get-SignToolPath {
	$kitsRoot = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits/10/bin'
	$signTool = Get-ChildItem -LiteralPath $kitsRoot -Recurse -File -Filter signtool.exe -ErrorAction SilentlyContinue |
		Where-Object { $_.Directory.Name -eq 'x64' } |
		Sort-Object { try { [version]$_.Directory.Parent.Name } catch { [version]'0.0' } } -Descending |
		Select-Object -First 1
	if (-not $signTool) {
		throw 'The Windows SDK x64 signtool.exe was not found.'
	}
	return $signTool.FullName
}

function Get-SigningCertificate {
	param([Parameter(Mandatory)][string]$Thumbprint)

	$normalized = $Thumbprint -replace '\s', ''
	$certificate = Get-Item -LiteralPath "Cert:\CurrentUser\My\$normalized" -ErrorAction SilentlyContinue
	if (-not $certificate) { throw "Signing certificate was not found in Cert:\CurrentUser\My: $normalized" }
	if (-not $certificate.HasPrivateKey) { throw 'Signing certificate does not have an accessible private key.' }
	$now = Get-Date
	if ($now -lt $certificate.NotBefore -or $now -gt $certificate.NotAfter) { throw 'Signing certificate is not currently valid.' }
	$codeSigningEku = @($certificate.Extensions | Where-Object { $_.Oid.Value -eq '2.5.29.37' } | ForEach-Object {
		$_.EnhancedKeyUsages | Where-Object Value -EQ '1.3.6.1.5.5.7.3.3'
	})
	if ($codeSigningEku.Count -eq 0) { throw 'Signing certificate does not contain the Code Signing EKU.' }
	$keyUsage = $certificate.Extensions | Where-Object { $_.Oid.Value -eq '2.5.29.15' } | Select-Object -First 1
	if ($keyUsage -and -not ($keyUsage.KeyUsages -band [Security.Cryptography.X509Certificates.X509KeyUsageFlags]::DigitalSignature)) {
		throw 'Signing certificate key usage does not permit digital signatures.'
	}
	return $certificate
}

function Invoke-SignTool {
	param(
		[Parameter(Mandatory)][string]$SignToolPath,
		[Parameter(Mandatory)][string]$Thumbprint,
		[Parameter(Mandatory)][string]$Path
	)

	& $SignToolPath sign /sha1 $Thumbprint /fd SHA256 /tr $timestampUrl /td SHA256 $Path
	if ($LASTEXITCODE -ne 0) { throw "signtool failed to sign: $Path" }
	& $SignToolPath verify /pa /all /v $Path
	if ($LASTEXITCODE -ne 0) { throw "signtool failed to verify: $Path" }
	$signature = Get-AuthenticodeSignature -LiteralPath $Path
	if ($signature.Status -ne 'Valid' -or -not $signature.TimeStamperCertificate) {
		throw "A valid RFC 3161 timestamped signature is required: $Path"
	}
}

function New-DeterministicZip {
	param(
		[Parameter(Mandatory)][string]$SourceRoot,
		[Parameter(Mandatory)][string]$DestinationPath
	)

	Add-Type -AssemblyName System.IO.Compression
	$stream = [IO.File]::Open($DestinationPath, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::None)
	try {
		$archive = [IO.Compression.ZipArchive]::new($stream, [IO.Compression.ZipArchiveMode]::Create, $false)
		try {
			foreach ($file in Get-ChildItem -LiteralPath $SourceRoot -Recurse -File | Sort-Object FullName) {
				$relativePath = [IO.Path]::GetRelativePath($SourceRoot, $file.FullName).Replace('\', '/')
				$entry = $archive.CreateEntry($relativePath, [IO.Compression.CompressionLevel]::Optimal)
				$entry.LastWriteTime = [DateTimeOffset]::new(2000, 1, 1, 0, 0, 0, [TimeSpan]::Zero)
				$input = [IO.File]::OpenRead($file.FullName)
				$output = $entry.Open()
				try { $input.CopyTo($output) } finally { $output.Dispose(); $input.Dispose() }
			}
		}
		finally { $archive.Dispose() }
	}
	finally { $stream.Dispose() }
}

if ([string]::IsNullOrWhiteSpace($Version)) {
	$Version = (Get-Content -LiteralPath (Join-Path $repositoryRoot 'VERSION') -Raw).Trim()
}
$moduleManifest = Import-PowerShellDataFile -LiteralPath (Join-Path $repositoryRoot 'windows/cli/SuperpowerShell/SuperpowerShell.psd1')
if ([string]$moduleManifest.ModuleVersion -ne $Version) {
	throw "Package version ($Version) does not match the SPS module version ($($moduleManifest.ModuleVersion))."
}
if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
	$OutputDirectory = Join-Path $repositoryRoot 'output/build-windows-standalone-tools'
}
$outputRoot = [IO.Path]::GetFullPath($OutputDirectory)
$commands = @(Get-StandaloneCatalog)
# The catalog is discovered from source; release tests verify parity without a stale build-time count.
if ($commands.Count -eq 0) {
	throw 'The standalone catalog is empty; refusing to produce a package without tools.'
}

$artifactName = "superpower-shell-tools-$Version-windows-x64.zip"
$artifactPath = Join-Path $outputRoot $artifactName
if ($PlanOnly) {
	[pscustomobject]@{
		Version = $Version
		Architecture = 'windows-x64'
		ToolCount = $commands.Count
		RuntimeVersion = $runtimeVersion
		RuntimeArchiveUrl = $runtimeArchiveUrl
		RuntimeArchiveSha256 = $runtimeArchiveSha256
		ArtifactPath = $artifactPath
		SigningRequired = [bool]$RequireSignature
	}
	return
}
if ($RequireSignature -and [string]::IsNullOrWhiteSpace($SigningCertificateThumbprint)) {
	throw '-RequireSignature requires -SigningCertificateThumbprint.'
}

New-Item -ItemType Directory -Path $outputRoot -Force | Out-Null
$workRoot = Join-Path ([IO.Path]::GetTempPath()) "sps-standalone-$([Guid]::NewGuid().ToString('N'))"
$stagingRoot = Join-Path $workRoot 'package'
$launcherBuildRoot = Join-Path $workRoot 'launcher-build'
$catalogBuildPath = Join-Path $workRoot 'standalone-tools.cat'

try {
	New-Item -ItemType Directory -Path $stagingRoot, $launcherBuildRoot -Force | Out-Null

	if ([string]::IsNullOrWhiteSpace($PowerShellArchivePath)) {
		$cacheRoot = Join-Path $repositoryRoot 'output/cache'
		New-Item -ItemType Directory -Path $cacheRoot -Force | Out-Null
		$PowerShellArchivePath = Join-Path $cacheRoot $runtimeArchiveName
		if (-not (Test-Path -LiteralPath $PowerShellArchivePath -PathType Leaf)) {
			Invoke-WebRequest -Uri $runtimeArchiveUrl -OutFile $PowerShellArchivePath
		}
	}
	$PowerShellArchivePath = [IO.Path]::GetFullPath($PowerShellArchivePath)
	if (-not (Test-Path -LiteralPath $PowerShellArchivePath -PathType Leaf)) {
		throw "Portable PowerShell archive was not found: $PowerShellArchivePath"
	}
	$actualArchiveHash = (Get-FileHash -LiteralPath $PowerShellArchivePath -Algorithm SHA256).Hash.ToLowerInvariant()
	if ($actualArchiveHash -ne $runtimeArchiveSha256) {
		throw "Portable PowerShell archive SHA-256 mismatch. Expected $runtimeArchiveSha256; found $actualArchiveHash."
	}

	$launcherProject = Join-Path $PSScriptRoot 'standalone-launcher/standalone-launcher.vcxproj'
	$msbuildPath = Get-MsBuildPath
	$msbuildArguments = @(
		$launcherProject,
		'/t:Rebuild',
		'/p:Configuration=Release',
		'/p:Platform=x64',
		"/p:OutDir=$launcherBuildRoot\",
		"/p:IntDir=$(Join-Path $launcherBuildRoot 'obj')\",
		'/m',
		'/v:minimal'
	)
	& $msbuildPath @msbuildArguments
	if ($LASTEXITCODE -ne 0) { throw 'MSBuild failed to compile the standalone launcher.' }
	$launcherPath = Join-Path $launcherBuildRoot 'standalone-launcher.exe'
	if (-not (Test-Path -LiteralPath $launcherPath -PathType Leaf)) { throw 'MSBuild did not produce standalone-launcher.exe.' }

	$certificate = $null
	$signToolPath = $null
	$launcherSigned = $false
	if (-not [string]::IsNullOrWhiteSpace($SigningCertificateThumbprint)) {
		$certificate = Get-SigningCertificate -Thumbprint $SigningCertificateThumbprint
		$signToolPath = Get-SignToolPath
		Invoke-SignTool -SignToolPath $signToolPath -Thumbprint $certificate.Thumbprint -Path $launcherPath
		$launcherSigned = $true
	}

	$runtimeDestination = Join-Path $stagingRoot 'runtime/pwsh'
	New-Item -ItemType Directory -Path $runtimeDestination -Force | Out-Null
	Expand-Archive -LiteralPath $PowerShellArchivePath -DestinationPath $runtimeDestination -Force
	$runtimeExecutable = Join-Path $runtimeDestination 'pwsh.exe'
	if (-not (Test-Path -LiteralPath $runtimeExecutable -PathType Leaf)) { throw 'Portable PowerShell archive does not contain pwsh.exe at its root.' }
	$observedRuntimeVersion = (& $runtimeExecutable -NoLogo -NoProfile -Command '$PSVersionTable.PSVersion.ToString()').Trim()
	if ($LASTEXITCODE -ne 0 -or $observedRuntimeVersion -ne $runtimeVersion) {
		throw "Portable runtime version mismatch. Expected $runtimeVersion; found $observedRuntimeVersion."
	}
	$runtimeSignature = Get-AuthenticodeSignature -LiteralPath $runtimeExecutable
	if ($runtimeSignature.Status -ne 'Valid' -or $runtimeSignature.SignerCertificate.Subject -notmatch '(?i)Microsoft') {
		throw 'Portable PowerShell pwsh.exe must have a valid Microsoft Authenticode signature.'
	}

	Copy-Item -LiteralPath (Join-Path $repositoryRoot 'script-style') -Destination $stagingRoot -Recurse -Force
	foreach ($fileName in @('VERSION', 'README.md', 'CHANGELOG.md', 'LICENSE', 'THIRD-PARTY-NOTICES.md')) {
		Copy-Item -LiteralPath (Join-Path $repositoryRoot $fileName) -Destination $stagingRoot -Force
	}
	$packageDocumentation = Join-Path $stagingRoot 'docs'
	New-Item -ItemType Directory -Path $packageDocumentation -Force | Out-Null
	foreach ($fileName in @('standalone-tools.md', 'output-conventions.md', 'responsible-use.md', 'disclaimer.md')) {
		Copy-Item -LiteralPath (Join-Path $repositoryRoot "docs/$fileName") -Destination $packageDocumentation -Force
	}

	$peripheralDestination = Join-Path $stagingRoot 'windows/peripherals'
	New-Item -ItemType Directory -Path $peripheralDestination -Force | Out-Null
	Copy-Item -LiteralPath (Join-Path $repositoryRoot 'windows/peripherals/SuperpowerShell.Peripherals.psd1'), (Join-Path $repositoryRoot 'windows/peripherals/SuperpowerShell.Peripherals.psm1') -Destination $peripheralDestination -Force

	$launcherHash = (Get-FileHash -LiteralPath $launcherPath -Algorithm SHA256).Hash.ToLowerInvariant()
	$supportFiles = @(
		Get-ChildItem -LiteralPath (Join-Path $stagingRoot 'script-style') -Recurse -File
		Get-Item -LiteralPath (Join-Path $stagingRoot 'windows/peripherals/SuperpowerShell.Peripherals.psd1')
		Get-Item -LiteralPath (Join-Path $stagingRoot 'windows/peripherals/SuperpowerShell.Peripherals.psm1')
	) | Sort-Object FullName | ForEach-Object {
		[ordered]@{
			path = [IO.Path]::GetRelativePath($stagingRoot, $_.FullName).Replace('\', '/')
			sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
		}
	}
	$toolEntries = foreach ($command in $commands) {
		$scriptDestination = Join-Path $stagingRoot ($command.RelativeScriptPath -replace '/', [IO.Path]::DirectorySeparatorChar)
		$exeDestination = Join-Path $stagingRoot ($command.RelativeExePath -replace '/', [IO.Path]::DirectorySeparatorChar)
		New-Item -ItemType Directory -Path (Split-Path -Parent $scriptDestination) -Force | Out-Null
		Copy-Item -LiteralPath $command.SourcePath -Destination $scriptDestination -Force
		Copy-Item -LiteralPath $launcherPath -Destination $exeDestination -Force
		[ordered]@{
			name = $command.Name
			category = $command.Category
			version = $Version
			scriptPath = $command.RelativeScriptPath
			exePath = $command.RelativeExePath
			synopsis = $command.Synopsis
			parameters = @($command.Parameters)
			sourceSha256 = (Get-FileHash -LiteralPath $scriptDestination -Algorithm SHA256).Hash.ToLowerInvariant()
			launcherSha256 = $launcherHash
		}
	}

	$manifestPath = Join-Path $stagingRoot 'standalone-tools-manifest.json'
	$manifest = [ordered]@{
		schemaVersion = 1
		product = 'Superpower Shell Standalone Tools'
		version = $Version
		architecture = 'windows-x64'
		runtimeVersion = $runtimeVersion
		runtimeArchiveUrl = $runtimeArchiveUrl
		runtimeArchiveSha256 = $runtimeArchiveSha256
		runtimeExecutableSha256 = (Get-FileHash -LiteralPath $runtimeExecutable -Algorithm SHA256).Hash.ToLowerInvariant()
		toolCount = $commands.Count
		catalogPath = 'standalone-tools.cat'
		launcherSigned = $launcherSigned
		catalogSigned = $launcherSigned
		releaseReady = $launcherSigned
		signerSubject = if ($certificate) { $certificate.Subject } else { $null }
		signerThumbprint = if ($certificate) { $certificate.Thumbprint } else { $null }
		supportFiles = @($supportFiles)
		tools = @($toolEntries)
	}
	$manifest | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $manifestPath -Encoding utf8

	New-FileCatalog -Path $stagingRoot -CatalogFilePath $catalogBuildPath -CatalogVersion 2.0 | Out-Null
	$catalogStatus = Test-FileCatalog -Path $stagingRoot -CatalogFilePath $catalogBuildPath
	if ([string]$catalogStatus -ne 'Valid') { throw "Generated package catalog failed validation: $catalogStatus" }
	if ($launcherSigned) {
		Invoke-SignTool -SignToolPath $signToolPath -Thumbprint $certificate.Thumbprint -Path $catalogBuildPath
	}
	Copy-Item -LiteralPath $catalogBuildPath -Destination (Join-Path $stagingRoot 'standalone-tools.cat') -Force

	foreach ($entry in $toolEntries) {
		$exePath = Join-Path $stagingRoot ($entry.exePath -replace '/', [IO.Path]::DirectorySeparatorChar)
		if ((Get-FileHash -LiteralPath $exePath -Algorithm SHA256).Hash.ToLowerInvariant() -ne $entry.launcherSha256) {
			throw "Launcher copy hash mismatch: $($entry.exePath)"
		}
		if ($launcherSigned) {
			& $signToolPath verify /pa /all $exePath | Out-Null
			if ($LASTEXITCODE -ne 0) { throw "Launcher copy signature verification failed: $($entry.exePath)" }
		}
	}

	if (Test-Path -LiteralPath $artifactPath -PathType Leaf) { Remove-Item -LiteralPath $artifactPath -Force }
	if (Test-Path -LiteralPath "$artifactPath.sha256" -PathType Leaf) { Remove-Item -LiteralPath "$artifactPath.sha256" -Force }
	New-DeterministicZip -SourceRoot $stagingRoot -DestinationPath $artifactPath
	$artifactHash = (Get-FileHash -LiteralPath $artifactPath -Algorithm SHA256).Hash.ToLowerInvariant()
	"$artifactHash  $artifactName" | Set-Content -LiteralPath "$artifactPath.sha256" -Encoding ascii

	[pscustomobject]@{
		ArtifactPath = $artifactPath
		ChecksumPath = "$artifactPath.sha256"
		Sha256 = $artifactHash
		ToolCount = $commands.Count
		RuntimeVersion = $runtimeVersion
		ReleaseReady = $launcherSigned
		SignerSubject = if ($certificate) { $certificate.Subject } else { $null }
		SignerThumbprint = if ($certificate) { $certificate.Thumbprint } else { $null }
	}
}
finally {
	if (Test-Path -LiteralPath $workRoot -PathType Container) {
		Remove-Item -LiteralPath $workRoot -Recurse -Force
	}
}
