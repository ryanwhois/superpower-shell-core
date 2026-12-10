[CmdletBinding()]
param([switch]$Check)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$env:SPS_TOOLKIT_ROOT = $root
$env:SPS_EXTENSION_ROOT = $null
$env:SPS_DISABLE_UPDATE_CHECK = '1'
$json = & pwsh -NoLogo -NoProfile -File (Join-Path $root 'windows/cli/sps.ps1') list --json
if ($LASTEXITCODE) { throw 'Public catalog discovery failed.' }
$commands = $json | ConvertFrom-Json
$lines = [Collections.Generic.List[string]]::new()
$lines.Add('# Windows command reference')
$lines.Add('')
$lines.Add('Generated from public command metadata. Select a command to inspect its implementation and comment-based help.')
foreach ($group in ($commands | Sort-Object Category,Name | Group-Object Category)) {
    $lines.Add('')
    $lines.Add("## $($group.Name)")
    $lines.Add('')
    foreach ($command in $group.Group) {
        if ($command.Source -ne 'core') { throw 'Unexpected source in public catalog.' }
        $relative = $command.RelativePath.Replace('\','/')
        $description = ([string]$command.Synopsis).Trim() -replace '\s+', ' '
        $lines.Add("- [$($command.Name)](https://github.com/ryanwhois/superpower-shell-core/blob/main/windows/$relative) — $description")
    }
}
$content = ($lines -join [char]10) + [char]10
$file = Join-Path $root 'docs/command-reference.md'
if ($Check) {
    if (([IO.File]::ReadAllText($file) -replace '\r\n', [char]10) -cne $content) { throw 'Command reference is stale. Run docs/.vitepress/build-command-reference.ps1.' }
} else { [IO.File]::WriteAllText($file,$content) }
