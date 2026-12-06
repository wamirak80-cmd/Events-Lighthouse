# Builds the app icon from the lighthouse image chosen by the user.
# The original is never modified: it is copied into assets\, and the cropped
# version and the .ico are written as new files next to it.
param(
  [Parameter(Mandatory)] [string]$Source,
  [string]$OutDir = (Join-Path $PSScriptRoot '..\assets\icon'),
  # Square crop around the tower, as fractions of the image (fits the 512x512 Pharos image).
  [double]$CropX = 0.23, [double]$CropY = 0.17, [double]$CropSize = 0.55
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
New-Item -ItemType Directory -Force $OutDir | Out-Null

$ext = [IO.Path]::GetExtension($Source)
Copy-Item -LiteralPath $Source -Destination (Join-Path $OutDir "lighthouse_original$ext")

$img = [Drawing.Image]::FromFile((Resolve-Path -LiteralPath $Source))
try {
  $side = [int]([Math]::Min($img.Width, $img.Height) * $CropSize)
  $crop = New-Object Drawing.Rectangle ([int]($img.Width * $CropX)), ([int]($img.Height * $CropY)), $side, $side

  function New-Size([Drawing.Image]$src, [Drawing.Rectangle]$rect, [int]$size) {
    $bmp = New-Object Drawing.Bitmap $size, $size
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.InterpolationMode = 'HighQualityBicubic'; $g.SmoothingMode = 'HighQuality'; $g.PixelOffsetMode = 'HighQuality'
    $g.DrawImage($src, (New-Object Drawing.Rectangle 0, 0, $size, $size), $rect, 'Pixel')
    $g.Dispose(); return $bmp
  }

  $full = New-Object Drawing.Rectangle 0, 0, $img.Width, $img.Height
  $pngs = @()
  foreach ($s in 16, 24, 32, 48, 64, 128, 256) {
    # Small sizes use the tower crop; large sizes use the whole picture.
    $rect = if ($s -le 64) { $crop } else { $full }
    $bmp = New-Size $img $rect $s
    $ms = New-Object IO.MemoryStream
    $bmp.Save($ms, [Drawing.Imaging.ImageFormat]::Png)
    $pngs += ,@($s, $ms.ToArray()); $bmp.Dispose()
  }
  $cropPreview = New-Size $img $crop 512
  $cropPreview.Save((Join-Path $OutDir 'lighthouse_crop_512.png'), [Drawing.Imaging.ImageFormat]::Png)
  $cropPreview.Dispose()

  # Write a multi-size .ico (PNG-compressed entries).
  $ico = Join-Path $OutDir 'app_icon.ico'
  $fs = [IO.File]::Create($ico); $w = New-Object IO.BinaryWriter $fs
  $w.Write([UInt16]0); $w.Write([UInt16]1); $w.Write([UInt16]$pngs.Count)
  $offset = 6 + 16 * $pngs.Count
  foreach ($p in $pngs) {
    $s = $p[0]; $len = $p[1].Length
    $w.Write([byte]($s % 256)); $w.Write([byte]($s % 256)); $w.Write([byte]0); $w.Write([byte]0)
    $w.Write([UInt16]1); $w.Write([UInt16]32); $w.Write([UInt32]$len); $w.Write([UInt32]$offset)
    $offset += $len
  }
  foreach ($p in $pngs) { $w.Write($p[1]) }
  $w.Close()
  "Done: $OutDir"
} finally { $img.Dispose() }
