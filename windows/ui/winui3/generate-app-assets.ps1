<#
.SYNOPSIS
    Recreate the source-owned terminal glyph assets required by the WinUI package.
.DESCRIPTION
    Draws the SPS terminal mark at manifest, Windows icon and favicon sizes. No external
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
function New-SpsMark([int]$Width, [int]$Height) {
    $bitmap = [Drawing.Bitmap]::new($Width, $Height)
    $graphics = [Drawing.Graphics]::FromImage($bitmap)
    $blue = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml('#1A40FF'))
    try {
        $graphics.Clear([Drawing.ColorTranslator]::FromHtml('#17171A'))
        $graphics.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $unit = [single]([Math]::Min($Width, $Height) / 32)
        $graphics.TranslateTransform(($Width - 32 * $unit) / 2, ($Height - 32 * $unit) / 2)
        $graphics.ScaleTransform($unit, $unit)

        # A folded S and a block cursor on a 32-unit grid.
        $outline = @(9,6, 25,6, 21,10, 11,10, 9,12, 19,15, 21,18,
                     16,25, 2,25, 6,21, 14,21, 15,18, 5,15, 3,12)
        $points = for ($i = 0; $i -lt $outline.Count; $i += 2) {
            [Drawing.PointF]::new($outline[$i], $outline[$i + 1])
        }
        $graphics.FillPolygon([Drawing.Brushes]::White, [Drawing.PointF[]]$points)
        $graphics.FillRectangle($blue, 14, 22, 14, 4)
        $stream = [IO.MemoryStream]::new()
        try {
            $bitmap.Save($stream, [Drawing.Imaging.ImageFormat]::Png)
            return ,$stream.ToArray()
        }
        finally { $stream.Dispose() }
    }
    finally { $blue.Dispose(); $graphics.Dispose(); $bitmap.Dispose() }
}

foreach ($name in $sizes.Keys) {
    $width, $height = $sizes[$name]
    [IO.File]::WriteAllBytes((Join-Path $assetRoot $name), (New-SpsMark $width $height))
}

$iconSizes = @(16, 20, 24, 32, 40, 48, 64, 128, 256)
$frames = foreach ($size in $iconSizes) { ,(New-SpsMark $size $size) }
$iconStream = [IO.MemoryStream]::new()
$writer = [IO.BinaryWriter]::new($iconStream)
try {
    $writer.Write([uint16]0)
    $writer.Write([uint16]1)
    $writer.Write([uint16]$frames.Count)
    $offset = 6 + 16 * $frames.Count
    for ($i = 0; $i -lt $frames.Count; $i++) {
        $dimension = [byte]($iconSizes[$i] % 256)
        $writer.Write($dimension)
        $writer.Write($dimension)
        $writer.Write([uint16]0)
        $writer.Write([uint16]1)
        $writer.Write([uint16]32)
        $writer.Write([uint32]$frames[$i].Length)
        $writer.Write([uint32]$offset)
        $offset += $frames[$i].Length
    }
    foreach ($frame in $frames) { $writer.Write([byte[]]$frame) }
    $writer.Flush()
    $bytes = $iconStream.ToArray()
    [IO.File]::WriteAllBytes((Join-Path $assetRoot 'Sps.ico'), $bytes)
    [IO.File]::WriteAllBytes((Join-Path $PSScriptRoot '../../../docs/public/favicon.ico'), $bytes)
}
finally { $writer.Dispose(); $iconStream.Dispose() }
Write-Host 'Generated the SPS package artwork, application icon and documentation favicon.'
