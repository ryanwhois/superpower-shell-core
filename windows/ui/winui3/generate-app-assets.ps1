<#
.SYNOPSIS
    Recreate the source-owned terminal glyph assets required by the WinUI package.
.DESCRIPTION
    Draws a simple terminal chevron and cursor at each manifest size. No external
    logos, fonts, downloads or image libraries are required on Windows.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../script-style/tool-runtime.ps1'))
. $toolRuntimePath
Initialize-SpsTool -ScriptPath $PSCommandPath
Add-Type -AssemblyName System.Drawing
$assetRoot = Join-Path $PSScriptRoot 'SuperpowerShell.UI/Assets'
New-Item -ItemType Directory -Path $assetRoot -Force | Out-Null
$sizes = @{
    'StoreLogo.png' = @(50,50)
    'Square44x44Logo.png' = @(44,44)
    'Square150x150Logo.png' = @(150,150)
    'Wide310x150Logo.png' = @(310,150)
    'SplashScreen.png' = @(620,300)
}
foreach ($name in $sizes.Keys) {
    $width,$height = $sizes[$name]
    $bitmap = [Drawing.Bitmap]::new($width,$height)
    $graphics = [Drawing.Graphics]::FromImage($bitmap)
    $unit = [single]([math]::Min($width,$height))
    $pen = [Drawing.Pen]::new([Drawing.Color]::FromArgb(54,217,170), [single]($unit * 0.075))
    try {
        $graphics.Clear([Drawing.Color]::FromArgb(9,22,29))
        $graphics.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $left = [single](($width - $unit) / 2)
        $graphics.DrawLines($pen, [Drawing.PointF[]]@(
            [Drawing.PointF]::new($left + $unit * 0.23, $unit * 0.3),
            [Drawing.PointF]::new($left + $unit * 0.43, $unit * 0.5),
            [Drawing.PointF]::new($left + $unit * 0.23, $unit * 0.7)
        ))
        $graphics.DrawLine($pen, $left + $unit * 0.52, $unit * 0.7, $left + $unit * 0.78, $unit * 0.7)
        $bitmap.Save((Join-Path $assetRoot $name), [Drawing.Imaging.ImageFormat]::Png)
    }
    finally { $pen.Dispose(); $graphics.Dispose(); $bitmap.Dispose() }
}
Write-Host 'Generated five source-owned terminal glyph assets.'
