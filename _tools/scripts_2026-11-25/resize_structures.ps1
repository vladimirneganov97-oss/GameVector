param([string]$png = 'D:\Товер_Дефенс\товер-дефенс\assets_improved\pixel_kit\structures.png',
      [string]$json = 'D:\Товер_Дефенс\товер-дефенс\assets_improved\pixel_kit\structures.json')
Add-Type -AssemblyName System.Drawing
$src = [System.Drawing.Bitmap]::FromFile($png)
Write-Output "src size: $($src.Width)x$($src.Height)"
$nw = [math]::Max(1, [math]::Floor($src.Width / 2))
$nh = [math]::Max(1, [math]::Floor($src.Height / 2))
Write-Output "dst size: $nw x $nh"
$dst = New-Object System.Drawing.Bitmap($nw, $nh, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$g = [System.Drawing.Graphics]::FromImage($dst)
try {
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
    $g.DrawImage($src, 0, 0, $nw, $nh)
} finally { $g.Dispose() }
$tmp = $png + '.tmp'
$dst.Save($tmp, [System.Drawing.Imaging.ImageFormat]::Png)
$dst.Dispose(); $src.Dispose()
Move-Item -Path $tmp -Destination $png -Force
Write-Output "structures.png resized -> $nw x $nh"
Write-Output "structures.json already updated by previous run (coordinates halved)"
