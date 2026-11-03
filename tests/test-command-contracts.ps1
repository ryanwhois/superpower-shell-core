<#
.SYNOPSIS
    Validate the public contract of every SPS-discoverable Windows command.
.DESCRIPTION
    Applies parser, naming, help, parameter, strict-runtime, output-default, and
    launcher-reservation checks to the exact command catalog used by SPS.
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'Windows command contract checks'

$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$windowsRoot = Join-Path $repositoryRoot 'windows'
$tools = @(
    Get-ChildItem -LiteralPath $windowsRoot -Recurse -File -Filter '*.ps1' |
        Where-Object { [IO.Path]::GetRelativePath($windowsRoot, $_.FullName) -notmatch '^(?i:cli|ui|purple|_restricted_red)[\\/]' } |
            Sort-Object FullName
)

Assert-SpsEqual -Actual $tools.Count -Expected 120 -Message 'The SPS discovery catalog changed without updating its command-contract acceptance count'

$duplicateNames = @($tools | Group-Object BaseName | Where-Object Count -GT 1)
Assert-SpsEqual -Actual $duplicateNames.Count -Expected 0 -Message "Discoverable command names must be unique: $(@($duplicateNames | ForEach-Object Name) -join ', ')"

# These two pre-existing omissions are frozen so new undocumented parameters
# fail the suite without making the test rewrite unrelated command help.
$knownParameterDocumentationGaps = @(
    'manage-windows-backup:OutputCsv',
    'manage-windows-registry:OutputCsv'
)
$observedParameterDocumentationGaps = [Collections.Generic.List[string]]::new()

foreach ($tool in $tools) {
    $relativePath = [IO.Path]::GetRelativePath($repositoryRoot, $tool.FullName).Replace('\', '/')
    $content = Get-Content -LiteralPath $tool.FullName -Raw
    $tokens = $null
    $parseErrors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($tool.FullName, [ref]$tokens, [ref]$parseErrors)

    Assert-SpsEqual -Actual @($parseErrors).Count -Expected 0 -Message "$relativePath must parse"
    Assert-SpsTest -Condition ($tool.BaseName -cmatch '^[a-z0-9]+(?:-[a-z0-9]+)*$') -Message "$relativePath must use a lowercase kebab-case command name"
    Assert-SpsTest -Condition ($content -match '(?ims)^\s*\.SYNOPSIS\s*\r?\n\s*\S') -Message "$relativePath must contain a non-empty SYNOPSIS"
    Assert-SpsTest -Condition ($content -match '(?ims)^\s*\.DESCRIPTION\s*\r?\n\s*\S') -Message "$relativePath must contain a non-empty DESCRIPTION"

    $strictIndex = $content.IndexOf('Set-StrictMode -Version Latest', [StringComparison]::OrdinalIgnoreCase)
    $errorIndex = $content.IndexOf("`$ErrorActionPreference = 'Stop'", [StringComparison]::OrdinalIgnoreCase)
    $runtimeIndex = $content.IndexOf('tool-runtime.ps1', [StringComparison]::OrdinalIgnoreCase)
    $dotSourceIndex = $content.IndexOf('. (Resolve-Path -LiteralPath $toolRuntimePath)', [StringComparison]::OrdinalIgnoreCase)
    Assert-SpsTest -Condition ($strictIndex -ge 0 -and $errorIndex -ge 0 -and $runtimeIndex -gt $strictIndex -and $runtimeIndex -gt $errorIndex) -Message "$relativePath must establish strict terminating behavior before runtime resolution"
    Assert-SpsTest -Condition ($content -match 'Test-Path\s+-LiteralPath\s+\$toolRuntimePath\s+-PathType\s+Leaf') -Message "$relativePath must validate the shared runtime explicitly"
    Assert-SpsTest -Condition ($dotSourceIndex -gt $runtimeIndex) -Message "$relativePath must dot-source the validated runtime through Resolve-Path"

    $parameterNames = if ($ast.ParamBlock) { @($ast.ParamBlock.Parameters.Name.VariablePath.UserPath) } else { @() }
    $duplicateParameters = @($parameterNames | Group-Object | Where-Object Count -GT 1)
    Assert-SpsEqual -Actual $duplicateParameters.Count -Expected 0 -Message "$relativePath must not declare duplicate parameters"
    $normalizedParameterNames = @($parameterNames | ForEach-Object { $_.ToLowerInvariant() -replace '[-_]', '' })
    Assert-SpsTest -Condition ('spslauncherdiagnostics' -notin $normalizedParameterNames) -Message "$relativePath must not claim the launcher-reserved diagnostics option"

    foreach ($parameterName in $parameterNames) {
        if ($content -notmatch "(?im)^\s*\.PARAMETER\s+$([regex]::Escape($parameterName))\s*$") {
            $observedParameterDocumentationGaps.Add("$($tool.BaseName):$parameterName")
        }
    }

    foreach ($outputParameter in @($parameterNames | Where-Object { $_ -match '^(?i:Output|LogFile|ManifestJson|ManifestCsv|ReportMarkdown)' })) {
        $parameterAst = $ast.ParamBlock.Parameters | Where-Object Name -EQ "`$$outputParameter" | Select-Object -First 1
        if ($parameterAst -and $parameterAst.DefaultValue) {
            Assert-SpsTest -Condition ($parameterAst.DefaultValue.Extent.Text -notmatch '(?i)PSScriptRoot|repositoryRoot|\\output|/output') -Message "$relativePath parameter $outputParameter must not calculate a source-tree output default before runtime initialization"
        }
    }
}

$actualGaps = @($observedParameterDocumentationGaps | Sort-Object)
$expectedGaps = @($knownParameterDocumentationGaps | Sort-Object)
Assert-SpsEqual -Actual ($actualGaps -join '|') -Expected ($expectedGaps -join '|') -Message 'The known parameter-documentation gap set changed'

if (-not (Complete-SpsTestSuite)) { exit 1 }
exit 0
