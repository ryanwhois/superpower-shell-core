<#
.SYNOPSIS
    Validate repository-wide branding and generated-output conventions.
.DESCRIPTION
    Checks canonical headers, runtime initialization, output-root defaults,
    lowercase kebab-case artifact names, and branding idempotency.
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$failures = [System.Collections.Generic.List[string]]::new()

function Add-ConventionFailure {
	param([Parameter(Mandatory)][string]$Message)
	$failures.Add($Message)
}

<#
	.SYNOPSIS
		Split a YAML flow-style collection into top-level entries.
	.DESCRIPTION
		Tracks nested bracket depth and quoted segments so commas inside inline lists
		or mappings remain attached to their parent value instead of splitting early.
	.PARAMETER Text
		Flow-style collection content without the surrounding `[]` or `{}` delimiters.
	.OUTPUTS
		[string[]] containing the trimmed top-level entries in their original order.
#>
function Split-YamlFlowEntries {
	param([Parameter(Mandatory)][string]$Text)

	$entries = [System.Collections.Generic.List[string]]::new()
	$current = [System.Text.StringBuilder]::new()
	$depth = 0
	$quote = $null
	foreach ($character in $Text.ToCharArray()) {
		$characterText = [string]$character
		if ($null -ne $quote) {
			[void]$current.Append($characterText)
			if ($characterText -eq $quote) {
				$quote = $null
			}

			continue
		}

		switch ($characterText) {
			"'" {
				$quote = $characterText
				[void]$current.Append($characterText)
				continue
			}
			'"' {
				$quote = $characterText
				[void]$current.Append($characterText)
				continue
			}
			'{' {
				$depth++
				[void]$current.Append($characterText)
				continue
			}
			'[' {
				$depth++
				[void]$current.Append($characterText)
				continue
			}
			'}' {
				if ($depth -gt 0) {
					$depth--
				}

				[void]$current.Append($characterText)
				continue
			}
			']' {
				if ($depth -gt 0) {
					$depth--
				}

				[void]$current.Append($characterText)
				continue
			}
			',' {
				if ($depth -eq 0) {
					$entry = $current.ToString().Trim()
					if (-not [string]::IsNullOrWhiteSpace($entry)) {
						$entries.Add($entry)
					}

					[void]$current.Clear()
					continue
				}
			}
		}

		[void]$current.Append($characterText)
	}

	$entry = $current.ToString().Trim()
	if (-not [string]::IsNullOrWhiteSpace($entry)) {
		$entries.Add($entry)
	}

	return @($entries)
}

<#
	.SYNOPSIS
		Validate that a GitHub Actions workflow is manual-dispatch-only.
	.DESCRIPTION
		Reads the workflow as lines and validates only the top-level `on` trigger shape so
		both `on: workflow_dispatch` and the expanded `on:`/`workflow_dispatch:` mapping
		form stay valid. Returns `$true` only when the workflow declares workflow_dispatch
		and no sibling trigger events, while still allowing nested workflow_dispatch inputs.
	.PARAMETER Path
		Repository-relative or absolute path to the workflow YAML file to inspect.
	.OUTPUTS
		[bool] indicating whether the workflow is limited to workflow_dispatch triggers.
#>
function Test-WorkflowDispatchOnly {
	param([Parameter(Mandatory)][string]$Path)

	$lines = @(Get-Content -LiteralPath $Path)
	if ($lines.Count -gt 0) {
		# Normalize a UTF-8 BOM on the first line so YAML document markers and top-level
		# keys are matched consistently across PowerShell hosts and file encodings.
		$lines[0] = $lines[0].TrimStart([char]0xFEFF)
	}

	$documentIndent = $null
	foreach ($line in $lines) {
		if ([string]::IsNullOrWhiteSpace($line) -or $line -match '^\s*#' -or $line -match '^\s*---\s*$') {
			continue
		}

		$documentIndent = ([regex]::Match($line, '^[ \t]*').Value).Length
		break
	}

	$onIndex = -1
	$onIndent = -1
	$inlineTrigger = $null
	for ($index = 0; $index -lt $lines.Count; $index++) {
		if ($lines[$index] -match '^\s*---\s*$') {
			continue
		}

		if ($lines[$index] -match '^(?<indent>[ \t]*)(?:on|''on''|"on"):\s*(?<inline>\S.*)?$') {
			if ($null -ne $documentIndent -and $Matches['indent'].Length -ne $documentIndent) {
				continue
			}

			$onIndex = $index
			$onIndent = $Matches['indent'].Length
			$inlineTrigger = [string]$Matches['inline']
			break
		}
	}
	if ($onIndex -lt 0) {
		return $false
	}

	if (-not [string]::IsNullOrWhiteSpace($inlineTrigger)) {
		# GitHub Actions accepts inline trigger shorthand as either a scalar event name
		# or a flow-style list, so normalize quotes and list spacing before comparison.
		$inlineTriggerText = $inlineTrigger.Trim()
		if ($inlineTriggerText -match '^\[(?<items>.*)\]$') {
			$items = @(
				Split-YamlFlowEntries -Text $Matches['items'] |
					ForEach-Object { $_.Trim().Trim("'", '"') } |
						Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
			)
			return $items.Count -eq 1 -and $items[0] -eq 'workflow_dispatch'
		}
		if ($inlineTriggerText -match '^\{(?<entries>.*)\}$') {
			$entries = @(Split-YamlFlowEntries -Text $Matches['entries'])
			if ($entries.Count -ne 1 -or $entries[0] -notmatch '^(?<key>(?:''[^'']+''|"[^"]+"|[^:]+))\s*:') {
				return $false
			}

			return $Matches['key'].Trim().Trim("'", '"') -eq 'workflow_dispatch'
		}

		return $inlineTriggerText.Trim("'", '"') -eq 'workflow_dispatch'
	}

	# In block syntax, only the first-level children beneath `on:` are trigger events.
	# Deeper indentation belongs to the selected event's configuration, such as
	# workflow_dispatch inputs, and must not be treated as sibling triggers.
	$eventIndent = $null
	$eventKeys = [System.Collections.Generic.List[string]]::new()
	for ($index = $onIndex + 1; $index -lt $lines.Count; $index++) {
		$line = $lines[$index]
		if ([string]::IsNullOrWhiteSpace($line) -or $line -match '^\s*#') {
			continue
		}

		$currentIndent = ([regex]::Match($line, '^[ \t]*').Value).Length
		if ($currentIndent -le $onIndent) {
			break
		}

		if ($null -eq $eventIndent) {
			$eventIndent = $currentIndent
		}
		if ($currentIndent -eq $eventIndent) {
			if ($line -notmatch '^[ \t]*(?<key>(?:''[^'']+''|"[^"]+"|[A-Za-z_][A-Za-z0-9_-]*)):(?:\s*|$)') {
				return $false
			}

			$eventKeys.Add($Matches['key'].Trim("'", '"'))
		}
	}

	return $eventKeys.Count -eq 1 -and $eventKeys[0] -eq 'workflow_dispatch'
}

# Keep the helper honest with the accepted trigger spellings and a known-invalid
# multi-trigger example so future refactors do not silently narrow the contract.
$workflowTriggerProbeRoot = Join-Path ([IO.Path]::GetTempPath()) "sps-workflow-trigger-$([guid]::NewGuid().ToString('N'))"
try {
	New-Item -ItemType Directory -Path $workflowTriggerProbeRoot | Out-Null
	$workflowTriggerCases = @(
		@{ Name = 'bom-prefixed inline scalar'; FileName = 'bom-inline.yml'; Content = "$([char]0xFEFF)on: workflow_dispatch`npermissions:`n  contents: read`n"; Expected = $true },
		@{ Name = 'inline scalar'; FileName = 'inline-scalar.yml'; Content = "on: workflow_dispatch`npermissions:`n  contents: read`n"; Expected = $true },
		@{ Name = 'inline array'; FileName = 'inline-array.yml'; Content = "on: [ 'workflow_dispatch' ]`npermissions:`n  contents: read`n"; Expected = $true },
		@{ Name = 'inline mapping'; FileName = 'inline-mapping.yml'; Content = "on: { workflow_dispatch: { inputs: { target: { required: true, type: string } } } }`npermissions:`n  contents: read`n"; Expected = $true },
		@{ Name = 'quoted on inline scalar'; FileName = 'quoted-on-inline.yml'; Content = "'on': workflow_dispatch`npermissions:`n  contents: read`n"; Expected = $true },
		@{ Name = 'document marker'; FileName = 'doc-start.yml'; Content = "---`non: workflow_dispatch`npermissions:`n  contents: read`n"; Expected = $true },
		@{ Name = 'nested on before top-level'; FileName = 'nested-on.yml'; Content = "jobs:`n  sample:`n    with:`n      on: nested-value`non: workflow_dispatch`n"; Expected = $true },
		@{ Name = 'block mapping'; FileName = 'block.yml'; Content = "on:`n  workflow_dispatch:`npermissions:`n  contents: read`n"; Expected = $true },
		@{ Name = 'quoted dispatch key'; FileName = 'quoted-dispatch.yml'; Content = "on:`n  'workflow_dispatch':`npermissions:`n  contents: read`n"; Expected = $true },
		@{ Name = 'dispatch inputs'; FileName = 'inputs.yml'; Content = "on:`n  workflow_dispatch:`n    inputs:`n      target:`n        required: true`n        type: string`n"; Expected = $true },
		@{ Name = 'invalid multi-trigger'; FileName = 'invalid.yml'; Content = "on:`n  push:`n    branches: [ main ]`n  workflow_dispatch:`n"; Expected = $false }
	)
	foreach ($case in $workflowTriggerCases) {
		$casePath = Join-Path $workflowTriggerProbeRoot $case.FileName
		Set-Content -LiteralPath $casePath -Value $case.Content -Encoding utf8
		$actual = Test-WorkflowDispatchOnly -Path $casePath
		if ($actual -ne [bool]$case.Expected) {
			Add-ConventionFailure "Workflow trigger parser misclassified the $($case.Name) sample."
		}
	}
}
finally {
	Remove-Item -LiteralPath $workflowTriggerProbeRoot -Recurse -Force -ErrorAction SilentlyContinue
}

function Test-DeferredOutputDefault {
	# Accept inline or multiline formatting while requiring the omitted-parameter
	# guard to assign that same parameter through the shared output resolver.
	param([string]$Content, [string]$ParameterName)
	$escapedName = [regex]::Escape($ParameterName)
	$pattern = '(?s)if\s*\(\s*-not\s+\$PSBoundParameters\.ContainsKey\([''"]{0}[''"]\)\s*\)\s*\{{\s*\${0}\s*=\s*Resolve-SpsToolOutputPath\b' -f $escapedName
	return $Content -match $pattern
}

# Guard the checker against a formatting-only false failure and against matching
# an unrelated parameter's resolver after the requested guard.
$validDeferredSample = "if (-not `$PSBoundParameters.ContainsKey('OutputJson')) {`n`t`$OutputJson = Resolve-SpsToolOutputPath -RelativePath 'sample/result.json'`n}"
if (-not (Test-DeferredOutputDefault -Content $validDeferredSample -ParameterName 'OutputJson') -or
	(Test-DeferredOutputDefault -Content ($validDeferredSample.Replace('$OutputJson =', '$OutputCsv =')) -ParameterName 'OutputJson') -or
	(Test-DeferredOutputDefault -Content ($validDeferredSample.Replace('-not ', '')) -ParameterName 'OutputJson')) {
	Add-ConventionFailure 'The deferred-output contract checker must recognize only the correctly guarded parameter assignment.'
}

$powerShellTools = @(
	Get-ChildItem -LiteralPath (Join-Path $repositoryRoot 'windows'), (Join-Path $repositoryRoot '.github/scripts') -Recurse -File -Filter '*.ps1' |
		Where-Object { $_.FullName -notmatch '[\\/](?:artifacts|AppPackages|bin|obj)[\\/]' }
) + @(
	Get-Item -LiteralPath (Join-Path $repositoryRoot 'Cleanup-Artifacts.ps1')
	Get-Item -LiteralPath (Join-Path $repositoryRoot 'Get-OsType.ps1')
)

$discoverableWindowsTools = @(Get-ChildItem -LiteralPath (Join-Path $repositoryRoot 'windows') -Recurse -File -Filter '*.ps1' | Where-Object {
	$relativePath = [IO.Path]::GetRelativePath((Join-Path $repositoryRoot 'windows'), $_.FullName)
	$relativePath -notmatch '^(?i:cli|ui|purple|_restricted_red)[\\/]'
})

foreach ($file in $powerShellTools) {
	$relativePath = [IO.Path]::GetRelativePath($repositoryRoot, $file.FullName).Replace('\', '/')
	$content = Get-Content -LiteralPath $file.FullName -Raw
	if ($content -notmatch 'Initialize-SpsTool\s+-ScriptPath\s+\$PSCommandPath') {
		Add-ConventionFailure "$relativePath does not initialize the shared tool runtime."
	}

	$tokens = $null
	$parseErrors = $null
	$ast = [Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$parseErrors)
	if ($parseErrors.Count) {
		Add-ConventionFailure "$relativePath has PowerShell parse errors."
		continue
	}

	if ($ast.ParamBlock) {
		foreach ($parameter in $ast.ParamBlock.Parameters) {
			$name = $parameter.Name.VariablePath.UserPath
			if (($name -match '^(?:Output|Report|Manifest)' -or $name -eq 'LogFile') -and $parameter.DefaultValue) {
				$defaultText = $parameter.DefaultValue.Extent.Text
				if ($defaultText -eq '$null' -and $discoverableWindowsTools.FullName -contains $file.FullName) {
					if (-not (Test-DeferredOutputDefault -Content $content -ParameterName $name)) {
						Add-ConventionFailure "$relativePath does not resolve deferred output parameter $name through the shared runtime."
					}
				}
				elseif ($defaultText -notin @("''", '""') -and $defaultText -notmatch '(?i)output[/\\]') {
					Add-ConventionFailure "$relativePath has an output default outside ./output: $name"
				}
			}
		}
	}
}

if ($discoverableWindowsTools.Count -ne 120) {
	Add-ConventionFailure "Standalone catalog parity changed: expected 120 discoverable tools, found $($discoverableWindowsTools.Count)."
}

$duplicateCommands = @($discoverableWindowsTools | Group-Object BaseName | Where-Object Count -GT 1)
if ($duplicateCommands.Count) {
	Add-ConventionFailure "Discoverable command names are not unique: $($duplicateCommands.Name -join ', ')"
}

foreach ($file in $discoverableWindowsTools) {
	$relativePath = [IO.Path]::GetRelativePath($repositoryRoot, $file.FullName).Replace('\', '/')
	$content = Get-Content -LiteralPath $file.FullName -Raw
	$strictPosition = $content.IndexOf('Set-StrictMode -Version Latest', [StringComparison]::Ordinal)
	$errorPosition = $content.IndexOf("`$ErrorActionPreference = 'Stop'", [StringComparison]::Ordinal)
	$runtimePosition = $content.IndexOf('$toolRuntimePath', [StringComparison]::Ordinal)
	if ($strictPosition -lt 0 -or $errorPosition -lt 0 -or $runtimePosition -lt 0 -or $strictPosition -gt $runtimePosition -or $errorPosition -gt $runtimePosition) {
		Add-ConventionFailure "$relativePath does not establish strict terminating behavior before runtime resolution."
	}
	if ($content -notmatch 'Shared tool runtime not found') {
		Add-ConventionFailure "$relativePath does not provide the explicit missing-runtime error."
	}
	if ($content -match "\.\./\.\./output/") {
		Add-ConventionFailure "$relativePath retains a source-tree output default."
	}

	$tokens = $null
	$parseErrors = $null
	$ast = [Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$parseErrors)
	if ($ast.ParamBlock -and @($ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath }) -contains '--sps-launcher-diagnostics') {
		Add-ConventionFailure "$relativePath claims the reserved --sps-launcher-diagnostics option."
	}
}

foreach ($requiredPath in @(
	'windows/cli/build-windows-standalone-tools.ps1',
	'windows/cli/standalone-launcher/standalone-launcher.cpp',
	'windows/cli/standalone-launcher/standalone-launcher.vcxproj',
	'docs/standalone-tools.md',
	'THIRD-PARTY-NOTICES.md'
)) {
	if (-not (Test-Path -LiteralPath (Join-Path $repositoryRoot $requiredPath) -PathType Leaf)) {
		Add-ConventionFailure "Standalone distribution source is missing: $requiredPath"
	}
}

# Release packaging remains manually dispatched; the smoke suite is intentionally
# automatic for relevant pull requests to main and retains a manual escape hatch.
$releaseWorkflowPath = Join-Path $repositoryRoot '.github/workflows/build-main-windows.yml'
if (-not (Test-Path -LiteralPath $releaseWorkflowPath -PathType Leaf)) {
	Add-ConventionFailure 'Missing release workflow: .github/workflows/build-main-windows.yml'
}
elseif (-not (Test-WorkflowDispatchOnly -Path $releaseWorkflowPath)) {
	Add-ConventionFailure '.github/workflows/build-main-windows.yml must keep only workflow_dispatch in its on: block.'
}

$smokeWorkflowPath = Join-Path $repositoryRoot '.github/workflows/run-test-suite.yml'
if (-not (Test-Path -LiteralPath $smokeWorkflowPath -PathType Leaf)) {
	Add-ConventionFailure 'Missing smoke workflow: .github/workflows/run-test-suite.yml'
}
else {
	$smokeWorkflow = Get-Content -LiteralPath $smokeWorkflowPath -Raw
	$hasRequiredTriggers = $smokeWorkflow.Contains('pull_request:') -and $smokeWorkflow.Contains('branches: [ main ]') -and $smokeWorkflow.Contains('workflow_dispatch:')
	if (-not $hasRequiredTriggers) {
		Add-ConventionFailure '.github/workflows/run-test-suite.yml must run for pull requests targeting main and support workflow_dispatch.'
	}
	if ($smokeWorkflow.Contains('push:')) {
		Add-ConventionFailure '.github/workflows/run-test-suite.yml must not run on push events.'
	}
}

$trackedExecutables = @(& git -C $repositoryRoot ls-files '*.exe' 2>$null)
if ($LASTEXITCODE -eq 0 -and $trackedExecutables.Count) {
	Add-ConventionFailure "Generated EXEs must not be tracked: $($trackedExecutables -join ', ')"
}

$standaloneVersion = (Get-Content -LiteralPath (Join-Path $repositoryRoot 'VERSION') -Raw).Trim()
$standalonePlan = & (Join-Path $repositoryRoot 'windows/cli/build-windows-standalone-tools.ps1') -Version $standaloneVersion -PlanOnly
if ([int]$standalonePlan.ToolCount -ne $discoverableWindowsTools.Count -or [string]$standalonePlan.RuntimeVersion -ne '7.6.5') {
	Add-ConventionFailure 'Standalone builder plan does not match the discoverable catalog and pinned runtime.'
}

$previousPackagedRoot = [Environment]::GetEnvironmentVariable('SPS_PACKAGED_ROOT', 'Process')
try {
	[Environment]::SetEnvironmentVariable('SPS_PACKAGED_ROOT', $null, 'Process')
	$sourceOutputPath = & {
		. (Join-Path $repositoryRoot 'script-style/tool-runtime.ps1')
		Resolve-SpsToolOutputPath -RelativePath 'runtime-source-probe/result.json'
	}
	$expectedSourcePath = Join-Path $repositoryRoot 'output/runtime-source-probe/result.json'
	if ([IO.Path]::GetFullPath($sourceOutputPath) -ne [IO.Path]::GetFullPath($expectedSourcePath)) {
		Add-ConventionFailure 'Source-mode runtime output no longer resolves beneath repository output/.'
	}
}
finally {
	[Environment]::SetEnvironmentVariable('SPS_PACKAGED_ROOT', $previousPackagedRoot, 'Process')
}

$shellTools = Get-ChildItem -LiteralPath (Join-Path $repositoryRoot 'linux') -Recurse -File -Filter '*.sh'
foreach ($file in $shellTools) {
	$relativePath = [IO.Path]::GetRelativePath($repositoryRoot, $file.FullName).Replace('\', '/')
	$content = Get-Content -LiteralPath $file.FullName -Raw
	if ($relativePath -ne 'linux/utils/common.sh' -and $content -notmatch 'source .*common\.sh') {
		Add-ConventionFailure "$relativePath does not load the shared Linux runtime."
	}

	$firstAssignments = @{}
	foreach ($match in [regex]::Matches($content, '(?m)^(?<name>(?:OUTPUT|REPORT|MANIFEST)_[A-Z_]+)="(?<value>[^"]*)"')) {
		if (-not $firstAssignments.ContainsKey($match.Groups['name'].Value)) {
			$firstAssignments[$match.Groups['name'].Value] = $match.Groups['value'].Value
		}
	}
	foreach ($entry in $firstAssignments.GetEnumerator()) {
		if ($entry.Value -and $entry.Value -notmatch '(?:SPS_OUTPUT_ROOT|lin_output_path|OUTPUT_DIR)') {
			Add-ConventionFailure "$relativePath has an output default outside ./output: $($entry.Key)"
		}
	}
}

$sourceFiles = Get-ChildItem -LiteralPath $repositoryRoot -Recurse -File | Where-Object {
	$_.Extension -in @('.ps1', '.psm1', '.sh', '.md', '.yml', '.yaml') -and
	$_.FullName -notmatch '[\\/](?:\.git|\.vitepress|node_modules|output|artifacts|AppPackages|bin|obj)[\\/]'
}
$artifactPattern = [regex]'(?<name>[A-Za-z0-9][A-Za-z0-9_-]*)\.(?:csv|json|html|xml|log|zip|txt)'
foreach ($file in $sourceFiles) {
	$relativePath = [IO.Path]::GetRelativePath($repositoryRoot, $file.FullName).Replace('\', '/')
	$content = Get-Content -LiteralPath $file.FullName -Raw
	foreach ($match in $artifactPattern.Matches($content)) {
		if ($match.Index -gt 0 -and $content[$match.Index - 1] -eq '$') {
			continue
		}
		if ($match.Groups['name'].Value -cnotmatch '^[a-z0-9]+(?:-[a-z0-9]+)*$') {
			Add-ConventionFailure "$relativePath contains a non-kebab artifact name: $($match.Value)"
		}
	}
}

$gitIgnore = Get-Content -LiteralPath (Join-Path $repositoryRoot '.gitignore')
if ($gitIgnore -notcontains 'output/') {
	Add-ConventionFailure '.gitignore does not ignore output/.'
}

$versionPath = Join-Path $repositoryRoot 'VERSION'
$releaseVersion = (Get-Content -LiteralPath $versionPath -Raw).Trim()
if ($releaseVersion -notmatch '^\d+\.\d+\.\d+$') {
	Add-ConventionFailure "VERSION is not a three-part semantic version: $releaseVersion"
}
else {
	$moduleManifestPath = Join-Path $repositoryRoot 'windows/cli/SuperpowerShell/SuperpowerShell.psd1'
	$moduleVersion = [string](Import-PowerShellDataFile -LiteralPath $moduleManifestPath).ModuleVersion
	if ($moduleVersion -ne $releaseVersion) {
		Add-ConventionFailure "VERSION ($releaseVersion) does not match the SuperpowerShell module ($moduleVersion)."
	}
}

$brandingScript = Join-Path $repositoryRoot 'script-style/Add-BrandingToFiles.ps1'
$temporaryRoot = Join-Path ([IO.Path]::GetTempPath()) "sps-branding-test-$([guid]::NewGuid().ToString('N'))"
try {
	New-Item -ItemType Directory -Path $temporaryRoot | Out-Null
	$powerShellSample = Join-Path $temporaryRoot 'sample.ps1'
	$shellSample = Join-Path $temporaryRoot 'sample.sh'
	Set-Content -LiteralPath $powerShellSample -Value "<#`n.SYNOPSIS`n    Sample tool.`n#>`nparam()`n" -Encoding utf8
	Set-Content -LiteralPath $shellSample -Value "#!/usr/bin/env bash`n# Sample tool.`nset -euo pipefail`n" -Encoding utf8

	& $brandingScript -Path $powerShellSample, $shellSample
	$firstPowerShell = Get-Content -LiteralPath $powerShellSample -Raw
	$firstShell = Get-Content -LiteralPath $shellSample -Raw
	& $brandingScript -Path $powerShellSample, $shellSample

	if ($firstPowerShell -cne (Get-Content -LiteralPath $powerShellSample -Raw)) {
		Add-ConventionFailure 'PowerShell branding is not idempotent.'
	}
	if ($firstShell -cne (Get-Content -LiteralPath $shellSample -Raw)) {
		Add-ConventionFailure 'Shell branding is not idempotent.'
	}
	if ((Get-Content -LiteralPath $shellSample -TotalCount 1) -ne '#!/usr/bin/env bash') {
		Add-ConventionFailure 'Shell branding did not preserve the shebang.'
	}
	if ($firstPowerShell -notmatch '\.SYNOPSIS' -or $firstShell -notmatch 'Sample tool') {
		Add-ConventionFailure 'Branding did not preserve script documentation.'
	}
}
finally {
	Remove-Item -LiteralPath $temporaryRoot -Recurse -Force -ErrorAction SilentlyContinue
}

if ($failures.Count) {
	$failures | ForEach-Object { Write-Host "FAIL: $_" -ForegroundColor Red }
	exit 1
}

Write-Host 'Repository convention checks passed.' -ForegroundColor Green
