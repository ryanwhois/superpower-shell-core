<#
.SYNOPSIS
    Remove obsolete per-file branding from repository scripts.
.DESCRIPTION
    Source files intentionally contain no repeated banner, website, contact, or
    ASCII art. The terminal banner is owned by branding.ps1 and rendered by the
    shared runtime when a tool starts. This compatibility command removes known
    historical headers while retaining comment-based help and Bash shebangs.
.PARAMETER Path
    One or more script paths to normalize.
.PARAMETER Root
    Repository directory to scan when Path is not supplied.
.PARAMETER Recurse
    Include scripts below Root.
.PARAMETER IncludeExtensions
    Script extensions included when scanning Root.
.PARAMETER Force
    Retained for callers that previously requested a branding refresh.
.PARAMETER PassThru
    Return a result object for every inspected file.
#>

[CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Root')]
param(
    [Parameter(ParameterSetName = 'Path', Mandatory)][string[]]$Path,
    [Parameter(ParameterSetName = 'Root')][string]$Root = (Split-Path -Parent $PSScriptRoot),
    [Parameter(ParameterSetName = 'Root')][switch]$Recurse,
    [Parameter(ParameterSetName = 'Root')][string[]]$IncludeExtensions = @('.ps1', '.psm1', '.psd1', '.sh'),
    [switch]$Force,
    [switch]$PassThru
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-ContentWithoutLegacyPowerShellBranding {
    param([Parameter(Mandatory)][string]$Content)
    $body = $Content
    $help = ''
    while ($true) {
        $match = [regex]::Match($body, '\A<#\r?\n(?<body>.*?)\r?\n#>\r?\n?', 'Singleline')
        if (-not $match.Success) { break }
        $block = $match.Groups['body'].Value
        if ($block -notmatch 'Superpower Shell|about.whoisryan.chatgpt.site|_______\s+________|SUPERPOWER SHELL\s*\n\s*about\.whoisryan') { break }
        if (-not $help) {
            $lines = $block -split '\r?\n'
            $helpIndex = [Array]::FindIndex($lines, [Predicate[string]] { param($line) $line -match '^\s*\.SYNOPSIS\b' })
            if ($helpIndex -ge 0) { $help = ($lines[$helpIndex..($lines.Count - 1)] -join "`n").Trim() }
        }
        $body = $body.Substring($match.Length).TrimStart("`r", "`n")
    }
    if ($help) { return "<#`n$help`n#>`n$body" }
    return $body
}

function Get-ContentWithoutLegacyShellBranding {
    param([Parameter(Mandatory)][string]$Content)
    $lines = [Collections.Generic.List[string]]::new()
    foreach ($line in ($Content -split '\r?\n')) { [void]$lines.Add($line) }
    $markerIndex = -1
    foreach ($index in 0..([Math]::Min(29, $lines.Count - 1))) {
        if ($lines[$index] -match 'Superpower Shell|about.whoisryan.chatgpt.site|SUPERPOWER SHELL') { $markerIndex = $index; break }
    }
    if ($markerIndex -lt 0) { return $Content }
    $startIndex = if ($lines.Count -gt 0 -and $lines[0] -match '^#!') { 1 } else { 0 }
    for ($index = $markerIndex; $index -ge $startIndex; $index--) { $lines.RemoveAt($index) }
    while ($startIndex -lt $lines.Count -and [string]::IsNullOrWhiteSpace($lines[$startIndex])) { $lines.RemoveAt($startIndex) }
    return ($lines -join "`n")
}

function Add-BrandingHeaderToFile {
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory, ValueFromPipeline, ValueFromPipelineByPropertyName)][string]$Path, [switch]$Force, [switch]$PassThru)
    process {
        $resolvedPath = (Resolve-Path -LiteralPath $Path).Path
        $extension = [IO.Path]::GetExtension($resolvedPath).ToLowerInvariant()
        if ($extension -notin @('.ps1', '.psm1', '.psd1', '.sh')) { throw "Unsupported script type: $resolvedPath" }
        $original = Get-Content -LiteralPath $resolvedPath -Raw
        $newContent = if ($extension -eq '.sh') { Get-ContentWithoutLegacyShellBranding -Content $original } else { Get-ContentWithoutLegacyPowerShellBranding -Content $original }
        $newContent = $newContent.TrimEnd() + "`n"
        $changed = $newContent -ne ($original -replace "`r`n", "`n")
        if ($changed -and $PSCmdlet.ShouldProcess($resolvedPath, 'Remove obsolete per-file branding')) { [IO.File]::WriteAllText($resolvedPath, $newContent, [Text.UTF8Encoding]::new($true)) }
        if ($PassThru) { [PSCustomObject]@{ Path = $resolvedPath; Changed = $changed; Status = $(if ($changed) { 'Updated' } else { 'Current' }) } }
    }
}

function Add-BrandingHeaderToProject {
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$Root = (Split-Path -Parent $PSScriptRoot), [string[]]$IncludeExtensions = @('.ps1', '.psm1', '.psd1', '.sh'), [switch]$Recurse, [switch]$Force, [switch]$PassThru)
    Get-ChildItem -LiteralPath $Root -File -Recurse:$Recurse | Where-Object { $_.Extension.ToLowerInvariant() -in $IncludeExtensions -and $_.FullName -notmatch '[\\/](?:\.git|output|node_modules)[\\/]' } | ForEach-Object {
        Add-BrandingHeaderToFile -Path $_.FullName -Force:$Force -PassThru:$PassThru -WhatIf:$WhatIfPreference
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    if ($PSCmdlet.ParameterSetName -eq 'Path') { foreach ($item in $Path) { Add-BrandingHeaderToFile -Path $item -Force:$Force -PassThru:$PassThru -WhatIf:$WhatIfPreference } }
    else { Add-BrandingHeaderToProject -Root $Root -IncludeExtensions $IncludeExtensions -Recurse:$Recurse -Force:$Force -PassThru:$PassThru -WhatIf:$WhatIfPreference }
}
