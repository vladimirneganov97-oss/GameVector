param([string]$newKit, [string]$gameKit)
if (-not $newKit) { $newKit = $env:NEW_KIT }
if (-not $gameKit) { $gameKit = $env:GAME_KIT }
Add-Type -AssemblyName System.Drawing
$ErrorActionPreference = 'Stop'

function Extract-Frame($srcPng, $frame, $destPng) {
    $img = [System.Drawing.Bitmap]::FromFile($srcPng)
    $rect = [System.Drawing.Rectangle]::new([int]$frame.x, [int]$frame.y, [int]$frame.w, [int]$frame.h)
    try {
        $crop = $img.Clone($rect, $img.PixelFormat)
        try {
            $crop.Save($destPng, [System.Drawing.Imaging.ImageFormat]::Png)
            Write-Output ("saved " + $destPng + " (" + $frame.w + "x" + $frame.h + ")")
        } finally { $crop.Dispose() }
    } finally { $img.Dispose() }
}

function Get-Frame($jsonObj, $key) {
    $prop = $jsonObj.frames.PSObject.Properties[$key]
    if (-not $prop) { return $null }
    $val = $prop.Value
    if ($val -is [Array]) {
        return [PSCustomObject]@{ x = [int]$val[0]; y = [int]$val[1]; w = [int]$val[2]; h = [int]$val[3] }
    }
    if ($val.frame) {
        return [PSCustomObject]@{ x = [int]$val.frame.x; y = [int]$val.frame.y; w = [int]$val.frame.w; h = [int]$val.frame.h }
    }
    return $null
}

# militia
$j = Get-Content (Join-Path $newKit 'units\militia.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$img = Join-Path (Join-Path $newKit 'units') $j.image
Extract-Frame $img (Get-Frame $j 'blue/s/idle0') (Join-Path $gameKit 'units/militia_blue.png')
Extract-Frame $img (Get-Frame $j 'red/s/idle0') (Join-Path $gameKit 'units/militia_red.png')

# swordsman
$j = Get-Content (Join-Path $newKit 'units\swordsman.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$img = Join-Path (Join-Path $newKit 'units') $j.image
Extract-Frame $img (Get-Frame $j 'blue/s/idle0') (Join-Path $gameKit 'units/swordsman_blue.png')
Extract-Frame $img (Get-Frame $j 'red/s/idle0') (Join-Path $gameKit 'units/swordsman_red.png')

# spearman
$j = Get-Content (Join-Path $newKit 'units\spearman.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$img = Join-Path (Join-Path $newKit 'units') $j.image
Extract-Frame $img (Get-Frame $j 'blue/s/idle0') (Join-Path $gameKit 'units/spearman_blue.png')
Extract-Frame $img (Get-Frame $j 'red/s/idle0') (Join-Path $gameKit 'units/spearman_red.png')

# archer
$j = Get-Content (Join-Path $newKit 'units\archer.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$img = Join-Path (Join-Path $newKit 'units') $j.image
Extract-Frame $img (Get-Frame $j 'blue/s/idle0') (Join-Path $gameKit 'units/archer_blue.png')
Extract-Frame $img (Get-Frame $j 'red/s/idle0') (Join-Path $gameKit 'units/archer_red.png')

# crossbowman
$j = Get-Content (Join-Path $newKit 'units\crossbowman.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$img = Join-Path (Join-Path $newKit 'units') $j.image
Extract-Frame $img (Get-Frame $j 'blue/s/idle0') (Join-Path $gameKit 'units/crossbowman_blue.png')
Extract-Frame $img (Get-Frame $j 'red/s/idle0') (Join-Path $gameKit 'units/crossbowman_red.png')

# light_cavalry
$j = Get-Content (Join-Path $newKit 'units\light_cavalry.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$img = Join-Path (Join-Path $newKit 'units') $j.image
Extract-Frame $img (Get-Frame $j 'blue/s/idle0') (Join-Path $gameKit 'units/light_cavalry_blue.png')
Extract-Frame $img (Get-Frame $j 'red/s/idle0') (Join-Path $gameKit 'units/light_cavalry_red.png')

# heavy_cavalry
$j = Get-Content (Join-Path $newKit 'units\heavy_cavalry.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$img = Join-Path (Join-Path $newKit 'units') $j.image
Extract-Frame $img (Get-Frame $j 'blue/s/idle0') (Join-Path $gameKit 'units/heavy_cavalry_blue.png')
Extract-Frame $img (Get-Frame $j 'red/s/idle0') (Join-Path $gameKit 'units/heavy_cavalry_red.png')

# siege
$sj = Get-Content (Join-Path $newKit 'atlases\siege.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$sp = Join-Path $newKit 'atlases\siege.png'
Extract-Frame $sp (Get-Frame $sj 'siege_tower/blue') (Join-Path $gameKit 'siege/siege_tower_blue.png')
Extract-Frame $sp (Get-Frame $sj 'siege_tower/red') (Join-Path $gameKit 'siege/siege_tower_red.png')
Extract-Frame $sp (Get-Frame $sj 'ram/0') (Join-Path $gameKit 'siege/ram.png')
Extract-Frame $sp (Get-Frame $sj 'catapult/0') (Join-Path $gameKit 'siege/catapult.png')
Extract-Frame $sp (Get-Frame $sj 'trebuchet/0') (Join-Path $gameKit 'siege/trebuchet.png')
Extract-Frame $sp (Get-Frame $sj 'ladder') (Join-Path $gameKit 'siege/ladder.png')