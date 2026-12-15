<#
.SYNOPSIS
    Synchronize staged SPS product versions before commit or after a main push.
#>
[CmdletBinding()]
param([string]$Base = 'HEAD', [switch]$Minor)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$module = 'windows/cli/SuperpowerShell/SuperpowerShell.psd1'
$manifest = 'windows/ui/winui3/SuperpowerShell.UI/Package.appxmanifest'
$files = @('VERSION', $module, $manifest)
$paths = @(git diff --cached --no-renames --name-only $Base --)
$product = $paths | Where-Object {
    $_ -match '^(windows/|linux/|script-style/|packaging/|Get-OsType.ps1$|get-os-type.sh$|VERSION$)' -and
    $_ -notmatch '(\.md$|/[^/]+\.Tests/)'
}
if (!$product -and !$Minor) { return }
if (git diff --name-only -- $files) {
    throw 'Stage or set aside pending VERSION, module or MSIX edits before versioning.'
}
$previous = [version](git show "${Base}:VERSION")
$current = (git show ':VERSION').Trim()
if ($current -notmatch '^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$') { throw 'Expected major.minor.patch in VERSION.' }
$next = [version]$current
if ($Minor) {
    $next = [version]::new($previous.Major, $previous.Minor + 1, 0)
} elseif ($next -eq $previous) {
    $next = [version]::new($previous.Major, $previous.Minor, $previous.Build + 1)
}
if ($next -le $previous -or [Math]::Max($next.Major, [Math]::Max($next.Minor, $next.Build)) -gt 65535) {
    throw 'Choose a higher three-part version with components up to 65535.'
}
$moduleText = [IO.File]::ReadAllText((Resolve-Path $module))
$xml = [IO.File]::ReadAllText((Resolve-Path $manifest))
$modulePattern = "(?m)(^\s*ModuleVersion\s*=\s*)'[^']+'"
$xmlPattern = '(?s)(<Identity\b[^>]*?\bVersion=)"[^"]+"'
if ($moduleText -notmatch $modulePattern -or $xml -notmatch $xmlPattern) { throw 'Missing version field.' }
$moduleText = $moduleText -replace $modulePattern, ('${1}'''+$next+'''')
$xml = $xml -replace $xmlPattern, ('${1}"'+$next+'.0"')
[IO.File]::WriteAllText((Resolve-Path 'VERSION'), "$next`n")
[IO.File]::WriteAllText((Resolve-Path $module), $moduleText)
[IO.File]::WriteAllText((Resolve-Path $manifest), $xml)
git add -- $files
Write-Host "SPS version $next"
