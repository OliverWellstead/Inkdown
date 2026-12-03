param(
    [string]$AssetsDirectory = (Join-Path (Split-Path -Parent $PSScriptRoot) "src\Inkdown.Windows\Assets"),
    [string]$InstallerDirectory = (Join-Path (Split-Path -Parent $PSScriptRoot) "installer")
)

# Redraws the Inkdown app icon and the installer's wizard artwork from the same
# geometry as the macOS maker (inkdown-mac/scripts/make-icon.swift): a pale paper
# tile, a faint ink-dot grid, a highlighter swipe, a hand-drawn underline, and a
# bold hash mark in the green palette. Windows previously shipped an unrelated
# flat "I" tile, so the icon did not match the other editions.
#
# Writes Assets\inkdown.ico (multi-size) and installer\wizard-large.png /
# wizard-small.png. Runs with Windows PowerShell 5.1 and System.Drawing, so it
# needs no SDK or extra packages.

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing

$tileFill = [System.Drawing.ColorTranslator]::FromHtml("#EDF4E8")
$gradientTop = [System.Drawing.ColorTranslator]::FromHtml("#FBFEF8")
$gradientBottom = [System.Drawing.ColorTranslator]::FromHtml("#DCEAD6")
$tileStroke = [System.Drawing.ColorTranslator]::FromHtml("#C3D5C0")
$dotColor = [System.Drawing.ColorTranslator]::FromHtml("#AFC4AB")
$swipeColor = [System.Drawing.ColorTranslator]::FromHtml("#9DBB8C")
$underlineColor = [System.Drawing.ColorTranslator]::FromHtml("#2F6B4F")
$hashColor = [System.Drawing.ColorTranslator]::FromHtml("#1F2A22")

function New-RoundedPath([float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $r * 2
    $path.AddArc($x, $y, $d, $d, 180, 90)
    $path.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $path.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $path.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $path.CloseFigure()
    return $path
}

function New-Canvas([int]$width, [int]$height) {
    $bitmap = New-Object System.Drawing.Bitmap($width, $height, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $graphics.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
    $graphics.Clear([System.Drawing.Color]::Transparent)
    return @{ Bitmap = $bitmap; Graphics = $graphics }
}

# The 1024 px master, drawn exactly like the macOS icon.
function New-MasterIcon {
    $canvas = New-Canvas 1024 1024
    $g = $canvas.Graphics

    $tile = New-RoundedPath 62 62 900 900 205

    # Soft drop shadow: a radial fade tucked under the tile.
    $shadowPath = New-RoundedPath 62 74 900 900 205
    $shadowBox = New-Object System.Drawing.RectangleF(62, 74, 900, 900)
    $shadow = New-Object System.Drawing.Drawing2D.PathGradientBrush($shadowPath)
    $shadow.CenterColor = [System.Drawing.Color]::FromArgb(70, 0, 0, 0)
    $shadow.SurroundColors = @([System.Drawing.Color]::FromArgb(0, 0, 0, 0))
    $shadow.CenterPoint = New-Object System.Drawing.PointF(512, 524)
    $g.FillPath($shadow, $shadowPath)
    $shadow.Dispose()
    $shadowPath.Dispose()

    $fill = New-Object System.Drawing.SolidBrush($tileFill)
    $g.FillPath($fill, $tile)
    $fill.Dispose()

    $gradient = New-Object System.Drawing.Drawing2D.LinearGradientBrush($shadowBox, $gradientTop, $gradientBottom, -68)
    $g.FillPath($gradient, $tile)
    $gradient.Dispose()

    $stroke = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(230, $tileStroke), 2.5)
    $g.DrawPath($stroke, $tile)
    $stroke.Dispose()

    $g.SetClip($tile)

    # Faint grid of ink dots.
    $dotBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(61, $dotColor))
    $gridY = 120
    while ($gridY -lt 930) {
        $gridX = 120
        while ($gridX -lt 930) {
            $g.FillEllipse($dotBrush, [float]$gridX, [float]$gridY, 3.4, 3.4)
            $gridX += 46
        }
        $gridY += 46
    }
    $dotBrush.Dispose()

    # Highlighter swipe behind the mark.
    $swipe = New-RoundedPath 190 462 644 166 80
    $swipeBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(87, $swipeColor))
    $g.FillPath($swipeBrush, $swipe)
    $swipeBrush.Dispose()
    $swipe.Dispose()

    # Hand-drawn underline.
    $underline = New-Object System.Drawing.Drawing2D.GraphicsPath
    $underline.AddBezier(238, 684, 405, 780, 624, 634, 804, 722)
    $underlinePen = New-Object System.Drawing.Pen($underlineColor, 46)
    $underlinePen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
    $underlinePen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
    $g.DrawPath($underlinePen, $underline)
    $underlinePen.Dispose()
    $underline.Dispose()

    # Bold hash mark instead of a font glyph, so it stays legible at 16 px.
    $hashPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(240, $hashColor), 47)
    $hashPen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
    $hashPen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
    foreach ($line in @(
        @(425, 350, 397, 620),
        @(614, 350, 586, 620),
        @(336, 428, 702, 445),
        @(322, 532, 688, 549)
    )) {
        $g.DrawLine($hashPen, [float]$line[0], [float]$line[1], [float]$line[2], [float]$line[3])
    }
    $hashPen.Dispose()

    $g.ResetClip()
    $tile.Dispose()
    $g.Dispose()
    return $canvas.Bitmap
}

function Resize-Bitmap([System.Drawing.Bitmap]$source, [int]$size) {
    $canvas = New-Canvas $size $size
    $canvas.Graphics.DrawImage($source, (New-Object System.Drawing.Rectangle(0, 0, $size, $size)))
    $canvas.Graphics.Dispose()
    return $canvas.Bitmap
}

function Get-PngBytes([System.Drawing.Bitmap]$bitmap) {
    $stream = New-Object System.IO.MemoryStream
    $bitmap.Save($stream, [System.Drawing.Imaging.ImageFormat]::Png)
    [byte[]]$bytes = $stream.ToArray()
    $stream.Dispose()
    # The comma keeps the byte array intact instead of unrolling it into the pipeline.
    return , $bytes
}

# Classic 32-bit DIB frame: BITMAPINFOHEADER, bottom-up BGRA pixels, and the
# 1-bit AND mask. Small sizes have to be DIB because Icon and Explorer decode
# PNG-compressed frames inconsistently; only 256 stays PNG.
function Get-DibBytes([System.Drawing.Bitmap]$bitmap) {
    $width = $bitmap.Width
    $height = $bitmap.Height
    $rect = New-Object System.Drawing.Rectangle(0, 0, $width, $height)
    $locked = $bitmap.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $stride = $locked.Stride
    [byte[]]$pixels = New-Object byte[] ($stride * $height)
    [System.Runtime.InteropServices.Marshal]::Copy($locked.Scan0, $pixels, 0, $pixels.Length)
    $bitmap.UnlockBits($locked)

    $xorRowBytes = $width * 4
    [byte[]]$xor = New-Object byte[] ($xorRowBytes * $height)
    $maskRowBytes = [int](([math]::Floor(($width + 31) / 32)) * 4)
    [byte[]]$mask = New-Object byte[] ($maskRowBytes * $height)

    for ($row = 0; $row -lt $height; $row++) {
        $sourceRow = ($height - 1 - $row) * $stride
        $targetRow = $row * $xorRowBytes
        $maskRow = $row * $maskRowBytes
        for ($column = 0; $column -lt $width; $column++) {
            $source = $sourceRow + ($column * 4)
            $target = $targetRow + ($column * 4)
            $xor[$target] = $pixels[$source]
            $xor[$target + 1] = $pixels[$source + 1]
            $xor[$target + 2] = $pixels[$source + 2]
            $alpha = $pixels[$source + 3]
            $xor[$target + 3] = $alpha
            if ($alpha -eq 0) {
                $mask[$maskRow + [int][math]::Floor($column / 8)] = $mask[$maskRow + [int][math]::Floor($column / 8)] -bor (0x80 -shr ($column % 8))
            }
        }
    }

    $stream = New-Object System.IO.MemoryStream
    $writer = New-Object System.IO.BinaryWriter($stream)
    $writer.Write([UInt32]40)
    $writer.Write([Int32]$width)
    $writer.Write([Int32]($height * 2))
    $writer.Write([UInt16]1)
    $writer.Write([UInt16]32)
    $writer.Write([UInt32]0)
    $writer.Write([UInt32]($xor.Length + $mask.Length))
    $writer.Write([Int32]0)
    $writer.Write([Int32]0)
    $writer.Write([UInt32]0)
    $writer.Write([UInt32]0)
    $writer.Write($xor, 0, $xor.Length)
    $writer.Write($mask, 0, $mask.Length)
    $writer.Flush()
    [byte[]]$bytes = $stream.ToArray()
    $writer.Dispose()
    $stream.Dispose()
    return , $bytes
}

# Multi-size ICO with PNG-compressed frames (Vista and newer).
function Write-Icon([System.Drawing.Bitmap]$master, [string]$path) {
    $sizes = @(16, 20, 24, 32, 40, 48, 64, 96, 128, 256)
    $frames = @()
    foreach ($size in $sizes) {
        $frame = Resize-Bitmap $master $size
        [byte[]]$data = if ($size -ge 256) { Get-PngBytes $frame } else { Get-DibBytes $frame }
        $frame.Dispose()
        $frames += [pscustomobject]@{ Size = $size; Data = $data }
    }

    $stream = New-Object System.IO.MemoryStream
    $writer = New-Object System.IO.BinaryWriter($stream)
    $writer.Write([UInt16]0)
    $writer.Write([UInt16]1)
    $writer.Write([UInt16]$frames.Count)
    $offset = 6 + (16 * $frames.Count)
    foreach ($frame in $frames) {
        $dimension = if ($frame.Size -ge 256) { 0 } else { $frame.Size }
        $writer.Write([byte]$dimension)
        $writer.Write([byte]$dimension)
        $writer.Write([byte]0)
        $writer.Write([byte]0)
        $writer.Write([UInt16]1)
        $writer.Write([UInt16]32)
        $writer.Write([UInt32]$frame.Data.Length)
        $writer.Write([UInt32]$offset)
        $offset += $frame.Data.Length
    }
    foreach ($frame in $frames) {
        $writer.Write([byte[]]$frame.Data, 0, [int]$frame.Data.Length)
    }
    $writer.Flush()
    [System.IO.File]::WriteAllBytes($path, $stream.ToArray())
    $writer.Dispose()
    $stream.Dispose()

    if ((Get-Item $path).Length -lt 10000) {
        throw "The icon at $path is suspiciously small; the PNG frames did not get written."
    }
}

# Inno Setup's modern wizard: 164x314 panel and a 55x55 corner mark.
function Write-WizardArtwork([System.Drawing.Bitmap]$master, [string]$largePath, [string]$smallPath) {
    $large = New-Canvas 164 314
    $g = $large.Graphics
    $panel = New-Object System.Drawing.Rectangle(0, 0, 164, 314)
    $panelBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
        $panel,
        [System.Drawing.ColorTranslator]::FromHtml("#FBFEF8"),
        [System.Drawing.ColorTranslator]::FromHtml("#E2EEDA"),
        90)
    $g.FillRectangle($panelBrush, $panel)
    $panelBrush.Dispose()

    # Echo the icon's dot grid at low contrast.
    $dots = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(70, $dotColor))
    $y = 10
    while ($y -lt 314) {
        $x = 10
        while ($x -lt 164) {
            $g.FillEllipse($dots, [float]$x, [float]$y, 2.2, 2.2)
            $x += 24
        }
        $y += 24
    }
    $dots.Dispose()

    $art = Resize-Bitmap $master 118
    $g.DrawImage($art, 23, 88, 118, 118)
    $art.Dispose()
    $g.Dispose()
    $large.Bitmap.Save($largePath, [System.Drawing.Imaging.ImageFormat]::Png)
    $large.Graphics.Dispose()
    $large.Bitmap.Dispose()

    $small = Resize-Bitmap $master 55
    $small.Save($smallPath, [System.Drawing.Imaging.ImageFormat]::Png)
    $small.Dispose()
}

New-Item -ItemType Directory -Force -Path $AssetsDirectory, $InstallerDirectory | Out-Null
$master = New-MasterIcon

$iconPath = Join-Path $AssetsDirectory "inkdown.ico"
Write-Icon $master $iconPath
Write-WizardArtwork $master (Join-Path $InstallerDirectory "wizard-large.png") (Join-Path $InstallerDirectory "wizard-small.png")

$master.Dispose()

Write-Host "Wrote $iconPath"
Write-Host "Wrote $(Join-Path $InstallerDirectory 'wizard-large.png')"
Write-Host "Wrote $(Join-Path $InstallerDirectory 'wizard-small.png')"
