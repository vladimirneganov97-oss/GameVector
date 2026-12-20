param(
    [string]$Source,
    [int]$X,
    [int]$Y,
    [int]$Width,
    [int]$Height,
    [string]$Dest,
    [int]$Scale = 1
)
Add-Type -AssemblyName System.Drawing
$img = [System.Drawing.Bitmap]::FromFile($Source)
$rect = New-Object System.Drawing.Rectangle($X, $Y, $Width, $Height)
$crop = $img.Clone($rect, $img.PixelFormat)
$img.Dispose()
if ($Scale -gt 1) {
    $bw = $Width * $Scale
    $bh = $Height * $Scale
    $big = New-Object -TypeName System.Drawing.Bitmap -ArgumentList @($bw, $bh)
    $g = [System.Drawing.Graphics]::FromImage($big)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
    $g.DrawImage($crop, 0, 0, $bw, $bh)
    $g.Dispose()
    $crop.Dispose()
    $crop = $big
}
$crop.Save($Dest, [System.Drawing.Imaging.ImageFormat]::Png)
$crop.Dispose()
Write-Output "saved $Dest"
