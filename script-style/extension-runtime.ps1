<#
.SYNOPSIS
    Validate an explicitly enabled, separately stored SPS source extension.
.DESCRIPTION
    Reads one data-only manifest from SPS_EXTENSION_ROOT. No extension code runs
    during discovery. The extension must live outside the core checkout; packaged
    execution and public packaging do not use this development-only resolver.
#>
Set-StrictMode -Version Latest

function Get-SpsSourceExtension {
    <#
    .SYNOPSIS
        Return the opted-in extension descriptor or null when extensions are disabled.
    .PARAMETER CoreRoot
        Absolute core checkout root, used to enforce physical repository separation.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$CoreRoot)

    if ([string]::IsNullOrWhiteSpace($env:SPS_EXTENSION_ROOT)) { return $null }
    if (-not [IO.Path]::IsPathFullyQualified($env:SPS_EXTENSION_ROOT)) { throw 'SPS_EXTENSION_ROOT must be an absolute path.' }
    $extensionRoot = [IO.Path]::GetFullPath($env:SPS_EXTENSION_ROOT).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
    $corePath = [IO.Path]::GetFullPath($CoreRoot).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
    if ($extensionRoot -eq $corePath -or $extensionRoot.StartsWith($corePath + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'SPS_EXTENSION_ROOT must be outside the core repository.'
    }
    $manifestPath = Join-Path $extensionRoot 'sps-extension.psd1'
    $windowsRoot = Join-Path $extensionRoot 'windows'
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf) -or -not (Test-Path -LiteralPath $windowsRoot -PathType Container)) {
        throw 'SPS_EXTENSION_ROOT must contain sps-extension.psd1 and a windows directory.'
    }
    foreach ($path in @($extensionRoot, $windowsRoot, $manifestPath)) {
        if ((Get-Item -LiteralPath $path).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'SPS source extensions must use ordinary directories and files, not links.' }
    }
    $ancestor = [IO.DirectoryInfo]::new($extensionRoot).Parent
    while ($null -ne $ancestor) {
        if ($ancestor.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'SPS source extension ancestors must not be links.' }
        $ancestor = $ancestor.Parent
    }
    if (@(Get-ChildItem -LiteralPath $windowsRoot -Recurse -Force | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }).Count) {
        throw 'SPS source extensions must not contain linked Windows scripts or directories.'
    }
    $manifest = Import-PowerShellDataFile -LiteralPath $manifestPath
    if (-not $manifest.ContainsKey('SchemaVersion') -or [int]$manifest.SchemaVersion -ne 1 -or -not $manifest.ContainsKey('Id') -or [string]$manifest.Id -cnotmatch '^[a-z][a-z0-9-]{0,63}$') {
        throw 'The SPS extension manifest requires SchemaVersion = 1 and a lowercase Id.'
    }
    if ([string]$manifest.Id -eq 'core') { throw "The extension Id 'core' is reserved for the public repository." }
    return [pscustomobject]@{ Id = [string]$manifest.Id; Root = $extensionRoot; WindowsRoot = $windowsRoot }
}
