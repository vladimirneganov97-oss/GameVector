# Аудит: старые атласы игры vs новые из pixel_kit.zip (25.11)
$ErrorActionPreference = 'Stop'
$gameKit = 'D:\Товер_Дефенс\товер-дефенс\assets_improved\pixel_kit'
$newKit  = 'D:\Товер_Дефенс\_extracted_graphics\_extract_new\pixel_kit\atlases'

function Get-Keys($path) {
    if (-not (Test-Path $path)) { return $null }
    $j = Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json
    return ,@($j.frames.PSObject.Properties.Name)
}

$atlases = 'terrain','props','structures','ui','icons','menu_parts'
foreach ($a in $atlases) {
    $oldK = Get-Keys (Join-Path $gameKit "$a.json")
    $newK = Get-Keys (Join-Path $newKit "$a.json")
    Write-Output "=== ${a}: старых ключей $(if($oldK){$oldK.Count}else{'нет файла'}), новых $($newK.Count) ==="
    if ($oldK -eq $null) { continue }
    $oldSet = [System.Collections.Generic.HashSet[string]]::new([string[]]$oldK)
    $newSet = [System.Collections.Generic.HashSet[string]]::new([string[]]$newK)
    $removed = $oldK | Where-Object { -not $newSet.Contains($_) }
    $added   = $newK | Where-Object { -not $oldSet.Contains($_) }
    if ($removed) { Write-Output ("УДАЛЕНЫ ({0}): {1}" -f $removed.Count, ($removed -join ', ')) }
    if ($added)   { Write-Output ("ДОБАВЛЕНЫ ({0}): {1}" -f $added.Count, ($added -join ', ')) }
    if (-not $removed -and -not $added) { Write-Output "Ключи идентичны" }
    Write-Output ""
}

# Обязательные ключи, которые использует код игры
$terrainNew = Get-Content (Join-Path $newKit 'terrain.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$propsNew   = Get-Content (Join-Path $newKit 'props.json')   -Raw -Encoding UTF8 | ConvertFrom-Json
$structNew  = Get-Content (Join-Path $newKit 'structures.json') -Raw -Encoding UTF8 | ConvertFrom-Json

$required = [System.Collections.Generic.HashSet[string]]::new()
0..3 | ForEach-Object { [void]$required.Add("ground/dry_grass/$_"); [void]$required.Add("ground/forest_floor/$_"); [void]$required.Add("ground/grass/$_") }
0..2 | ForEach-Object { [void]$required.Add("ground/woodfloor/$_") }
0..46 | ForEach-Object { [void]$required.Add("auto/dirt_on_grass/$_"); [void]$required.Add("auto/sand_on_grass/$_"); [void]$required.Add("auto/flag_on_grass/$_") }
0..3 | ForEach-Object { [void]$required.Add("auto/water_on_grass/$_/f0"); [void]$required.Add("auto/water_on_grass/$_/f1"); [void]$required.Add("auto/water_on_grass/$_/f2"); [void]$required.Add("auto/water_on_grass/$_/f3"); [void]$required.Add("decal/tuft/$_"); [void]$required.Add("decal/flowers_red/$_"); [void]$required.Add("decal/flowers_white/$_"); [void]$required.Add("decal/flowers_yellow/$_") }
0..2 | ForEach-Object { [void]$required.Add("decal/pebbles/$_"); [void]$required.Add("decal/mud/$_") }
$terrainSet = [System.Collections.Generic.HashSet[string]]::new([string[]]@($terrainNew.frames.PSObject.Properties.Name))
$missTerrain = $required | Where-Object { -not $terrainSet.Contains($_) }

$propsReq = [System.Collections.Generic.HashSet[string]]::new()
foreach ($k in 'cart/0','crate/0','barrel/0','sign/0','well/0','haystack/0','tree/small/0','tree/small/1','stump/0','campfire/0','tent/0','shadow/medium') { [void]$propsReq.Add($k) }
0..2 | ForEach-Object { [void]$propsReq.Add("rock/$_"); [void]$propsReq.Add("bush/$_") }
0..3 | ForEach-Object { [void]$propsReq.Add("torch/$_"); [void]$propsReq.Add("banner/blue/$_") }
0..5 | ForEach-Object { [void]$propsReq.Add("tree/oak/$_"); [void]$propsReq.Add("tree/pine/$_") }
$propsSet = [System.Collections.Generic.HashSet[string]]::new([string[]]@($propsNew.frames.PSObject.Properties.Name))
$missProps = $propsReq | Where-Object { -not $propsSet.Contains($_) }

$structReq = [System.Collections.Generic.HashSet[string]]::new()
0..15 | ForEach-Object { [void]$structReq.Add("wall_stone/$_"); [void]$structReq.Add("palisade/$_") }
foreach ($k in 'gate/wood_open','gate/wood_closed','gate/palisade_open','tower/round_stone','tower/square_wood','door/wood') { [void]$structReq.Add($k) }
foreach ($r in 'thatch','red','blue','slate') {
    foreach ($p in 'tl','t','tr','l','c','r','bl','b','br') { [void]$structReq.Add("roof/$r/$p") }
}
$structSet = [System.Collections.Generic.HashSet[string]]::new([string[]]@($structNew.frames.PSObject.Properties.Name))
$missStruct = $structReq | Where-Object { -not $structSet.Contains($_) }

Write-Output "=== Обязательные ключи кода, ОТСУТСТВУЮЩИЕ в новых атласах ==="
Write-Output ("terrain:    {0}" -f $(if ($missTerrain) { $missTerrain -join ', ' } else { 'все на месте' }))
Write-Output ("props:      {0}" -f $(if ($missProps) { $missProps -join ', ' } else { 'все на месте' }))
Write-Output ("structures: {0}" -f $(if ($missStruct) { $missStruct -join ', ' } else { 'все на месте' }))

$lookup = $terrainNew.meta.blob.lookup_256_to_index
Write-Output ("meta.blob.lookup_256_to_index: записей {0}" -f $(if ($lookup) { @($lookup).Count } else { 'НЕТ — вода не заанимируется!' }))
Write-Output ("blob max index: {0}" -f ($lookup | Measure-Object -Maximum).Maximum)
