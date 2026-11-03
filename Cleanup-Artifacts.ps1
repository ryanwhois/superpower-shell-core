<#
.SYNOPSIS
    Clean up local generated artifacts and optionally purge GitHub Actions runs.
.DESCRIPTION
    Loads optional environment values from a local env file, removes ignored
    generated artifacts from the repository working tree, and can delete workflow
    runs from the configured GitHub repository. Each operation supports WhatIf via
    ShouldProcess to allow safe preview before destructive actions.
.PARAMETER Owner
    GitHub owner/organization used for workflow-run cleanup.
.PARAMETER Repo
    GitHub repository name used for workflow-run cleanup.
.PARAMETER Token
    GitHub token used for API authentication. Falls back to GITHUB_TOKEN.
.PARAMETER EnvFile
    Optional dotenv-style file loaded into process environment if present.
.PARAMETER SkipGitHubCleanup
    Skip remote GitHub Actions workflow-run deletion.
.PARAMETER SkipLocalCleanup
    Skip local ignored artifact deletion.
.EXAMPLE
    pwsh ./Cleanup-Artifacts.ps1 -WhatIf
.EXAMPLE
    pwsh ./Cleanup-Artifacts.ps1 -SkipGitHubCleanup
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$Owner = 'rhughes42',
    [string]$Repo = 'superpower-shell',
    [string]$Token,
    [string]$EnvFile = (Join-Path $PSScriptRoot '.env.local'),
    [switch]$SkipGitHubCleanup,
    [switch]$SkipLocalCleanup
)

$toolRuntimePath = ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'script-style/tool-runtime.ps1')))
. $toolRuntimePath
Initialize-SpsTool -ScriptPath $PSCommandPath

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# Environment Bootstrap
# Load optional local env values into process scope without overriding values
# already set by the caller.
# ---------------------------------------------------------------------------
function Import-LocalEnvironment {
    <#
    .SYNOPSIS
        Import dotenv-style key/value pairs into the current process environment.
    .DESCRIPTION
        Reads the provided file line-by-line, ignores comments/blank lines, and
        assigns variables only when they are not already defined in process scope.
        Supports quoted values and throws on malformed entries.
    .PARAMETER Path
        Path to a dotenv-style file containing NAME=VALUE pairs.
    #>
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return
    }

    foreach ($line in Get-Content -LiteralPath $Path) {
        $trimmedLine = $line.Trim()
        if (-not $trimmedLine -or $trimmedLine.StartsWith('#')) {
            continue
        }

        $parts = $trimmedLine -split '=', 2
        if ($parts.Count -ne 2) {
            throw "Invalid entry in ${Path}: $line"
        }

        $name = $parts[0].Trim()
        $value = $parts[1].Trim()
        if (($value.StartsWith('"') -and $value.EndsWith('"')) -or
            ($value.StartsWith("'") -and $value.EndsWith("'"))) {
            $value = $value.Substring(1, $value.Length - 2)
        }

        if (-not [Environment]::GetEnvironmentVariable($name, 'Process')) {
            [Environment]::SetEnvironmentVariable($name, $value, 'Process')
        }
    }
}

# ---------------------------------------------------------------------------
# Local Artifact Cleanup
# Use Git ignored-file inventory to constrain cleanup to generated artifacts.
# ---------------------------------------------------------------------------
function Remove-LocalArtifact {
    <#
    .SYNOPSIS
        Remove ignored local artifacts that match approved generated-output patterns.
    .DESCRIPTION
        Queries git for ignored files, filters by known artifact extensions and
        output directory conventions, removes matching files, then prunes empty
        directories left behind. All destructive actions are guarded by
        ShouldProcess for WhatIf/Confirm support.
    .PARAMETER RepositoryRoot
        Repository root used as git query context and path join base.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][string]$RepositoryRoot)

    $artifactExtensions = @('.csv', '.json', '.xml', '.log', '.zip')
    $artifactDirectories = @(
        'output',
        'artifacts',
        'dist',
        'incident-bundle',
        'install-logs',
        'OutputCsv'
    )
    $artifactDirectoryPrefixes = @(
        '_installer-test-output',
        '_verify-windows-suite'
    )

    $git = Get-Command git -ErrorAction SilentlyContinue
    if (-not $git) {
        throw 'Git is required to identify ignored generated artifacts safely.'
    }

    $ignoredPaths = @(& $git.Source -C $RepositoryRoot ls-files --others --ignored --exclude-standard --)
    if ($LASTEXITCODE -ne 0) {
        throw 'Unable to query ignored files with Git.'
    }

    $candidates = foreach ($relativePath in $ignoredPaths) {
        $normalizedPath = $relativePath.Replace('\', '/')
        $topLevelName = ($normalizedPath -split '/', 2)[0]
        $extension = [System.IO.Path]::GetExtension($normalizedPath).ToLowerInvariant()
        $isArtifactDirectory = $topLevelName -in $artifactDirectories
        $isArtifactDirectoryPrefix = $false

        foreach ($prefix in $artifactDirectoryPrefixes) {
            if ($topLevelName.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                $isArtifactDirectoryPrefix = $true
                break
            }
        }

        if ($extension -in $artifactExtensions -or $isArtifactDirectory -or $isArtifactDirectoryPrefix) {
            Join-Path $RepositoryRoot $relativePath
        }
    }

    $candidatePaths = @($candidates | Sort-Object -Unique)
    $removed = 0
    foreach ($path in $candidatePaths) {
        if ((Test-Path -LiteralPath $path -PathType Leaf) -and
            $PSCmdlet.ShouldProcess($path, 'Remove generated local artifact')) {
            Remove-Item -LiteralPath $path -Force
            Write-Information "Removed local artifact: $path" -InformationAction Continue
            $removed++
        }
    }

    $candidateDirectories = foreach ($path in $candidatePaths) {
        $directoryPath = Split-Path -Parent $path
        while ($directoryPath -and $directoryPath -ne $RepositoryRoot) {
            $directoryPath
            $directoryPath = Split-Path -Parent $directoryPath
        }
    }

    foreach ($directoryPath in @($candidateDirectories | Sort-Object Length -Descending -Unique)) {
        if ((Test-Path -LiteralPath $directoryPath -PathType Container) -and
            -not (Get-ChildItem -LiteralPath $directoryPath -Force | Select-Object -First 1) -and
            $PSCmdlet.ShouldProcess($directoryPath, 'Remove empty generated artifact directory')) {
            Remove-Item -LiteralPath $directoryPath -Force
        }
    }

    Write-Information "Local cleanup complete. $removed artifact(s) removed." -InformationAction Continue
}

# ---------------------------------------------------------------------------
# GitHub Workflow-run Cleanup
# Iteratively deletes Actions runs from page one until fewer than 100 remain.
# ---------------------------------------------------------------------------
function Remove-GitHubWorkflowRun {
    <#
    .SYNOPSIS
        Delete GitHub Actions workflow runs for a repository.
    .DESCRIPTION
        Uses the GitHub REST API to fetch workflow runs in page-one batches and
        delete each run. Always re-queries page one because the result set shifts
        as runs are removed. Supports WhatIf/Confirm through ShouldProcess.
    .PARAMETER RepositoryOwner
        GitHub owner/organization containing the target repository.
    .PARAMETER RepositoryName
        Repository name whose workflow runs will be removed.
    .PARAMETER AccessToken
        GitHub token with permission to read and delete workflow runs.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$RepositoryOwner,
        [Parameter(Mandatory)][string]$RepositoryName,
        [Parameter(Mandatory)][string]$AccessToken
    )

    $headers = @{
        Authorization = "Bearer $AccessToken"
        Accept = 'application/vnd.github+json'
        'X-GitHub-Api-Version' = '2022-11-28'
    }

    $deleted = 0
    do {
        # Always request page one because deleting runs shifts later pages forward.
        $url = "https://api.github.com/repos/$RepositoryOwner/$RepositoryName/actions/runs?per_page=100&page=1"
        $response = Invoke-RestMethod -Uri $url -Headers $headers -Method Get
        $runs = @($response.workflow_runs)

        foreach ($run in $runs) {
            $deleteUrl = "https://api.github.com/repos/$RepositoryOwner/$RepositoryName/actions/runs/$($run.id)"
            if ($PSCmdlet.ShouldProcess("GitHub Actions run $($run.id)", 'Delete')) {
                Invoke-RestMethod -Uri $deleteUrl -Headers $headers -Method Delete | Out-Null
                Write-Information "Deleted run $($run.id) [$($run.name) - $($run.conclusion)]" -InformationAction Continue
                $deleted++
            }
        }
    } while ($runs.Count -eq 100 -and -not $WhatIfPreference)

    Write-Information "GitHub cleanup complete. $deleted run(s) deleted." -InformationAction Continue
}

# ---------------------------------------------------------------------------
# Main Workflow
# 1) Load optional environment values.
# 2) Run local artifact cleanup unless skipped.
# 3) Run GitHub cleanup unless skipped.
# ---------------------------------------------------------------------------
Import-LocalEnvironment -Path $EnvFile

if (-not $SkipLocalCleanup) {
    Remove-LocalArtifact -RepositoryRoot $PSScriptRoot -WhatIf:$WhatIfPreference
}

if (-not $SkipGitHubCleanup) {
    if (-not $Token) {
        $Token = [Environment]::GetEnvironmentVariable('GITHUB_TOKEN', 'Process')
    }
    if (-not $Token) {
        throw "GITHUB_TOKEN is not set. Add it to '$EnvFile' or pass -Token explicitly."
    }

    Remove-GitHubWorkflowRun -RepositoryOwner $Owner -RepositoryName $Repo -AccessToken $Token -WhatIf:$WhatIfPreference
}
