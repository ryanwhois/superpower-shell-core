<#
.SYNOPSIS
    PowerShell module behind the sps command-line interface.
.DESCRIPTION
    Discovers every Windows toolkit script, presents a branded command surface,
    and forwards original PowerShell arguments to the selected script.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'SuperpowerShellConsole.psm1') -Force -Scope Local

$script:SpsManifestPath = Join-Path $PSScriptRoot 'SuperpowerShell.psd1'
$script:SpsManifest = Import-PowerShellDataFile -LiteralPath $script:SpsManifestPath
$script:SpsVersion = [string]$script:SpsManifest.ModuleVersion
$script:SpsCatalog = $null
$script:SpsCatalogContext = $null

function Get-SpsToolkitRoot {
	[CmdletBinding()]
	param()

	$candidates = [Collections.Generic.List[string]]::new()
	if ($env:SPS_TOOLKIT_ROOT) {
		$candidates.Add($env:SPS_TOOLKIT_ROOT)
	}

	$configPath = Join-Path $PSScriptRoot 'sps.config.psd1'
	if (Test-Path -LiteralPath $configPath -PathType Leaf) {
		$configuration = Import-PowerShellDataFile -LiteralPath $configPath
		if ($configuration.ToolkitRoot) {
			$candidates.Add([string]$configuration.ToolkitRoot)
		}
	}

	$candidates.Add([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..')))

	foreach ($candidate in $candidates) {
		$resolvedCandidate = [IO.Path]::GetFullPath($candidate)
		if (
			(Test-Path -LiteralPath (Join-Path $resolvedCandidate 'windows') -PathType Container) -and
			(Test-Path -LiteralPath (Join-Path $resolvedCandidate 'script-style/tool-runtime.ps1') -PathType Leaf)
		) {
			return $resolvedCandidate
		}
	}

	throw 'The Superpower Shell toolkit root could not be found. Reinstall SPS or set SPS_TOOLKIT_ROOT.'
}

function Get-SpsSynopsis {
	[CmdletBinding()]
	param([Parameter(Mandatory)][string]$Path)

	$content = Get-Content -LiteralPath $Path -Raw
	$match = [regex]::Match($content, '(?ms)\.SYNOPSIS\s*(?<synopsis>.*?)(?=\r?\n\s*\.(?:DESCRIPTION|PARAMETER|EXAMPLE|INPUTS|OUTPUTS|NOTES)|\r?\n\s*#>)')
	if (-not $match.Success) {
		return 'No synopsis is available.'
	}

	return (($match.Groups['synopsis'].Value -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) -join ' ')
}

function Get-SpsCommandCatalog {
	[CmdletBinding()]
	param([switch]$Refresh)

	$toolkitRoot = Get-SpsToolkitRoot
	$distribution = Test-Path -LiteralPath (Join-Path $toolkitRoot '.sps-core-distribution')
	$context = @{
		CoreRoot = $toolkitRoot
		ExtensionRoot = [string]$env:SPS_EXTENSION_ROOT
		PackageRoot = [string]$env:SPS_PACKAGED_ROOT
		Distribution = $distribution
	}
	if ($script:SpsCatalogContext -and -not $Refresh -and
		$script:SpsCatalogContext.CoreRoot -ceq $context.CoreRoot -and
		$script:SpsCatalogContext.ExtensionRoot -ceq $context.ExtensionRoot -and
		$script:SpsCatalogContext.PackageRoot -ceq $context.PackageRoot -and
		$script:SpsCatalogContext.Distribution -eq $distribution) {
		return $script:SpsCatalog
	}
	$sources = @([pscustomobject]@{ Id = 'core'; Root = $toolkitRoot; WindowsRoot = Join-Path $toolkitRoot 'windows' })
	if (-not [string]::IsNullOrWhiteSpace($env:SPS_EXTENSION_ROOT) -and [string]::IsNullOrWhiteSpace($env:SPS_PACKAGED_ROOT) -and -not $distribution) {
		. (Join-Path $toolkitRoot 'script-style/extension-runtime.ps1')
		$sources += Get-SpsSourceExtension -CoreRoot $toolkitRoot
	}
	$commands = foreach ($source in $sources) {
		$windowsRoot = $source.WindowsRoot
		foreach ($file in Get-ChildItem -LiteralPath $windowsRoot -Recurse -File -Filter '*.ps1') {
		$relativePath = [IO.Path]::GetRelativePath($windowsRoot, $file.FullName)
		if ($relativePath -match '^(?i:cli|ui)[\\/]') {
			continue
		}
		if ($source.Id -eq 'core' -and $relativePath -match '^(?i:purple|_restricted_red)[\\/]') { continue }

		$tokens = $null
		$parseErrors = $null
		$ast = [Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$parseErrors)
		[string[]]$parameterNames = if ($parseErrors.Count -eq 0 -and $ast.ParamBlock) {
			@($ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
		}
		else {
			@()
		}
		$metadata = Get-SpsStaticCommandDescriptor -Ast $ast -HasParseErrors ($parseErrors.Count -gt 0)

		[pscustomobject]@{
			Name         = $file.BaseName
			Category     = Split-Path -Leaf $file.DirectoryName
			Synopsis     = Get-SpsSynopsis -Path $file.FullName
			Parameters   = $parameterNames
			ParameterDetails = @($metadata.ParameterDetails)
			SupportsShouldProcess = $metadata.SupportsShouldProcess
			RelativePath = $relativePath.Replace('\', '/')
			Path         = $file.FullName
			Source       = $source.Id
			SourceRoot   = $source.Root
		}
		}
	}

	$duplicates = $commands | Group-Object Name | Where-Object Count -GT 1
	if ($duplicates) {
		throw "SPS command names must be unique. Duplicates: $($duplicates.Name -join ', ')"
	}

	$script:SpsCatalog = @($commands | Sort-Object Category, Name)
	$script:SpsCatalogContext = $context
	return $script:SpsCatalog
}

function Get-SpsStaticCommandDescriptor {
	<#
    .SYNOPSIS
        Read guided-input metadata without importing or executing a discovered script.
    .DESCRIPTION
        Only the top-level AST and comment help are inspected. Defaults remain source
        text; dynamic validation and parameter-set binding remain PowerShell's job.
    #>
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)][Management.Automation.Language.ScriptBlockAst]$Ast,
		[bool]$HasParseErrors
	)

	$details = @()
	$supportsShouldProcess = $false
	if (-not $HasParseErrors -and $Ast.ParamBlock) {
		$helpContent = $Ast.GetHelpContent()
		foreach ($attribute in $Ast.ParamBlock.Attributes) {
			if ($attribute.TypeName.FullName -notmatch '^(?:System\.Management\.Automation\.)?CmdletBinding(?:Attribute)?$') { continue }
			foreach ($argument in $attribute.NamedArguments) {
				if ($argument.ArgumentName -ieq 'SupportsShouldProcess') {
					$supportsShouldProcess = $argument.ExpressionOmitted -or $argument.Argument.Extent.Text.Trim() -ieq '$true'
				}
			}
		}

		$details = @(foreach ($parameter in $Ast.ParamBlock.Parameters) {
			$typeName = 'object'
			$isMandatory = $false
			$allowedValues = @()
			$sets = @()
			$requiredSets = @()
			foreach ($attribute in $parameter.Attributes) {
				if ($attribute -is [Management.Automation.Language.TypeConstraintAst]) {
					$typeName = $attribute.TypeName.FullName
					continue
				}
				if ($attribute.TypeName.FullName -match '^(?:System\.Management\.Automation\.)?ValidateSet(?:Attribute)?$') {
					# A dynamic ValidateSet generator is intentionally not instantiated.
					$allowedValues = @($attribute.PositionalArguments | Where-Object { $_ -is [Management.Automation.Language.StringConstantExpressionAst] } | ForEach-Object { $_.Value })
				}
				if ($attribute.TypeName.FullName -match '^(?:System\.Management\.Automation\.)?Parameter(?:Attribute)?$') {
					$mandatory = $false
					$allSets = $true
					$setName = $null
					foreach ($argument in $attribute.NamedArguments) {
						if ($argument.ArgumentName -ieq 'Mandatory') {
							$mandatory = $argument.ExpressionOmitted -or $argument.Argument.Extent.Text.Trim() -ieq '$true'
						}
						if ($argument.ArgumentName -ieq 'ParameterSetName') {
							if ($argument.Argument -is [Management.Automation.Language.StringConstantExpressionAst]) { $setName = $argument.Argument.Value }
							$allSets = $argument.Argument -is [Management.Automation.Language.StringConstantExpressionAst] -and $argument.Argument.Value -eq '__AllParameterSets'
						}
					}
					if ($setName -and -not $allSets) { $sets += $setName; if ($mandatory) { $requiredSets += $setName } }
					$isMandatory = $isMandatory -or ($mandatory -and $allSets)
				}
			}
			$name = $parameter.Name.VariablePath.UserPath
			$fileExtension = switch -Regex ($name) {
				'(Json|Csv|Html|Xml|Yaml|Yml|Txt)(?:File|Path)?$' { '.' + $Matches[1].ToLowerInvariant() }
				'Markdown(?:File|Path)?$' { '.md' }
				default { '' }
			}
			$helpKey = $name.ToUpperInvariant()
			$description = if ($helpContent -and $helpContent.Parameters.ContainsKey($helpKey)) { [string]$helpContent.Parameters[$helpKey] } else { '' }
			if (!$fileExtension -and $name -match 'Manifest$' -and $description -match '\.json file\b') { $fileExtension = '.json' }
			[pscustomobject]@{
				Name = $name
				TypeName = $typeName
				IsSwitch = $typeName -match '^(?:switch|(?:System\.Management\.Automation\.)?SwitchParameter)$'
				IsMandatory = $isMandatory
				ParameterSets = $sets
				RequiredInSets = $requiredSets
				IsArray = $typeName.EndsWith('[]')
				FileExtension = $fileExtension
				PathKind = if ($typeName -match 'DirectoryInfo' -or $name -match 'Directory$') { 'Directory' } elseif ($fileExtension -or $typeName -match 'FileInfo' -or $name -match '(?:File|Json|Csv|Manifest)$') { 'File' } else { '' }
				ValidateSet = @($allowedValues)
				Description = ($description.Trim() -replace '\s+', ' ')
				DefaultValue = if ($parameter.DefaultValue) { $parameter.DefaultValue.Extent.Text } else { '' }
			}
		})
	}
	return [pscustomobject]@{ ParameterDetails = @($details); SupportsShouldProcess = $supportsShouldProcess }
}

function Resolve-SpsCommand {
	[CmdletBinding()]
	param([Parameter(Mandatory)][string]$Name)

	$normalized = $Name.Trim() -replace '\.ps1$', '' -replace '\\', '/'
	$catalog = Get-SpsCommandCatalog
	# Capture the entire conditional's output: an empty branch otherwise becomes
	# null after pipeline enumeration, even when that branch contains @(...).
	$commandMatches = @(if ($normalized.Contains('/')) {
		$category, $commandName = $normalized.Split('/', 2)
		@($catalog | Where-Object { $_.Category -ieq $category -and $_.Name -ieq $commandName })
	}
	else {
		@($catalog | Where-Object { $_.Name -ieq $normalized })
	})

	if ($commandMatches.Count -eq 1) {
		return $commandMatches[0]
	}

	return $null
}

function Get-SpsUpdateCachePath {
	[CmdletBinding()]
	param()

	if ($env:SPS_UPDATE_CACHE_PATH) {
		return [IO.Path]::GetFullPath($env:SPS_UPDATE_CACHE_PATH)
	}

	$stateRoot = if ($env:LOCALAPPDATA) {
		Join-Path $env:LOCALAPPDATA 'Superpower Shell/Superpower Shell'
	}
	else {
		Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Superpower Shell/Superpower Shell'
	}
	return Join-Path $stateRoot 'update-status.json'
}

function ConvertTo-SpsComparableVersion {
	[CmdletBinding()]
	param([Parameter(Mandatory)][string]$Version)

	$normalized = ($Version.Trim() -replace '^[vV]', '') -replace '[-+].*$', ''
	try {
		return [version]$normalized
	}
	catch {
		return $null
	}
}

function New-SpsUpdateStatus {
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)][string]$State,
		[string]$LatestVersion,
		[string]$ReleaseUrl,
		[string]$CheckedAt,
		[string]$Message,
		[string]$Source = 'Live'
	)

	return [pscustomobject]@{
		CurrentVersion  = $script:SpsVersion
		LatestVersion   = $LatestVersion
		State           = $State
		UpdateAvailable = $State -eq 'UpdateAvailable'
		ReleaseUrl      = $ReleaseUrl
		CheckedAt       = $CheckedAt
		Source          = $Source
		Message         = $Message
	}
}

function Get-SpsUpdateStatus {
	<#
    .SYNOPSIS
        Resolve the current SPS release status from cache or GitHub.
    .DESCRIPTION
        Uses a short-lived local cache to avoid a network request on every CLI
        launch. Network and malformed-release failures return a non-fatal status
        object so command discovery remains available offline.
    #>
	[CmdletBinding()]
	param([switch]$Refresh)

	if ($env:SPS_DISABLE_UPDATE_CHECK -match '^(?i:1|true|yes)$') {
		return New-SpsUpdateStatus -State 'Disabled' -Message 'Automatic update checks are disabled.' -Source 'Environment'
	}

	$updateSettings = $script:SpsManifest.PrivateData.SpsUpdate
	$apiUri = if ($env:SPS_UPDATE_API_URI) { $env:SPS_UPDATE_API_URI } else { [string]$updateSettings.ApiUri }
	$cacheHours = if ($updateSettings.CacheHours) { [int]$updateSettings.CacheHours } else { 24 }
	$cachePath = Get-SpsUpdateCachePath
	$hasher = [Security.Cryptography.SHA256]::Create()
	try { $endpointKey = [Convert]::ToBase64String($hasher.ComputeHash([Text.Encoding]::UTF8.GetBytes($apiUri))) }
	finally { $hasher.Dispose() }

	# Cached Status Resolution
	# A valid recent cache keeps the default dashboard responsive and usable
	# without requiring network access on every invocation.
	if (-not $Refresh -and (Test-Path -LiteralPath $cachePath -PathType Leaf)) {
		try {
			$cached = Get-Content -LiteralPath $cachePath -Raw | ConvertFrom-Json
			$checkedAt = if ($cached.CheckedAt -is [DateTime] -or $cached.CheckedAt -is [DateTimeOffset]) {
				[DateTimeOffset]$cached.CheckedAt
			}
			else {
				[DateTimeOffset]::ParseExact(
					[string]$cached.CheckedAt,
					'o',
					[Globalization.CultureInfo]::InvariantCulture,
					[Globalization.DateTimeStyles]::RoundtripKind
				)
			}
			$effectiveCacheHours = if ([string]$cached.State -eq 'Unavailable') { 1 } else { $cacheHours }
			if ($cached.EndpointKey -ceq $endpointKey -and $cached.CurrentVersion -eq $script:SpsVersion -and
				$checkedAt -gt [DateTimeOffset]::UtcNow.AddHours(-$effectiveCacheHours)) {
				return New-SpsUpdateStatus `
					-State ([string]$cached.State) `
					-LatestVersion ([string]$cached.LatestVersion) `
					-ReleaseUrl ([string]$cached.ReleaseUrl) `
					-CheckedAt $checkedAt.ToString('o') `
					-Message ([string]$cached.Message) `
					-Source 'Cache'
			}
		}
		catch {
			Write-Verbose "Ignoring unreadable SPS update cache at '$cachePath': $($_.Exception.Message)"
		}
	}

	if ([string]::IsNullOrWhiteSpace($apiUri)) {
		return New-SpsUpdateStatus -State 'Unavailable' -Message 'No update service is configured.' -Source 'Configuration'
	}

	try {
		$release = Invoke-RestMethod -Uri $apiUri -Headers @{ 'User-Agent' = "Superpower-Shell/$script:SpsVersion" } -TimeoutSec 5 -ErrorAction Stop
		$latestVersion = [string]$release.tag_name
		$currentComparable = ConvertTo-SpsComparableVersion -Version $script:SpsVersion
		$latestComparable = ConvertTo-SpsComparableVersion -Version $latestVersion
		if (-not $latestComparable) {
			throw "The update service returned an invalid release version '$latestVersion'."
		}

		$state = if ($currentComparable -and $latestComparable -gt $currentComparable) { 'UpdateAvailable' } else { 'Current' }
		$message = if ($state -eq 'UpdateAvailable') { "Version $latestVersion is available." } else { 'This installation is current.' }
		$status = New-SpsUpdateStatus `
			-State $state `
			-LatestVersion $latestVersion `
			-ReleaseUrl ([string]$release.html_url) `
			-CheckedAt ([DateTimeOffset]::UtcNow.ToString('o')) `
			-Message $message

		# Update Cache Persistence
		$cacheDirectory = Split-Path -Parent $cachePath
		if ($cacheDirectory -and -not (Test-Path -LiteralPath $cacheDirectory -PathType Container)) {
			New-Item -ItemType Directory -Path $cacheDirectory -Force | Out-Null
		}
		$status | Select-Object *, @{ Name = 'EndpointKey'; Expression = { $endpointKey } } | ConvertTo-Json | Set-Content -LiteralPath $cachePath -Encoding utf8
		return $status
	}
	catch {
		$response = $_.Exception.PSObject.Properties['Response']
		$notFound = $response -and $response.Value -and [int]$response.Value.StatusCode -eq 404 -and $apiUri -eq [string]$updateSettings.ApiUri
		$message = if ($notFound) { 'No published SPS release is available yet.' } else { "Update check unavailable: $($_.Exception.Message)" }
		$state = if ($notFound) { 'NoPublishedRelease' } else { 'Unavailable' }
		$status = New-SpsUpdateStatus -State $state -Message $message -CheckedAt ([DateTimeOffset]::UtcNow.ToString('o'))
		try {
			$cacheDirectory = Split-Path -Parent $cachePath
			if ($cacheDirectory -and -not (Test-Path -LiteralPath $cacheDirectory -PathType Container)) {
				New-Item -ItemType Directory -Path $cacheDirectory -Force | Out-Null
			}
			$status | Select-Object *, @{ Name = 'EndpointKey'; Expression = { $endpointKey } } | ConvertTo-Json | Set-Content -LiteralPath $cachePath -Encoding utf8
		}
		catch {
			Write-Verbose "Could not persist SPS update failure status: $($_.Exception.Message)"
		}
		return $status
	}
}

function Get-SpsConsoleWidth {
	[CmdletBinding()]
	param()

	try {
		return [Math]::Max(80, [Math]::Min(160, [Console]::WindowWidth))
	}
	catch {
		return 100
	}
}

function Show-SpsUsage {
	[CmdletBinding()]
	param([switch]$IncludeBanner)

	if ($IncludeBanner) {
		Write-SpsBanner
	}

	Write-SpsSection -Title 'Usage'
	Write-SpsText -Text '  sps <command> [PowerShell arguments]' -Color White
	Write-SpsText -Text '  sps run <command> [PowerShell arguments]' -Color White
	Write-SpsText -Text '  sps <category>/<command> [PowerShell arguments]' -Color White

	Write-SpsSection -Title 'Explore'
	Write-SpsText -Text '  sps list [category]      List available tools' -Color Gray
	Write-SpsText -Text '  sps search <text>        Search names and descriptions' -Color Gray
	Write-SpsText -Text '  sps help <command>       Show native PowerShell help' -Color Gray
	Write-SpsText -Text '  sps categories           List command categories' -Color Gray
	Write-SpsText -Text '  sps status               Show version and installation status' -Color Gray
	Write-SpsText -Text '  sps update               Refresh the release check' -Color Gray
	Write-SpsText -Text '  sps doctor               Check this installation' -Color Gray
	Write-SpsText -Text '  sps uninstall            Remove this installation' -Color Gray

	Write-SpsSection -Title 'Examples'
	Write-SpsText -Text '  sps get-system-info' -Color Blue
	Write-SpsText -Text '  sps system/get-system-info -OutputCsv .\output\host.csv' -Color Blue
	Write-SpsText -Text '  sps run test-dns -Hosts about.whoisryan.chatgpt.site' -Color Blue
	Write-Host ''
}

function Write-SpsUpdateStatus {
	[CmdletBinding()]
	param([Parameter(Mandatory)][object]$Status)

	$level = switch ($Status.State) {
		'Current' { 'Success' }
		'UpdateAvailable' { 'Warning' }
		'Disabled' { 'Muted' }
		default { 'Muted' }
	}
	Write-SpsStatus -Level $level -Message $(
		if ($Status.State -eq 'UpdateAvailable') {
			"Update available: $($Status.LatestVersion) (installed: $($Status.CurrentVersion))"
		}
		elseif ($Status.State -eq 'Current') {
			"Version $($Status.CurrentVersion) is current"
		}
		else {
			"Version $($Status.CurrentVersion); $($Status.Message)"
		}
	)
	if ($Status.UpdateAvailable -and $Status.ReleaseUrl) {
		Write-SpsStatus -Level Muted -Message "Release: $($Status.ReleaseUrl)"
	}
}

function Show-SpsStatus {
	[CmdletBinding()]
	param(
		[switch]$Refresh,
		[switch]$AsJson,
		[switch]$IncludeCatalog
	)

	$updateStatus = Get-SpsUpdateStatus -Refresh:$Refresh
	$catalog = @(if ($IncludeCatalog -or $AsJson) { Get-SpsCommandCatalog })
	$toolkitRoot = try { Get-SpsToolkitRoot } catch { $null }
	$status = [pscustomobject]@{
		Version       = $script:SpsVersion
		Update        = $updateStatus
		ToolkitRoot   = $toolkitRoot
		ModuleRoot    = $PSScriptRoot
		CommandCount  = if ($catalog.Count) { $catalog.Count } else { $null }
		CategoryCount = if ($catalog.Count) { @($catalog.Category | Sort-Object -Unique).Count } else { $null }
	}

	if ($AsJson) {
		$status | ConvertTo-Json -Depth 5
		return
	}

	Write-SpsBanner -Compact
	Write-SpsSection -Title 'SPS Status'
	Write-SpsUpdateStatus -Status $updateStatus
	if ($toolkitRoot) {
		Write-SpsStatus -Level Info -Message "Toolkit: $toolkitRoot"
	}
	Write-SpsStatus -Level Muted -Message "Module: $PSScriptRoot"
	if ($catalog.Count) {
		Write-SpsStatus -Level Info -Message "$($catalog.Count) commands across $(@($catalog.Category | Sort-Object -Unique).Count) categories"
	}
	if ($updateStatus.UpdateAvailable) {
		Write-SpsStatus -Level Info -Message 'Open the release link above for upgrade instructions.'
	}
}

function Show-SpsDashboard {
	[CmdletBinding()]
	param()

	$catalog = @(Invoke-SpsProgressBar -Message 'Loading Windows command catalog' -Action { Get-SpsCommandCatalog })
	$categoryGroups = @($catalog | Group-Object Category | Sort-Object Name)
	$updateStatus = Get-SpsUpdateStatus

	Write-SpsBanner
	Write-SpsSection -Title 'Status'
	Write-SpsUpdateStatus -Status $updateStatus
	Write-SpsStatus -Level Info -Message ('{0} commands across {1} categories' -f $catalog.Count, $categoryGroups.Count)

	Write-SpsSection -Title 'Browse by Category'
	$column = 0
	foreach ($group in $categoryGroups) {
		Write-SpsText -Text ('  {0,-14} {1,3}' -f $group.Name, $group.Count) -Color $(if ($column % 2 -eq 0) { 'Blue' } else { 'DarkBlue' }) -NoNewline
		$column++
		if ($column % 3 -eq 0) { Write-Host '' }
	}
	if ($column % 3 -ne 0) { Write-Host '' }

	Write-SpsSection -Title 'Fast Paths'
	Write-SpsText -Text '  sps list <category>      Browse tools in one area' -Color Gray
	Write-SpsText -Text '  sps search <text>        Find tools by name or purpose' -Color Gray
	Write-SpsText -Text '  sps help <command>       Review parameters and examples' -Color Gray
	Write-SpsText -Text '  sps <command> [args]     Run a tool directly' -Color Gray
	Write-SpsText -Text '  sps status               Inspect version and installation' -Color Gray

	Write-SpsSection -Title 'Common Starting Points'
	Write-SpsText -Text '  sps get-system-info' -Color Blue
	Write-SpsText -Text '  sps run-windows-quick-triage' -Color Blue
	Write-SpsText -Text '  sps search firewall' -Color Blue
	Write-Host ''
}

function Show-SpsCategory {
	[CmdletBinding()]
	param([switch]$AsJson)

	$groups = @(Get-SpsCommandCatalog | Group-Object Category | Sort-Object Name)
	if ($AsJson) {
		ConvertTo-Json -InputObject @($groups | ForEach-Object { [pscustomobject]@{ Category = $_.Name; CommandCount = $_.Count } })
		return
	}

	Write-SpsBanner -Compact
	Write-SpsSection -Title 'Command Categories'
	$groups | ForEach-Object {
		Write-SpsText -Text ('  {0,-16}' -f $_.Name) -Color Blue -NoNewline
		Write-SpsText -Text ('{0,3} tools  ' -f $_.Count) -Color Gray -NoNewline
		Write-SpsText -Text ('sps list {0}' -f $_.Name) -Color DarkGray
	}
	Write-Host ''
}

function Show-SpsCommandList {
	[CmdletBinding()]
	param(
		[string]$Category,
		[switch]$AsJson
	)

	$commands = @(Get-SpsCommandCatalog)
	if ($Category) {
		$commands = @($commands | Where-Object Category -IEQ $Category)
		if ($commands.Count -eq 0) {
			throw "Unknown category '$Category'. Run 'sps categories' to see valid categories."
		}
	}

	if ($AsJson) {
		ConvertTo-Json -InputObject @($commands | Select-Object Name, Category, Synopsis, Parameters, ParameterDetails, SupportsShouldProcess, RelativePath, Source, SourceRoot) -Depth 6
		return
	}

	Write-SpsBanner -Compact
	Write-SpsSection -Title $(if ($Category) { "$Category Commands" } else { 'All Commands' })
	$width = Get-SpsConsoleWidth
	$descriptionWidth = [Math]::Max(28, $width - 43)
	foreach ($command in $commands) {
		$synopsis = $command.Synopsis
		if ($synopsis.Length -gt $descriptionWidth) {
			$synopsis = $synopsis.Substring(0, $descriptionWidth - 3) + '...'
		}

		Write-SpsText -Text ('  {0,-14}' -f $command.Category) -Color Blue -NoNewline
		Write-SpsText -Text ('{0,-30}' -f $command.Name) -Color White -NoNewline
		Write-SpsText -Text $synopsis -Color DarkGray
	}

	Write-Host ''
	Write-SpsStatus -Level Muted -Message ("{0} command(s). Use 'sps help <command>' for parameters." -f $commands.Count)
}

function Search-SpsCommand {
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)][string]$Query,
		[switch]$AsJson
	)

	$searchMatches = @(
		Get-SpsCommandCatalog | Where-Object {
			$_.Name -like "*$Query*" -or $_.Category -like "*$Query*" -or $_.Synopsis -like "*$Query*"
		}
	)

	if ($AsJson) {
		ConvertTo-Json -InputObject @($searchMatches | Select-Object Name, Category, Synopsis, Parameters, ParameterDetails, SupportsShouldProcess, RelativePath, Source, SourceRoot) -Depth 6
		return
	}

	Write-SpsBanner -Compact
	Write-SpsSection -Title "Search: $Query"
	if ($searchMatches.Count -eq 0) {
		Write-SpsStatus -Level Warning -Message 'No matching commands were found.'
		return
	}

	foreach ($command in $searchMatches) {
		Write-SpsText -Text ('  {0}/{1}' -f $command.Category, $command.Name) -Color Blue
		Write-SpsText -Text ('    {0}' -f $command.Synopsis) -Color DarkGray
	}
}

function Show-SpsCommandHelp {
	[CmdletBinding()]
	param([string]$CommandName)

	if (-not $CommandName) {
		Show-SpsUsage -IncludeBanner
		return
	}

	$command = Resolve-SpsCommand -Name $CommandName
	if (-not $command) {
		throw "Unknown SPS command '$CommandName'. Run 'sps search $CommandName' to find a tool."
	}

	Write-SpsBanner -Compact
	Write-SpsSection -Title ('{0}/{1}' -f $command.Category, $command.Name)
	Write-SpsText -Text $command.Synopsis -Color Gray
	Write-SpsStatus -Level Muted -Message $command.RelativePath
	Write-Host ''
	Get-Help -Name $command.Path -Full
}

function Test-SpsInstallation {
	[CmdletBinding()]
	param()

	Write-SpsBanner -Compact
	Write-SpsSection -Title 'Installation Doctor'
	$checks = [Collections.Generic.List[object]]::new()

	$checks.Add([pscustomobject]@{ Name = 'PowerShell 7 or newer'; Passed = $PSVersionTable.PSVersion.Major -ge 7; Detail = $PSVersionTable.PSVersion.ToString() })
	try {
		$root = Get-SpsToolkitRoot
		$checks.Add([pscustomobject]@{ Name = 'Toolkit root'; Passed = $true; Detail = $root })
	}
	catch {
		$checks.Add([pscustomobject]@{ Name = 'Toolkit root'; Passed = $false; Detail = $_.Exception.Message })
	}

	try {
		$commands = @(Get-SpsCommandCatalog -Refresh)
		$checks.Add([pscustomobject]@{ Name = 'Windows command catalog'; Passed = $commands.Count -gt 0; Detail = "$($commands.Count) commands" })
	}
	catch {
		$checks.Add([pscustomobject]@{ Name = 'Windows command catalog'; Passed = $false; Detail = $_.Exception.Message })
	}

	$updateStatus = Get-SpsUpdateStatus
	$checks.Add([pscustomobject]@{
			Name   = 'Release status'
			Passed = $updateStatus.State -in @('Current', 'UpdateAvailable', 'NoPublishedRelease', 'Disabled')
			Detail = if ($updateStatus.State -eq 'UpdateAvailable') { "Update $($updateStatus.LatestVersion) available" } else { $updateStatus.Message }
		})
	$isAdministrator = if ($IsWindows) {
		$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
		$principal = [Security.Principal.WindowsPrincipal]::new($identity)
		$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
	}
	else {
		$false
	}
	$checks.Add([pscustomobject]@{ Name = 'Elevated session'; Passed = $isAdministrator; Detail = $(if ($isAdministrator) { 'Administrator' } else { 'Optional; some tools require elevation' }) })

	foreach ($check in $checks) {
		Write-SpsStatus -Level $(if ($check.Passed) { 'Success' } elseif ($check.Name -in @('Elevated session', 'Release status')) { 'Warning' } else { 'Error' }) -Message ('{0}: {1}' -f $check.Name, $check.Detail)
	}

	if (@($checks | Where-Object { -not $_.Passed -and $_.Name -notin @('Elevated session', 'Release status') }).Count -gt 0) {
		throw 'SPS doctor found one or more installation problems.'
	}
}

function Uninstall-SpsInstallation {
	<#
    .SYNOPSIS
        Remove the current SPS installation.
    .DESCRIPTION
        Removes the installed module version and, when installation metadata
        marks it as managed, the deployed toolkit payload. External toolkit
        roots registered with SkipToolkitCopy are preserved.
    .PARAMETER AssumeYes
        Skip the interactive removal confirmation.
    .PARAMETER KeepToolkit
        Remove the PowerShell module while preserving the toolkit payload.
    .PARAMETER WhatIf
        Display the paths that would be removed without changing them.
    #>
	[CmdletBinding()]
	param(
		[switch]$AssumeYes,
		[switch]$KeepToolkit,
		[switch]$WhatIf
	)

	$configPath = Join-Path $PSScriptRoot 'sps.config.psd1'
	if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
		throw 'This SPS module is running from a source or portable layout without installation metadata. No files were removed.'
	}

	$configuration = Import-PowerShellDataFile -LiteralPath $configPath
	$moduleVersionRoot = [IO.Path]::GetFullPath($PSScriptRoot)
	$toolkitRoot = if ($configuration.ToolkitRoot) { [IO.Path]::GetFullPath([string]$configuration.ToolkitRoot) } else { $null }
	$managedToolkit = $configuration.ContainsKey('ManagedToolkit') -and [bool]$configuration.ManagedToolkit
	$removeToolkit = $managedToolkit -and -not $KeepToolkit -and $toolkitRoot

	Write-SpsBanner -Compact
	Write-SpsSection -Title 'Uninstallation Plan'
	Write-SpsStatus -Level Info -Message "Module: $moduleVersionRoot"
	if ($removeToolkit) {
		Write-SpsStatus -Level Info -Message "Toolkit: $toolkitRoot"
	}
	elseif ($toolkitRoot) {
		Write-SpsStatus -Level Warning -Message "Toolkit preserved: $toolkitRoot"
	}

	if ($WhatIf) {
		Write-SpsStatus -Level Warning -Message 'Preview only; no files were changed.'
		return
	}

	if (-not $AssumeYes) {
		$answer = Read-Host 'Remove this SPS installation? Type YES to continue'
		if ($answer -cne 'YES') {
			Write-SpsStatus -Level Warning -Message 'Uninstallation cancelled.'
			return
		}
	}

	Import-Module (Join-Path $moduleVersionRoot 'InstallOwnership.psm1') -Scope Local -Force
    Invoke-SpsInstallTransaction {
        param($transaction)
        if ($removeToolkit) {
            Remove-SpsOwnedPayload $transaction $toolkitRoot $moduleVersionRoot
        }
        Remove-SpsOwnedPayload $transaction $moduleVersionRoot $moduleVersionRoot
    }

    Write-SpsStatus -Level Success -Message 'SPS was uninstalled successfully.'
	Write-SpsStatus -Level Muted -Message 'Open a new PowerShell session to clear the loaded command.'
}

function Resolve-SpsParameterName {
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)][string]$Name,
		[Parameter(Mandatory)][Collections.IDictionary]$Parameters
	)

	foreach ($parameterName in $Parameters.Keys) {
		if ($parameterName -ieq $Name) {
			return [string]$parameterName
		}
		if ($Parameters[$parameterName].Aliases -icontains $Name) {
			return [string]$parameterName
		}
	}

	$prefixMatches = @($Parameters.Keys | Where-Object { $_ -ilike "$Name*" })
	if ($prefixMatches.Count -eq 1) {
		return [string]$prefixMatches[0]
	}

	return $null
}

function Split-SpsScriptArgument {
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)][string]$ScriptPath,
		[AllowEmptyCollection()][object[]]$Arguments = @()
	)

	$commandMetadata = Get-Command -Name $ScriptPath -CommandType ExternalScript -ErrorAction Stop
	# An explicitly forwarded empty array can bind as a single null placeholder.
	# Native CLI input cannot intentionally represent a PowerShell null object,
	# so remove those placeholders before counting or splatting arguments.
	$argumentList = @($Arguments | Where-Object { $null -ne $_ })
	$named = @{}
	$positional = [Collections.Generic.List[object]]::new()
	$positionalOnly = $false

	for ($index = 0; $index -lt $argumentList.Count; $index++) {
		$argument = $argumentList[$index]
		if (-not $positionalOnly -and $argument -is [string] -and $argument -eq '--') {
			$positionalOnly = $true
			continue
		}

		$parameterMatch = if (-not $positionalOnly -and $argument -is [string]) {
			[regex]::Match($argument, '^-(?<name>[A-Za-z][A-Za-z0-9]*)(?::(?<inline>.*))?$')
		}
		else {
			$null
		}

		if ($parameterMatch -and $parameterMatch.Success) {
			$requestedName = $parameterMatch.Groups['name'].Value
			$parameterName = Resolve-SpsParameterName -Name $requestedName -Parameters $commandMetadata.Parameters
			if (-not $parameterName) {
				throw "Unknown parameter '-$requestedName' for $([IO.Path]::GetFileNameWithoutExtension($ScriptPath)). Run 'sps help $([IO.Path]::GetFileNameWithoutExtension($ScriptPath))' for valid parameters."
			}

			$parameter = $commandMetadata.Parameters[$parameterName]
			$isSwitch = $parameter.ParameterType -eq [Management.Automation.SwitchParameter]
			$hasColon = $argument.Contains(':')
			$inlineValue = $parameterMatch.Groups['inline'].Value

			if ($isSwitch) {
				if ($hasColon -and $inlineValue) {
					$named[$parameterName] = [Convert]::ToBoolean($inlineValue.TrimStart('$'))
				}
				# pwsh -File normalizes '-Switch:$false' to '-Switch', [bool]false.
				elseif ($index + 1 -lt $argumentList.Count -and $argumentList[$index + 1] -is [bool]) {
					$index++
					$named[$parameterName] = [bool]$argumentList[$index]
				}
				else {
					$named[$parameterName] = $true
				}
				continue
			}

			if ($hasColon -and $inlineValue) {
				$named[$parameterName] = if ($parameter.ParameterType -eq [bool]) { [Convert]::ToBoolean($inlineValue.TrimStart('$')) } else { $inlineValue }
				continue
			}
			if ($index + 1 -ge $argumentList.Count) {
				throw "Parameter '-$parameterName' requires a value."
			}

			$index++
			# Native process tokens are strings. Convert only actual Boolean parameters;
			# string parameters containing "true" or "false" must remain literal strings.
			if ($parameter.ParameterType.IsArray) {
				if (-not $named.ContainsKey($parameterName)) { $named[$parameterName] = @() }
				$named[$parameterName] += @($argumentList[$index])
				continue
			}
			$named[$parameterName] = if ($parameter.ParameterType -eq [bool] -and $argumentList[$index] -is [string]) {
				[Convert]::ToBoolean($argumentList[$index].TrimStart('$'))
			}
			else { $argumentList[$index] }
			continue
		}

		$positional.Add($argument)
	}

	return [pscustomobject]@{
		Named      = $named
		Positional = $positional.ToArray()
	}
}

function Invoke-SpsCommand {
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)][string]$CommandName,
		[AllowEmptyCollection()][object[]]$ScriptArguments = @()
	)

	$command = Resolve-SpsCommand -Name $CommandName
	if (-not $command) {
		throw "Unknown SPS command '$CommandName'. Run 'sps search $CommandName' to find a tool."
	}

	if ($env:SPS_WORKBENCH_OUTPUT -eq '1') {
		$global:SpsWorkbenchOutputFiles = @{}
	}
	else {
		Write-SpsBanner -Compact
		Write-SpsStatus -Level Info -Message ('Launching {0}/{1}' -f $command.Category, $command.Name)
		Write-SpsStatus -Level Muted -Message $command.Synopsis
		Write-Host ''
	}

	$previousLocation = Get-Location
	$global:LASTEXITCODE = 0
	try {
		Set-Location -LiteralPath (Get-SpsToolkitRoot)
		$boundArguments = Split-SpsScriptArgument -ScriptPath $command.Path -Arguments $ScriptArguments
		$namedArguments = $boundArguments.Named
		$positionalArguments = $boundArguments.Positional
		& $command.Path @namedArguments @positionalArguments
		$commandSucceeded = $?
		$commandExitCode = $LASTEXITCODE
		if ($env:SPS_WORKBENCH_OUTPUT -eq '1') {
			foreach ($path in $global:SpsWorkbenchOutputFiles.Keys) {
				$file = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
				if ($file -is [IO.FileInfo] -and $file.LastWriteTimeUtc.Ticks -ne $global:SpsWorkbenchOutputFiles[$path]) {
					Write-Host "Saved: $($file.FullName) ($($file.Length) bytes)"
				}
			}
		}
	}
	finally {
		Set-Location -LiteralPath $previousLocation
	}
	# Keep explicit script exits observable after restoring the working directory.
	# Setting LASTEXITCODE lets an interactive module invocation return normally;
	# the executable wrapper decides when to terminate its own child process.
	$global:LASTEXITCODE = if ($commandSucceeded) { 0 } elseif ($commandExitCode -ne 0) { $commandExitCode } else { 1 }
}

function Invoke-SpsCli {
	[CmdletBinding()]
	param([AllowEmptyCollection()][object[]]$Arguments = @())

	$items = [Collections.Generic.List[object]]::new()
	foreach ($argument in $Arguments) {
		$items.Add($argument)
	}

	# Console options can appear before or after a command, but a parameter's value
	# is always literal. Metadata is inspected only for a requested tool execution;
	# list/search discovery continues to use the non-executing AST catalog.
	$animationEnabled = $true
	$colorEnabled = $true
	$commandMetadata = $null
	$verbSeen = $false
	$runCommandPending = $false
	$searchQueryPending = $false
	for ($index = 0; $index -lt $items.Count; $index++) {
		$item = $items[$index]
		if ($searchQueryPending) { $searchQueryPending = $false; continue }
		if ($item -is [string] -and $item -eq '--') { break }
		if ($item -is [string] -and $item -in @('--no-animation', '--no-color')) {
			if ($item -eq '--no-animation') { $animationEnabled = $false }
			else { $colorEnabled = $false }
			$items.RemoveAt($index)
			$index--
			continue
		}
		if (-not $verbSeen -or $runCommandPending) {
			$verbSeen = $true
			$runCommandPending = $false
			if ([string]$item -eq 'run') { $runCommandPending = $true; continue }
			if ([string]$item -eq 'search') { $searchQueryPending = $true; continue }
			if ([string]$item -match '^(?:help|-h|--help|list|ls|categories|status|info|update|doctor|uninstall|version|-v|--version)$') { continue }
			$command = Resolve-SpsCommand -Name ([string]$item)
			if ($command) { $commandMetadata = Get-Command -Name $command.Path -CommandType ExternalScript -ErrorAction Stop }
			continue
		}
		if ($null -ne $commandMetadata -and $item -is [string]) {
			$parameterMatch = [regex]::Match($item, '^-(?<name>[A-Za-z][A-Za-z0-9]*)(?::(?<inline>.*))?$')
			if ($parameterMatch.Success) {
				$parameterName = Resolve-SpsParameterName -Name $parameterMatch.Groups['name'].Value -Parameters $commandMetadata.Parameters
				if ($parameterName -and $commandMetadata.Parameters[$parameterName].ParameterType -ne [Management.Automation.SwitchParameter] -and -not $parameterMatch.Groups['inline'].Value) {
					$index++
				}
			}
		}
	}
	Initialize-SpsConsolePreference -AnimationEnabled $animationEnabled -ColorEnabled $colorEnabled

	if ($items.Count -eq 0) {
		Show-SpsDashboard
		return
	}

	$verb = [string]$items[0]
	switch -Regex ($verb.ToLowerInvariant()) {
		'^(?:help|-h|--help)$' {
			Show-SpsCommandHelp -CommandName $(if ($items.Count -gt 1) { [string]$items[1] } else { $null })
			return
		}
		'^(?:list|ls)$' {
			$category = $null
			$asJson = $items -contains '--json'
			if ($items.Count -gt 1 -and [string]$items[1] -ne '--json') {
				$category = [string]$items[1]
			}
			$validListItems = @('list', 'ls', '--json') + @($category | Where-Object { $_ })
			$unknownArguments = @($items | Where-Object { $_ -notin $validListItems })
			if ($unknownArguments.Count -gt 0) {
				throw "Unknown list option(s): $($unknownArguments -join ', '). Use 'sps list [category] [--json]'."
			}
			Show-SpsCommandList -Category $category -AsJson:$asJson
			return
		}
		'^search$' {
			if ($items.Count -lt 2) { throw 'Search text is required. Example: sps search firewall' }
			if ([string]$items[1] -eq '--json') { throw 'Search text must come before --json. Example: sps search firewall --json' }
			$unknownArguments = @($items | Select-Object -Skip 2 | Where-Object { $_ -ne '--json' })
			if ($unknownArguments.Count -gt 0) {
				throw "Unknown search option(s): $($unknownArguments -join ', '). Use 'sps search <text> [--json]'."
			}
			Search-SpsCommand -Query ([string]$items[1]) -AsJson:($items -contains '--json')
			return
		}
		'^categories$' {
			$unknownArguments = @($items | Select-Object -Skip 1 | Where-Object { $_ -ne '--json' })
			if ($unknownArguments.Count -gt 0) {
				throw "Unknown categories option(s): $($unknownArguments -join ', '). Valid option: --json."
			}
			Show-SpsCategory -AsJson:($items -contains '--json')
			return
		}
		'^(?:status|info)$' {
			$validArguments = @('--json', '--refresh')
			$unknownArguments = @($items | Select-Object -Skip 1 | Where-Object { $_ -notin $validArguments })
			if ($unknownArguments.Count -gt 0) {
				throw "Unknown status option(s): $($unknownArguments -join ', '). Valid options: $($validArguments -join ', ')."
			}
			Show-SpsStatus -Refresh:($items -contains '--refresh') -AsJson:($items -contains '--json') -IncludeCatalog
			return
		}
		'^update$' {
			$validArguments = @('--json')
			$unknownArguments = @($items | Select-Object -Skip 1 | Where-Object { $_ -notin $validArguments })
			if ($unknownArguments.Count -gt 0) {
				throw "Unknown update option(s): $($unknownArguments -join ', '). Valid options: $($validArguments -join ', ')."
			}
			Show-SpsStatus -Refresh -AsJson:($items -contains '--json')
			return
		}
		'^doctor$' {
			Test-SpsInstallation
			return
		}
		'^uninstall$' {
			$validArguments = @('--yes', '--keep-toolkit', '--what-if')
			$unknownArguments = @($items | Select-Object -Skip 1 | Where-Object { $_ -notin $validArguments })
			if ($unknownArguments.Count -gt 0) {
				throw "Unknown uninstall option(s): $($unknownArguments -join ', '). Valid options: $($validArguments -join ', ')."
			}
			Uninstall-SpsInstallation `
				-AssumeYes:($items -contains '--yes') `
				-KeepToolkit:($items -contains '--keep-toolkit') `
				-WhatIf:($items -contains '--what-if')
			return
		}
		'^(?:version|-v|--version)$' {
			Write-Output "Superpower Shell $script:SpsVersion"
			return
		}
		'^run$' {
			if ($items.Count -lt 2) { throw 'A command is required. Example: sps run get-system-info' }
			$scriptArguments = if ($items.Count -gt 2) { @($items.GetRange(2, $items.Count - 2)) } else { @() }
			Invoke-SpsCommand -CommandName ([string]$items[1]) -ScriptArguments $scriptArguments
			return
		}
		default {
			$scriptArguments = if ($items.Count -gt 1) { @($items.GetRange(1, $items.Count - 1)) } else { @() }
			Invoke-SpsCommand -CommandName $verb -ScriptArguments $scriptArguments
		}
	}
}

function sps {
	Invoke-SpsCli -Arguments $args
}

$completion = {
	param($wordToComplete, $commandAst, $cursorPosition)

	[void]$commandAst
	[void]$cursorPosition
	$builtIns = @('categories', 'doctor', 'help', 'info', 'list', 'run', 'search', 'status', 'uninstall', 'update', 'version')
	$commands = try { @(Get-SpsCommandCatalog).Name } catch { @() }
	@($builtIns + $commands) |
		Where-Object { $_ -like "$wordToComplete*" } |
		Sort-Object -Unique |
		ForEach-Object { [Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_) }
}
Register-ArgumentCompleter -Native -CommandName sps -ScriptBlock $completion

Export-ModuleMember -Function 'sps'
