class_name MapRenderer
extends Node2D
## Рендер процедурной локации: карта собирается попиксельно из атласов
## pixel_kit (terrain/props/structures/buildings) в один статичный Image → одна
## текстура на весь тайлсет. Вода анимируется поверх (4 кадра).
## Старая статичная карта castle_map_wood.png полностью удалена.

const TILE_SIZE := 32.0
const ATLAS_PATHS := {
	"terrain": [
		"res://Textures/Environment/Terrain/Atlases/Terrain__Atlases__pixel_kit__terrain.png",
		"res://Textures/Environment/Terrain/Atlases/Terrain__Atlases__pixel_kit__terrain.json",
	],
	"props": [
		"res://Textures/Environment/Props/Atlases/Props__Atlases__pixel_kit__props.png",
		"res://Textures/Environment/Props/Atlases/Props__Atlases__pixel_kit__props.json",
	],
	"structures": [
		"res://Textures/Buildings/Structures/Atlases/Structures__Atlases__pixel_kit__structures.png",
		"res://Textures/Buildings/Structures/Atlases/Structures__Atlases__pixel_kit__structures.json",
	],
	"buildings": [
		"res://Textures/Buildings/Structures/Atlases/Structures__Atlases__pixel_kit__buildings.png",
		"res://Textures/Buildings/Structures/Atlases/Structures__Atlases__pixel_kit__buildings.json",
	],
}
const SIEGE_ROOT := "res://Textures/Buildings/Siege/Legacy/Native"
const SIEGE_ATLAS_PATH := "res://Textures/Buildings/Siege/Atlases/Siege__Atlases__pixel_kit_v3__Atlases__siege.png"
const ProceduralHouseGeneratorScript = preload(
		"res://scripts/worldgen/procedural_house_generator.gd")
const FortificationSystem = preload("res://scripts/worldgen/fortification_system.gd")
const CELL := 16
const WALL_RENDER_SCALE := 1.5

var map_sprite: Sprite2D
var gate_overlay: Sprite2D
var inner_gate_overlay: Sprite2D
var fortification_renderer: FortificationRenderer
var siege_ladder_layer: Node2D
var procedural_houses: Node2D
var fog_overlay: Sprite2D
var world_map: WorldMap
var siege_ladders: Dictionary = {}

var frames: Dictionary = {}          # ключ кадра -> Rect2 (по всем атласам)
var atlas_textures: Dictionary = {}  # atlas name -> Texture2D
var blob_lookup: Array = []          # маска 256 -> индекс 0..46
var water_cells: Array[Vector2i] = []
var water_frame := 0
var anim_timer := 0.0
var map_width := 0
var map_height := 0
var climb_cell_claims: Dictionary = {}
var _last_render_quality := -1
var _last_shadow_setting := true


func setup(p_world_map: Variant, p_rows: int = -1) -> void:
	if p_world_map is WorldMap:
		world_map = p_world_map
	else:
		map_width = int(p_world_map)
		map_height = p_rows
		var parent := get_parent()
		if parent != null:
			world_map = parent.get("world_map") as WorldMap
	if world_map == null:
		push_error("MapRenderer: нельзя настроить рендерер без WorldMap.")
		return
	map_width = world_map.columns
	map_height = world_map.rows
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	map_sprite = get_node("MapSprite") as Sprite2D
	gate_overlay = get_node("GateOverlay") as Sprite2D
	inner_gate_overlay = get_node("InnerGateOverlay") as Sprite2D
	siege_ladder_layer = get_node("SiegeLadders") as Node2D
	for ladder in siege_ladder_layer.get_children():
		ladder.free()
	siege_ladders.clear()
	climb_cell_claims.clear()
	world_map.refresh_navigation_obstacles()
	_load_atlases()
	fortification_renderer = get_node_or_null("FortificationLayer") \
			as FortificationRenderer
	if fortification_renderer == null:
		push_error("MapRenderer: отсутствует слой FortificationLayer")
	elif not atlas_textures.has("structures"):
		push_error("MapRenderer: невозможно подключить слой укреплений без атласа")
	else:
		fortification_renderer.configure(world_map,
				atlas_textures["structures"], frames)
	if not world_map.fortifications_changed.is_connected(_on_fortifications_changed):
		world_map.fortifications_changed.connect(_on_fortifications_changed)
	if not SettingsManager.settings_changed.is_connected(_on_user_settings_changed):
		SettingsManager.settings_changed.connect(_on_user_settings_changed)
	_last_render_quality = int(SettingsManager.get_setting("texture_quality", 2))
	_last_shadow_setting = bool(SettingsManager.get_setting("shadows", true))
	_generate_procedural_houses()
	_render_static()
	_render_fog_of_war()
	water_frame = 0
	anim_timer = 0.0
	queue_redraw()


func _generate_procedural_houses() -> void:
	if procedural_houses == null:
		procedural_houses = Node2D.new()
		procedural_houses.name = "ProceduralHouses"
		procedural_houses.set_script(ProceduralHouseGeneratorScript)
		procedural_houses.y_sort_enabled = true
		procedural_houses.z_index = -9
		add_child(procedural_houses)

	if procedural_houses.call("is_generated_for", world_map):
		procedural_houses.visible = true
		return
	var layout: Dictionary = ProceduralHouseGeneratorScript.sectors_for_map(world_map)
	procedural_houses.call("generate", world_map, layout["sectors"], 30,
			world_map.seed_value, layout["sector_ids"])


func add_siege_ladder(cell: Vector2i,
		approach_cell: Vector2i = Vector2i.ZERO) -> void:
	if world_map == null or siege_ladders.has(cell):
		return
	if world_map.get_tile(cell.x, cell.y) != WorldMap.Tile.WALL \
			or not world_map.is_wall_climb_cell(cell):
		return
	var atlas := load(SIEGE_ATLAS_PATH) as Texture2D
	if atlas == null:
		push_error("MapRenderer: отсутствует атлас осадной лестницы %s" % SIEGE_ATLAS_PATH)
		return
	var ladder_texture := AtlasTexture.new()
	ladder_texture.atlas = atlas
	ladder_texture.region = Rect2(344.0, 1.0, 12.0, 40.0)
	var approach_direction := Vector2(approach_cell - cell).normalized()
	if approach_direction == Vector2.ZERO:
		approach_direction = Vector2.DOWN
	var ladder := Sprite2D.new()
	ladder.name = "Ladder_%d_%d" % [cell.x, cell.y]
	ladder.texture = ladder_texture
	ladder.position = world_map.to_world(cell) + approach_direction * 4.0
	ladder.rotation = (-approach_direction).angle() + PI * 0.5
	ladder.z_index = -1
	ladder.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	ladder.material = ShaderMaterial.new()
	siege_ladder_layer.add_child(ladder)
	siege_ladders[cell] = ladder
	var shadow := Sprite2D.new()
	shadow.name = "LadderShadow_%d_%d" % [cell.x, cell.y]
	shadow.texture = ladder_texture
	shadow.position = ladder.position + Vector2(8.0, 10.0) + approach_direction * 4.0
	shadow.z_index = -9
	shadow.modulate = Color(0.0, 0.0, 0.0, 0.35)
	shadow.visible = bool(SettingsManager.get_setting("shadows", true))
	shadow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	siege_ladder_layer.add_child(shadow)


func try_claim_climb_cell(cell: Vector2i, unit: Node) -> bool:
	var current: Node = climb_cell_claims.get(cell)
	if is_instance_valid(current) and current != unit:
		return false
	climb_cell_claims[cell] = unit
	return true


func is_climb_cell_busy(cell: Vector2i, unit: Node = null) -> bool:
	var current: Node = climb_cell_claims.get(cell)
	if not is_instance_valid(current):
		climb_cell_claims.erase(cell)
		return false
	return current != unit


func release_climb_cell(cell: Vector2i, unit: Node) -> void:
	if climb_cell_claims.get(cell) == unit:
		climb_cell_claims.erase(cell)


func _load_atlases() -> void:
	frames.clear()
	atlas_textures.clear()
	blob_lookup.clear()
	for atlas_name in ["terrain", "props", "structures", "buildings"]:
		var atlas_paths: Array = ATLAS_PATHS[atlas_name]
		var texture_path: String = atlas_paths[0]
		var json_path: String = atlas_paths[1]
		if not ResourceLoader.exists(texture_path) or not FileAccess.file_exists(json_path):
			push_warning("MapRenderer: нет атласа %s" % atlas_name)
			continue
		atlas_textures[atlas_name] = load(texture_path)
		var file := FileAccess.open(json_path, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(file.get_as_text())
		file.close()
		if typeof(parsed) != TYPE_DICTIONARY:
			continue
		var atlas_frames: Dictionary = parsed.get("frames", {})
		for key in atlas_frames:
			var f: Dictionary = atlas_frames[key].get("frame", {})
			frames[str(key)] = Rect2(float(f.get("x", 0)), float(f.get("y", 0)),
					float(f.get("w", 0)), float(f.get("h", 0)))
	var terrain_json: String = ATLAS_PATHS["terrain"][1]
	if FileAccess.file_exists(terrain_json):
		var file := FileAccess.open(terrain_json, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(file.get_as_text())
		file.close()
		if typeof(parsed) == TYPE_DICTIONARY:
			blob_lookup = parsed.get("meta", {}).get("blob", {}).get("lookup_256_to_index", [])


func _render_static() -> void:
	water_cells.clear()
	var terrain_img := _atlas_image("terrain")
	var props_img := _atlas_image("props")
	var structures_img := _atlas_image("structures")
	var buildings_img := _atlas_image("buildings")
	if terrain_img == null:
		return
	var img := Image.create_empty(map_width * CELL, map_height * CELL, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = world_map.seed_value + 777
	for y in map_height:
		for x in map_width:
			_blit_cell(img, terrain_img, rng, x, y)
	if structures_img != null:
		_blit_walls_and_castle(img, structures_img, buildings_img)
	if props_img != null:
		_blit_props(img, props_img)
	var output_cell := CELL
	match int(SettingsManager.get_setting("texture_quality", 2)):
		0:
			output_cell = 8
		1:
			output_cell = 12
	if output_cell != CELL:
		img.resize(map_width * output_cell, map_height * output_cell,
				Image.INTERPOLATE_NEAREST)
	var tex := ImageTexture.create_from_image(img)
	map_sprite.texture = tex
	map_sprite.centered = false
	map_sprite.scale = Vector2(TILE_SIZE / float(output_cell),
			TILE_SIZE / float(output_cell))
	map_sprite.z_index = -10
	map_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _render_fog_of_war() -> void:
	var image := Image.create_empty(map_width, map_height, false, Image.FORMAT_RGBA8)
	var fog_color := Color(0.015, 0.02, 0.035, 0.96)
	var clear_color := Color(0.0, 0.0, 0.0, 0.0)
	for y in map_height:
		for x in map_width:
			var cell := Vector2i(x, y)
			image.set_pixel(x, y,
					clear_color if world_map.castle_contains_cell(cell) else fog_color)
	if fog_overlay == null:
		fog_overlay = Sprite2D.new()
		fog_overlay.name = "FogOfWar"
		fog_overlay.centered = false
		fog_overlay.z_index = 100
		fog_overlay.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(fog_overlay)
	fog_overlay.texture = ImageTexture.create_from_image(image)
	fog_overlay.scale = Vector2(TILE_SIZE, TILE_SIZE)
	fog_overlay.visible = true


func reveal_entire_map() -> void:
	if fog_overlay != null:
		fog_overlay.visible = false


func _atlas_image(atlas_name: String) -> Image:
	if not atlas_textures.has(atlas_name):
		return null
	var image: Image = (atlas_textures[atlas_name] as Texture2D).get_image()
	if image != null and image.is_compressed():
		image.decompress()
	return image


func _blit_cell(img: Image, terrain_img: Image, rng: RandomNumberGenerator, x: int, y: int) -> void:
	var tile: int = world_map.get_tile(x, y)
	var dst := Vector2i(x * CELL, y * CELL)
	# В атласе у каждой поверхности 3-4 кадра-варианта: ключ обязателен с /N.
	var ground_variant := rng.randi_range(0, 3)
	var wood_variant := rng.randi_range(0, 2)
	match tile:
		WorldMap.Tile.DRY_GRASS:
			_blit_key(img, terrain_img, "ground/dry_grass/%d" % ground_variant, dst)
			_blit_decal(img, terrain_img, rng, dst)
		WorldMap.Tile.FOREST:
			_blit_key(img, terrain_img, "ground/forest_floor/%d" % ground_variant, dst)
		WorldMap.Tile.DIRT:
			_blit_key(img, terrain_img, "ground/grass/%d" % ground_variant, dst)
			_blit_blob(img, terrain_img, "auto/dirt_on_grass", &"dirt", x, y, dst)
		WorldMap.Tile.SAND:
			_blit_key(img, terrain_img, "ground/grass/%d" % ground_variant, dst)
			_blit_blob(img, terrain_img, "auto/sand_on_grass", &"sand", x, y, dst)
		WorldMap.Tile.ROAD, WorldMap.Tile.GATE:
			_blit_key(img, terrain_img, "ground/grass/%d" % ground_variant, dst)
			_blit_blob(img, terrain_img, "auto/dirt_on_grass", &"dirt", x, y, dst)
		WorldMap.Tile.COURTYARD, WorldMap.Tile.KEEP:
			_blit_key(img, terrain_img, "ground/grass/%d" % ground_variant, dst)
			if tile == WorldMap.Tile.COURTYARD:
				_blit_decal(img, terrain_img, rng, dst)
		WorldMap.Tile.BRIDGE:
			# Мост: дощатый настил (края воды дорисует _draw()).
			_blit_key(img, terrain_img, "ground/grass/%d" % ground_variant, dst)
			_blit_key(img, terrain_img, "ground/woodfloor/%d" % wood_variant, dst)
		WorldMap.Tile.FIELD:
			# Поле: сухая трава с бороздами-полосами.
			_blit_key(img, terrain_img, "ground/dry_grass/%d" % ground_variant, dst)
		WorldMap.Tile.BUILDING:
			# Основание под готовым спрайтом здания.
			_blit_key(img, terrain_img, "ground/grass/%d" % ground_variant, dst)
		WorldMap.Tile.PALISADE:
			# Ограда города: трава-земля, сами колья — в structures-проходе.
			_blit_key(img, terrain_img, "ground/grass/%d" % ground_variant, dst)
			_blit_decal(img, terrain_img, rng, dst)
		WorldMap.Tile.WATER, WorldMap.Tile.SHALLOW_WATER, WorldMap.Tile.DEEP_WATER:
			_blit_key(img, terrain_img, "ground/grass/%d" % ground_variant, dst)
			water_cells.append(Vector2i(x, y))
		_:
			_blit_key(img, terrain_img, "ground/grass/%d" % ground_variant, dst)
			_blit_decal(img, terrain_img, rng, dst)


func _blit_decal(img: Image, terrain_img: Image, rng: RandomNumberGenerator, dst: Vector2i) -> void:
	var roll := rng.randf()
	var key := ""
	if roll < 0.05:
		key = "decal/tuft/%d" % rng.randi_range(0, 3)
	elif roll < 0.07:
		var flowers := ["decal/flowers_red/%d", "decal/flowers_white/%d", "decal/flowers_yellow/%d"]
		key = str(flowers[rng.randi_range(0, 2)]) % rng.randi_range(0, 3)
	if not key.is_empty():
		_blit_key(img, terrain_img, key, dst)


func _blit_walls_and_castle(img: Image, structures_img: Image,
		buildings_img: Image) -> void:
	var fortification_cells: Dictionary = {}
	for cell in world_map.castle_wall_cells():
		fortification_cells[cell] = true
	for cell in world_map.wall_geometry_cells:
		fortification_cells[cell] = true
	for tower: Dictionary in world_map.towers:
		fortification_cells[tower.get("cell", Vector2i(-1, -1))] = true
	for y in map_height:
		for x in map_width:
			var tile: int = world_map.get_tile(x, y)
			if tile == WorldMap.Tile.WALL:
				if fortification_cells.has(Vector2i(x, y)):
					continue
				var mask := 0
				if world_map.get_tile(x, y - 1) == WorldMap.Tile.WALL:
					mask += 1
				if world_map.get_tile(x + 1, y) == WorldMap.Tile.WALL:
					mask += 2
				if world_map.get_tile(x, y + 1) == WorldMap.Tile.WALL:
					mask += 4
				if world_map.get_tile(x - 1, y) == WorldMap.Tile.WALL:
					mask += 8
				_blit_scaled_key(img, structures_img, "wall_std_stone/%d" % mask,
						Vector2i(x * CELL, y * CELL), WALL_RENDER_SCALE)
			elif tile == WorldMap.Tile.PALISADE:
				var mask := 0
				if world_map.get_tile(x, y - 1) == WorldMap.Tile.PALISADE:
					mask += 1
				if world_map.get_tile(x + 1, y) == WorldMap.Tile.PALISADE:
					mask += 2
				if world_map.get_tile(x, y + 1) == WorldMap.Tile.PALISADE:
					mask += 4
				if world_map.get_tile(x - 1, y) == WorldMap.Tile.PALISADE:
					mask += 8
				_blit_key(img, structures_img, "palisade/%d" % mask, Vector2i(x * CELL, y * CELL))
	# Замковые ворота рисует отдельный слой с актуальными тиром и состоянием.
	var player_gates := {}
	var gate_groups: Array = [world_map.gate_cells, world_map.inner_gate_cells]
	for gate_group in gate_groups:
		for gate_cell in gate_group:
			player_gates[gate_cell] = true
	for y in map_height:
		for x in map_width:
			var gate_tile: int = world_map.get_tile(x, y)
			if gate_tile == WorldMap.Tile.GATE and not player_gates.has(Vector2i(x, y)):
				_blit_key(img, structures_img, "gate_palisade/open", Vector2i(x * CELL, y * CELL))
	# Все замковые здания используют готовые спрайты атласа buildings.
	for building in world_map.buildings:
		_blit_building_sprite(img, buildings_img, building)


func _blit_building_sprite(img: Image, buildings_img: Image,
		building: Dictionary) -> void:
	if bool(building.get("procedural_house", false)):
		return
	if buildings_img == null:
		push_error("MapRenderer: отсутствует атлас buildings")
		return
	var key := str(building.get("sprite_key", ""))
	if key.is_empty() and bool(building.get("residence", false)):
		key = "house/%s/%s" % [
			str(building.get("sprite_shape", "")),
			str(building.get("roof", "thatch")),
		]
	if not frames.has(key):
		push_error("MapRenderer: в атласе buildings нет спрайта для здания %s: %s" % [
				str(building.get("kind", "unknown")), key])
		return
	var cell: Vector2i = building["cell"]
	if bool(SettingsManager.get_setting("shadows", true)):
		_draw_building_shadow(img, Vector2i(cell.x * CELL, cell.y * CELL),
				frames[key])
	_safe_blit(img, buildings_img, frames[key], Vector2i(cell.x * CELL, cell.y * CELL))


func _draw_building_shadow(img: Image, destination: Vector2i, frame: Rect2) -> void:
	var radius_x := clampi(int(frame.size.x * 0.32), 4, 20)
	var radius_y := 2
	var center := Vector2i(
			destination.x + int(frame.size.x * 0.5),
			destination.y + int(frame.size.y) - radius_y - 1)
	for y in range(center.y - radius_y, center.y + radius_y + 1):
		for x in range(center.x - radius_x, center.x + radius_x + 1):
			if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
				continue
			var dx := float(x - center.x) / float(radius_x)
			var dy := float(y - center.y) / float(radius_y + 1)
			var distance := dx * dx + dy * dy
			if distance > 1.0:
				continue
			var color := img.get_pixel(x, y)
			var strength := 0.28 * (1.0 - distance * 0.45)
			img.set_pixel(x, y, Color(
					color.r * (1.0 - strength),
					color.g * (1.0 - strength),
					color.b * (1.0 - strength), color.a))


func _blit_props(img: Image, props_img: Image) -> void:
	for prop in world_map.props:
		var cell: Vector2i = prop["cell"]
		var base_key: String = prop["kind"]
		var variant: int = int(prop.get("variant", 0))
		var key := "%s/%d" % [base_key, variant]
		if not frames.has(key):
			key = base_key
		if not frames.has(key):
			continue
		var rect: Rect2 = frames[key]
		var dst := Vector2i(cell.x * CELL + int((CELL - rect.size.x) / 2.0),
				cell.y * CELL + CELL - int(rect.size.y))
		# Тень под деревьями и большими объектами.
		if bool(SettingsManager.get_setting("shadows", true)) \
				and base_key.begins_with("tree/") and frames.has("shadow/medium"):
			var shadow: Rect2 = frames["shadow/medium"]
			_safe_blit(img, props_img, shadow, Vector2i(
					cell.x * CELL + int((CELL - shadow.size.x) / 2.0),
					cell.y * CELL + CELL - int(shadow.size.y)))
		_safe_blit(img, props_img, rect, dst)


func _on_user_settings_changed(settings: Dictionary) -> void:
	var quality := int(settings.get("texture_quality", 2))
	var shadows := bool(settings.get("shadows", true))
	if quality != _last_render_quality or shadows != _last_shadow_setting:
		_last_render_quality = quality
		_last_shadow_setting = shadows
		if world_map != null and map_sprite != null:
			_render_static()
	for child in siege_ladder_layer.get_children():
		if child.name.begins_with("LadderShadow_"):
			child.visible = shadows


func _blit_key(img: Image, src: Image, key: String, dst: Vector2i) -> void:
	if not frames.has(key):
		return
	_safe_blit(img, src, frames[key], dst)


func _blit_scaled_key(img: Image, src: Image, key: String,
		dst: Vector2i, scale: float) -> void:
	if not frames.has(key):
		return
	var frame: Rect2 = frames[key]
	var source := src.get_region(Rect2i(int(frame.position.x), int(frame.position.y),
			int(frame.size.x), int(frame.size.y)))
	var scaled_size := Vector2i(roundi(frame.size.x * scale), roundi(frame.size.y * scale))
	source.resize(scaled_size.x, scaled_size.y, Image.INTERPOLATE_NEAREST)
	var offset := Vector2i(roundi((frame.size.x - scaled_size.x) * 0.5),
			roundi((frame.size.y - scaled_size.y) * 0.5))
	img.blend_rect(source, Rect2i(Vector2i.ZERO, scaled_size), dst + offset)


## Блоб-автотайл (8 соседей): dirt/sand/flag поверх травы, вода — в _draw().
func _blit_blob(img: Image, terrain_img: Image, prefix: String, group: StringName,
		x: int, y: int, dst: Vector2i) -> void:
	var index := _blob_index(Vector2i(x, y), group)
	_blit_key(img, terrain_img, "%s/%d" % [prefix, index], dst)


func _blob_index(cell: Vector2i, group: StringName) -> int:
	var mask := 0
	var offsets := [
		[Vector2i(0, -1), 1], [Vector2i(1, -1), 2], [Vector2i(1, 0), 4],
		[Vector2i(1, 1), 8], [Vector2i(0, 1), 16], [Vector2i(-1, 1), 32],
		[Vector2i(-1, 0), 64], [Vector2i(-1, -1), 128],
	]
	for pair in offsets:
		if _in_group(cell + pair[0], group):
			mask += int(pair[1])
	if mask >= 0 and mask < blob_lookup.size():
		return int(blob_lookup[mask])
	return 0


func _in_group(cell: Vector2i, group: StringName) -> bool:
	var tile := world_map.get_tile(cell.x, cell.y)
	match group:
		&"water":
			return WorldMap.is_water_tile(tile)
		&"dirt":
			return tile == WorldMap.Tile.DIRT or tile == WorldMap.Tile.ROAD \
					or tile == WorldMap.Tile.GATE
		&"sand":
			return tile == WorldMap.Tile.SAND
	return false


## blend_rect с ручной обрезкой — не падает на краях карты и уважает альфу.
func _safe_blit(img: Image, src: Image, rect: Rect2, dst: Vector2i) -> void:
	var src_rect := Rect2i(int(rect.position.x), int(rect.position.y),
			int(rect.size.x), int(rect.size.y))
	var left := maxi(dst.x, 0)
	var top := maxi(dst.y, 0)
	var right := mini(dst.x + src_rect.size.x, img.get_width())
	var bottom := mini(dst.y + src_rect.size.y, img.get_height())
	if right <= left or bottom <= top:
		return
	var clipped := Rect2i(src_rect.position + Vector2i(left - dst.x, top - dst.y),
			Vector2i(right - left, bottom - top))
	img.blend_rect(src, clipped, Vector2i(left, top))


## ---------- Анимация воды ----------

func _process(delta: float) -> void:
	if water_cells.is_empty():
		return
	anim_timer += delta
	if anim_timer >= 0.28:
		anim_timer = 0.0
		water_frame = (water_frame + 1) % 4
		queue_redraw()


func _draw() -> void:
	if water_cells.is_empty() or not atlas_textures.has("terrain"):
		return
	var tex: Texture2D = atlas_textures["terrain"]
	for cell in water_cells:
		var index := _blob_index(cell, &"water")
		var key := "auto/water_on_grass/%d/f%d" % [index, water_frame]
		if not frames.has(key):
			continue
		var rect: Rect2 = frames[key]
		draw_texture_rect_region(tex,
				Rect2(Vector2(cell.x * TILE_SIZE, cell.y * TILE_SIZE),
						rect.size * (TILE_SIZE / float(CELL))),
				rect)


## ---------- Ворота: закрытые створки поверх карты ----------

func set_gate_closed(closed: bool) -> void:
	if world_map == null:
		return
	world_map.set_gate_open(not closed)
	for gatehouse: Dictionary in world_map.fortification_gatehouses:
		gatehouse["open"] = not closed
	if gate_overlay != null:
		gate_overlay.visible = false
	if inner_gate_overlay != null:
		inner_gate_overlay.visible = false
	if fortification_renderer != null:
		fortification_renderer.refresh()


func _on_fortifications_changed() -> void:
	if world_map == null:
		return
	world_map.refresh_navigation_obstacles()
	if fortification_renderer != null:
		fortification_renderer.refresh()
	_render_static()


## ---------- Осадные машины / бывшие здания ----------

func add_siege_equipment(wave: int, p_width: int, p_height: int) -> void:
	var names := ["Ram", "SiegeTower", "Catapult", "Trebuchet"]
	var root := get_node("SiegeEquipment")
	for node in root.get_children():
		(node as Sprite2D).visible = false
	var siege_root := SIEGE_ROOT + "/"
	var equipment := [
		["ram.png", Vector2(p_width * TILE_SIZE * 0.42, 70.0)],
		["siege_tower_red.png", Vector2(p_width * TILE_SIZE * 0.58, 95.0)],
	]
	if wave >= 2:
		equipment.append(["catapult.png", Vector2(90.0, p_height * TILE_SIZE * 0.25)])
	if wave >= 4:
		equipment.append(["trebuchet.png",
				Vector2(p_width * TILE_SIZE - 110.0, p_height * TILE_SIZE * 0.28)])
	for index in equipment.size():
		var item: Array = equipment[index]
		var sprite := root.get_node(names[index]) as Sprite2D
		if sprite.texture == null:
			sprite.texture = load(siege_root + item[0])
		sprite.position = item[1]
		sprite.scale = Vector2(0.9, 0.9)
		sprite.z_index = 1
		sprite.visible = true
