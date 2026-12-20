class_name BattleUnit
extends Node2D

const TARGET_RESCAN_INTERVAL := 0.5
const UNIT_SEPARATION_RADIUS := 30.0
const MIN_UNIT_CENTER_DISTANCE := 12.0
const INFANTRY_NAVIGATION_RADIUS := 10.0
const LARGE_UNIT_NAVIGATION_RADIUS := 12.0
const SEPARATION_REFRESH_INTERVAL := 0.12
const RIVER_CROSSING_SPEED_MULT := 0.45
const WALL_CLIMB_DELAY := 5.0
const TOWER_CLIMB_DELAY := 3.5
const ENEMY_WALL_CLIMB_DELAY := 1.0
const CLIMB_ROUTE_LOAD_PENALTY := 12000.0
const SHALLOW_WATER_SPEED_MULT := 0.75
const RangedProjectileScene = preload("res://scenes/units/arrow_projectile.tscn")
const PixelThemeScript = preload("res://scripts/pixel_art_theme.gd")
const GameConfigScript = preload("res://scripts/game_config.gd")

var target_rescan_interval := maxf(0.22, GameConfigScript.runtime_float(
		"units/target_rescan_interval", TARGET_RESCAN_INTERVAL))
var separation_refresh_interval := maxf(0.14, GameConfigScript.runtime_float(
		"units/separation_refresh_interval", SEPARATION_REFRESH_INTERVAL))
var unit_separation_radius := GameConfigScript.runtime_float(
		"units/separation_radius", UNIT_SEPARATION_RADIUS)
var min_unit_center_distance := GameConfigScript.runtime_float(
		"units/min_center_distance", MIN_UNIT_CENTER_DISTANCE)
var shallow_water_speed_mult := GameConfigScript.runtime_float(
		"units/shallow_water_speed_mult", SHALLOW_WATER_SPEED_MULT)

var faction: StringName = &"defender"
var unit_kind: StringName = &"shield"
var max_hp: float = 100.0
var hp: float = 100.0:
	set(value):
		if hp == value:
			return
		hp = value
		queue_redraw()
var damage: float = 12.0
var attack_range: float = 24.0
var speed: float = 24.0
var armor: float = 0.2
var attack_cooldown: float = 0.8
var cooldown: float = 0.0
var target: BattleUnit
var destination: Vector2
var armor_class: StringName = &"none"
var armor_melee: float = 0.0
var armor_ranged: float = 0.0
var pierce_ratio: float = 0.0
var charge_bonus: float = 1.0
var vs_cavalry_mult: float = 1.0
var charge_used: bool = false
var balance_key: StringName = &"militia"
var unit_sprite: Sprite2D
var selected: bool = false:
	set(value):
		if selected == value:
			return
		selected = value
		queue_redraw()
var order_mode: StringName = &"search":
	set(value):
		if order_mode == value:
			return
		order_mode = value
		queue_redraw()
var formation_offset: Vector2 = Vector2.ZERO
var army_formation := "acies"
var move_destination: Vector2 = Vector2.ZERO
var move_destination_active: bool = false
var ai_assault_point: Vector2 = Vector2.ZERO
var ai_routed := false
var shields_raised: bool = false:
	set(value):
		if shields_raised == value:
			return
		shields_raised = value
		queue_redraw()
## ---------- Полевые приказы ИИ (генералы врага) ----------
signal died(unit: BattleUnit)
var army_general: Node = null
var ai_rally_point: Vector2 = Vector2.ZERO
var ai_aggro_range: float = 110.0
var retreat_point: Vector2 = Vector2.ZERO
var game_ref: Node = null
var morale_mult: float = 1.0
## Припасы из совета подкреплений: оружие/стрелы (урон) и броня (блок).
var damage_mult: float = 1.0
var extra_block: float = 0.0
var is_general_banner: bool = false:
	set(value):
		if is_general_banner == value:
			return
		is_general_banner = value
		queue_redraw()
## Модификаторы строя (черепаха/клин/круг/крылья/колонна)
var form_speed_mult: float = 1.0
var course_speed_mult: float = 1.0
var form_ranged_block: float = 0.0
var form_charge_mult: float = 1.0
var aura_damage_mult: float = 1.0
## Вылазки — тревожим гарнизон, держим дистанцию
var harass_anchor: Vector2 = Vector2.ZERO
var harass_timer: float = 0.0
## ---------- Стены/башни/ворота ----------
enum HeightLayer { GROUND, WALL_TOP }
enum VerticalState { GROUND, APPROACHING_TOWER, CLIMBING, WALL_TOP, APPROACHING_DESCENT }

var height_layer := HeightLayer.GROUND
var vertical_state := VerticalState.GROUND
var on_wall := false:
	set(value):
		if on_wall == value:
			return
		on_wall = value
		height_layer = HeightLayer.WALL_TOP if value else HeightLayer.GROUND
		if not climbing_wall:
			vertical_state = VerticalState.WALL_TOP if value else VerticalState.GROUND
		z_index = 10 if value else 0
		queue_redraw()
var climbing_wall := false:
	set(value):
		if climbing_wall == value:
			return
		climbing_wall = value
		if value:
			vertical_state = VerticalState.CLIMBING
		else:
			vertical_state = VerticalState.WALL_TOP if on_wall \
					else VerticalState.GROUND
var wall_climb_remaining := 0.0
var wall_climb_duration := 0.0
var wall_climb_progress := 0.0
var wall_climb_start_position := Vector2.ZERO
var wall_climb_approach_cell := Vector2i.ZERO
var wall_climb_cell := Vector2i.ZERO
var wall_climb_via_tower := false
var wall_entry_point := Vector2.ZERO
var wall_approach_point := Vector2.ZERO
var garrison_point := Vector2.ZERO
var wall_descent_pending := false
var wall_descent_ground_point := Vector2.ZERO
var wall_exit_after_climb := false
var wall_dismount_target := Vector2.ZERO
var wall_route_retry_timer := 0.0
var wall_state_map: WorldMap
var wall_state_cell := Vector2i(-1, -1)
var wall_state_revision := -1
## ---------- Путь по сетке (обход стен/воды) ----------
var path_waypoints: PackedVector2Array = PackedVector2Array()
var path_index := 0
var path_goal := Vector2.ZERO
var path_cooldown := 0.0
var path_request_pending := false
var path_failed := false
var path_failed_gate_open := true
var path_revision := -1
var path_gate_open := true
var path_failed_allow_water := false
var path_failed_revision := -1
var separation_timer := 0.0
var cached_separation := Vector2.ZERO
var nearby_units_buffer: Array = []
var _cached_game_ref_id := 0
var _has_get_units_near_into := false
var _has_get_units_near := false
var _has_castle_center := false
const MAX_SEPARATION_NEIGHBORS := 8
## Модификатор скорости атаки (прокачка «Боевой дух»).
var cooldown_mult := 1.0
var wall_archer_range_mult := 1.0
var target_scan_timer := 0.0
## ---------- Процедурная анимация (спрайты однослойные) ----------
var anim_last_pos := Vector2.ZERO
var walk_phase := 0.0
var footstep_distance := 0.0
var footstep_count := 0
var facing_sample_position := Vector2.ZERO
var facing_sample_timer := 0.0
var facing_sample_initialized := false
var attack_anim := 0.0
var attack_dir := Vector2.ZERO
var hit_flash := 0.0
var visual_lift := 0.0
var wall_climb_base_scale := Vector2.ONE
var fire_at_will := true
## ---------- Спрайты v2 (атлас: тип × команда × направление × кадр) ----------
var v2_active := false
var v2_facing := &"s"
var v2_team := "blue"
var v2_anim := "idle0"
var v2_dying := -1.0  # >= 0 — играет анимацию смерти
var v2_tint := Color.WHITE
var v2_scale_mult := 1.0
var in_object_pool := false
## ---------- Правила из unit_balance.json → rules ----------
var wall_cover_ranged_mult := 0.7
var siege_ignores_armor := true
@export var sprite_texture_override: Texture2D
@export_range(0.1, 3.0, 0.1) var sprite_scale_override := 1.0
@export var sprite_offset_override := Vector2.ZERO
@export_range(0.0, LARGE_UNIT_NAVIGATION_RADIUS, 0.5) var navigation_radius_override := 0.0


func configure(p_faction: StringName, p_kind: StringName) -> void:
	_reset_runtime_state()
	faction = p_faction
	unit_kind = p_kind
	var balance := load_balance()
	# Новые типы врагов берут статы прямо из JSON по своему имени.
	if balance["units"].has(str(p_kind)):
		balance_key = p_kind
	else:
		match p_kind:
			&"shield", &"enemy":
				balance_key = &"militia"
			&"light_sword", &"enemy_heavy":
				balance_key = &"swordsman"
			&"pikeman":
				balance_key = &"spearman"
			&"archer":
				balance_key = &"archer"
			&"crossbow":
				balance_key = &"crossbowman"
			&"light_cavalry":
				balance_key = &"light_cavalry"
			&"heavy_cavalry":
				balance_key = &"heavy_cavalry"
			_:
				balance_key = &"militia"

	var unit_data: Dictionary = balance["units"][str(balance_key)]
	var armor_data: Dictionary = balance["armor_classes"][str(unit_data["armor_class"])]
	armor_class = StringName(unit_data["armor_class"])
	max_hp = float(unit_data["hp"])
	damage = float(unit_data["damage"])
	attack_cooldown = float(unit_data["attack_interval"])
	attack_range = float(unit_data["range"]) * 8.0
	speed = float(unit_data["base_speed"]) * 8.0 * float(armor_data["speed_mult"])
	pierce_ratio = float(unit_data["pierce_ratio"])
	charge_bonus = float(unit_data["charge_bonus"])
	vs_cavalry_mult = float(unit_data["vs_cavalry_mult"])
	armor_melee = float(armor_data["block_melee"])
	armor_ranged = float(armor_data["block_ranged"])
	# Правила боя из ТЗ (unit_balance.json → rules).
	var rules: Dictionary = balance.get("rules", {})
	wall_cover_ranged_mult = float(rules.get("wall_cover_ranged_mult", 0.7))
	siege_ignores_armor = bool(rules.get("siege_ignores_armor", true))
	hp = max_hp
	target_scan_timer = randf_range(0.0, target_rescan_interval)
	destination = global_position
	create_unit_sprite()
	wall_climb_base_scale = unit_sprite.scale
	queue_redraw()


func _reset_runtime_state() -> void:
	in_object_pool = false
	visible = true
	set_process(true)
	target = null
	destination = Vector2.ZERO
	cooldown = 0.0
	charge_used = false
	selected = false
	order_mode = &"search"
	formation_offset = Vector2.ZERO
	army_formation = "acies"
	move_destination = Vector2.ZERO
	move_destination_active = false
	ai_assault_point = Vector2.ZERO
	ai_routed = false
	shields_raised = false
	army_general = null
	ai_rally_point = Vector2.ZERO
	ai_aggro_range = 110.0
	retreat_point = Vector2.ZERO
	morale_mult = 1.0
	damage_mult = 1.0
	extra_block = 0.0
	wall_archer_range_mult = 1.0
	is_general_banner = false
	form_speed_mult = 1.0
	course_speed_mult = 1.0
	form_ranged_block = 0.0
	form_charge_mult = 1.0
	aura_damage_mult = 1.0
	harass_anchor = Vector2.ZERO
	harass_timer = 0.0
	on_wall = false
	climbing_wall = false
	height_layer = HeightLayer.GROUND
	vertical_state = VerticalState.GROUND
	wall_climb_remaining = 0.0
	wall_climb_duration = 0.0
	wall_climb_progress = 0.0
	wall_climb_start_position = Vector2.ZERO
	wall_climb_approach_cell = Vector2i.ZERO
	wall_climb_cell = Vector2i.ZERO
	wall_climb_via_tower = false
	wall_entry_point = Vector2.ZERO
	wall_approach_point = Vector2.ZERO
	garrison_point = Vector2.ZERO
	wall_descent_pending = false
	wall_descent_ground_point = Vector2.ZERO
	wall_exit_after_climb = false
	wall_dismount_target = Vector2.ZERO
	wall_route_retry_timer = 0.0
	wall_state_map = null
	wall_state_cell = Vector2i(-1, -1)
	wall_state_revision = -1
	path_waypoints.clear()
	path_index = 0
	path_goal = Vector2.ZERO
	path_cooldown = 0.0
	path_request_pending = false
	path_failed = false
	path_failed_gate_open = true
	path_failed_allow_water = false
	path_failed_revision = -1
	separation_timer = 0.0
	cached_separation = Vector2.ZERO
	nearby_units_buffer.clear()
	cooldown_mult = 1.0
	target_scan_timer = 0.0
	anim_last_pos = global_position
	walk_phase = 0.0
	footstep_distance = 0.0
	footstep_count = 0
	facing_sample_position = global_position
	facing_sample_timer = 0.0
	facing_sample_initialized = false
	attack_anim = 0.0
	attack_dir = Vector2.ZERO
	hit_flash = 0.0
	visual_lift = 0.0
	wall_climb_base_scale = Vector2.ONE
	fire_at_will = true
	v2_facing = &"s"
	v2_team = "blue"
	v2_anim = "idle0"
	v2_dying = -1.0
	v2_tint = Color.WHITE
	v2_scale_mult = 1.0
	z_index = 0


func prepare_for_pool() -> void:
	if in_object_pool:
		return
	if is_instance_valid(army_general) and army_general.has_method("release_unit"):
		army_general.release_unit(self)
	var map_renderer := game_ref.get("map_renderer") as MapRenderer \
			if is_instance_valid(game_ref) else null
	if map_renderer != null:
		map_renderer.release_climb_cell(wall_climb_cell, self)
	in_object_pool = true
	if is_in_group("battle_units"):
		remove_from_group("battle_units")
	target = null
	army_general = null
	path_request_pending = false
	path_waypoints.clear()
	nearby_units_buffer.clear()
	for connection: Dictionary in get_signal_connection_list("died"):
		var callback: Callable = connection["callable"]
		if died.is_connected(callback):
			died.disconnect(callback)
	if unit_sprite != null:
		unit_sprite.visible = false
		unit_sprite.modulate = Color.WHITE
	visible = false
	set_process(false)


func set_selected(value: bool) -> void:
	selected = value


func set_shields_raised(value: bool) -> void:
	shields_raised = value


func create_unit_sprite() -> void:
	unit_sprite = get_node("UnitSprite") as Sprite2D
	unit_sprite.region_enabled = false
	unit_sprite.visible = true
	unit_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	v2_active = false
	v2_tint = Color.WHITE
	v2_scale_mult = 1.0
	if sprite_texture_override != null:
		unit_sprite.texture = sprite_texture_override
		unit_sprite.scale = Vector2.ONE * sprite_scale_override
		unit_sprite.position = sprite_offset_override
		return
	unit_sprite.texture = null
	unit_sprite.scale = Vector2.ONE * sprite_scale_override
	unit_sprite.position = sprite_offset_override
	if unit_kind == &"enemy_catapult":
		unit_sprite.texture = PixelThemeScript.frame_texture(&"siege", "catapult/0")
		unit_sprite.scale = Vector2(0.6, 0.6) * sprite_scale_override
		return
	if unit_kind == &"enemy_trebuchet":
		unit_sprite.texture = PixelThemeScript.frame_texture(&"siege", "trebuchet/0")
		unit_sprite.scale = Vector2(0.55, 0.55) * sprite_scale_override
		return
	# Генерал и чемпион врага — тяжёлая конница с отличиями: генерал крупнее и
	# золотистый (плюс знамя и золотая полоса здоровья), чемпион темнее.
	if unit_kind == &"enemy_general":
		v2_tint = Color(1.25, 1.08, 0.6)
		v2_scale_mult = 1.12
	elif unit_kind == &"enemy_champion":
		v2_tint = Color(0.8, 0.62, 0.72)
		v2_scale_mult = 1.18
	var texture_name := _v2_texture_name()
	var team := "blue" if faction == &"defender" else "red"
	if texture_name == "" or not _v2_atlas_exists():
		# Запасной вариант: одиночные спрайты старого формата 32×32.
		var legacy := "militia"
		match unit_kind:
			&"light_sword", &"enemy_heavy": legacy = "swordsman"
			&"pikeman", &"enemy_spear": legacy = "spearman"
			&"archer", &"enemy_archer": legacy = "archer"
			&"crossbow": legacy = "crossbowman"
			&"light_cavalry", &"enemy_cav": legacy = "light_cavalry"
			&"horse_archer": legacy = "light_cavalry"
			&"heavy_cavalry", &"bogatyr", &"enemy_champion", &"enemy_general": legacy = "heavy_cavalry"
			&"varangian": legacy = "swordsman"
			_: legacy = "militia"
		unit_sprite.texture = load("res://Textures/Units/Combat/Legacy/Native/%s_%s.png" % [legacy, team])
		unit_sprite.scale = Vector2.ONE * sprite_scale_override
		unit_sprite.position = sprite_offset_override
		return
	v2_team = team
	unit_sprite.texture = load(_v2_atlas_path())
	unit_sprite.region_enabled = true
	unit_sprite.region_rect = _v2_rect(v2_anim)
	var base_scale := V2_INFANTRY_SCALE if texture_name in V2_INFANTRY_NAMES else V2_MOUNTED_SCALE
	var quality_scale := 2.0 if int(SettingsManager.get_setting(
			"texture_quality", 2)) == 0 else 1.0
	unit_sprite.scale = Vector2.ONE * base_scale * quality_scale \
			* v2_scale_mult * sprite_scale_override
	unit_sprite.position = sprite_offset_override
	v2_active = true


## ---------- Атлас спрайтов v2 (пехота 32×32, конница 48×48) ----------

const V2_FRAME_SIZE := 48.0
const V2_ATLAS_PATH := "res://Textures/Units/Combat/Atlases/Combat_Units__Atlases__pixel_kit_v3__Atlases__units_atlas.png"
const V2_ATLAS_JSON_PATH := "res://Textures/Units/Combat/Atlases/Combat_Units__Atlases__pixel_kit_v3__Atlases__units_atlas.json"
const V2_LOD_ATLAS_PATH := "res://Textures/Units/Combat/Atlases/Combat_Units__Atlases__pixel_kit_v3__Atlases__units_lod.png"
const V2_LOD_ATLAS_JSON_PATH := "res://Textures/Units/Combat/Atlases/Combat_Units__Atlases__pixel_kit_v3__Atlases__units_lod.json"
## Пехота v2: фигура ~21px против ~27px у старых спрайтов 32×32 (замер по
## непрозрачным пикселям) — увеличиваем, чтобы размер на поле сохранился.
## Конница/обозы v2 рисованы в тех же 48×48 клетках, что и старые файлы.
const V2_INFANTRY_SCALE := 1.25
const V2_MOUNTED_SCALE := 1.0
const V2_INFANTRY_NAMES := ["militia", "swordsman", "spearman", "archer", "crossbowman"]
static var _v2_frames: Dictionary = {}
static var _v2_lod_frames: Dictionary = {}
static var _v2_lod_atlas_checked := false
static var _v2_lod_atlas_available := false
static var _v2_atlas_checked := false
static var _v2_atlas_available := false
static var _unit_balance_cache: Dictionary = {}


## Имя типа в атласе v2 для юнита (пусто — кадра нет).
func _v2_texture_name() -> String:
	match unit_kind:
		&"shield", &"enemy", &"enemy_infantry":
			return "militia"
		&"light_sword", &"enemy_heavy":
			return "swordsman"
		&"pikeman", &"enemy_spear":
			return "spearman"
		&"archer", &"enemy_archer":
			return "archer"
		&"crossbow":
			return "crossbowman"
		&"varangian":
			return "swordsman"
		&"horse_archer", &"light_cavalry", &"enemy_cav":
			return "light_cavalry"
		&"heavy_cavalry", &"bogatyr", &"enemy_champion", &"enemy_general":
			return "heavy_cavalry"
	return ""


static func _v2_atlas_exists() -> bool:
	if not _v2_atlas_checked:
		_v2_atlas_checked = true
		_v2_atlas_available = ResourceLoader.exists(V2_ATLAS_PATH) \
				and FileAccess.file_exists(V2_ATLAS_JSON_PATH)
	return _v2_atlas_available


static func _v2_atlas_path() -> String:
	if int(SettingsManager.get_setting("texture_quality", 2)) == 0 \
			and ResourceLoader.exists(V2_LOD_ATLAS_PATH) \
			and FileAccess.file_exists(V2_LOD_ATLAS_JSON_PATH):
		return V2_LOD_ATLAS_PATH
	return V2_ATLAS_PATH


static func _v2_lod_atlas_exists() -> bool:
	if not _v2_lod_atlas_checked:
		_v2_lod_atlas_checked = true
		_v2_lod_atlas_available = ResourceLoader.exists(V2_LOD_ATLAS_PATH) \
				and FileAccess.file_exists(V2_LOD_ATLAS_JSON_PATH)
	return _v2_lod_atlas_available


static func _v2_lod_frame(key: String) -> Rect2:
	if _v2_lod_frames.is_empty() and _v2_lod_atlas_exists():
		var file := FileAccess.open(V2_LOD_ATLAS_JSON_PATH, FileAccess.READ)
		if file != null:
			var parsed: Variant = JSON.parse_string(file.get_as_text())
			if parsed is Dictionary:
				var frames: Dictionary = parsed.get("frames", {})
				for frame_key in frames:
					var rect: Variant = frames[frame_key]
					if not (rect is Array) or rect.size() < 4:
						continue
					_v2_lod_frames[frame_key] = Rect2(float(rect[0]), float(rect[1]),
							float(rect[2]), float(rect[3]))
	var found: Variant = _v2_lod_frames.get(key)
	return found if found is Rect2 else Rect2()


## Прямоугольник кадра «тип/направление/анимация» из JSON-атласа (кэш один на класс).
static func _v2_frame(key: String) -> Rect2:
	if int(SettingsManager.get_setting("texture_quality", 2)) == 0 \
			and _v2_lod_atlas_exists():
		var parts := key.split("/")
		if parts.size() == 4:
			var lod_anim := "idle"
			if parts[3].begins_with("walk"):
				lod_anim = "walk%d" % (int(parts[3].trim_prefix("walk")) % 2)
			elif parts[3].begins_with("attack") or parts[3].begins_with("hurt"):
				lod_anim = "attack"
			var lod_rect := _v2_lod_frame("%s/%s/%s/%s" % [
					parts[0], parts[1], parts[2], lod_anim])
			if lod_rect.size.x > 0.0 and lod_rect.size.y > 0.0:
				return lod_rect
	if _v2_frames.is_empty():
		var file := FileAccess.open(V2_ATLAS_JSON_PATH, FileAccess.READ)
		if file != null:
			var parsed: Variant = JSON.parse_string(file.get_as_text())
			if parsed is Dictionary:
				var frames: Dictionary = parsed.get("frames", {})
				for frame_key in frames:
					var rect: Variant = frames[frame_key]
					if not (rect is Array) or rect.size() < 4:
						continue
					_v2_frames[frame_key] = Rect2(float(rect[0]), float(rect[1]),
							float(rect[2]), float(rect[3]))
	var found: Variant = _v2_frames.get(key)
	if found is Rect2:
		return found
	push_warning("Нет кадра v2: " + key)
	return Rect2(0.0, 0.0, V2_FRAME_SIZE, V2_FRAME_SIZE)


func _v2_rect(anim: String) -> Rect2:
	return _v2_frame("%s/%s/%s/%s" % [_v2_texture_name(), v2_team, v2_facing, anim])


func apply_user_settings(_settings: Dictionary) -> void:
	if not v2_active or unit_sprite == null:
		return
	var texture_name := _v2_texture_name()
	if texture_name.is_empty():
		return
	unit_sprite.texture = load(_v2_atlas_path())
	var quality_scale := 2.0 if int(SettingsManager.get_setting(
			"texture_quality", 2)) == 0 else 1.0
	var base_scale := V2_INFANTRY_SCALE if texture_name in V2_INFANTRY_NAMES \
			else V2_MOUNTED_SCALE
	wall_climb_base_scale = Vector2.ONE * base_scale * quality_scale \
			* v2_scale_mult * sprite_scale_override
	unit_sprite.scale = wall_climb_base_scale
	unit_sprite.region_rect = _v2_rect(v2_anim)


func load_balance() -> Dictionary:
	if not _unit_balance_cache.is_empty():
		return _unit_balance_cache
	var balance := GameConfigScript.unit_balance()
	if not balance.is_empty():
		_unit_balance_cache = balance
		return _unit_balance_cache
	push_error("Missing or invalid unit balance JSON")
	_unit_balance_cache = {"units": {}, "armor_classes": {}}
	return _unit_balance_cache


func _process(delta: float) -> void:
	if v2_dying >= 0.0:
		_tick_visuals(delta)  # доигрываем анимацию смерти и освобождаем узел
		return
	if climbing_wall:
		_tick_wall_climb(delta)
		return
	cooldown = maxf(0.0, cooldown - delta)
	target_scan_timer = maxf(0.0, target_scan_timer - delta)
	attack_anim = maxf(0.0, attack_anim - delta)
	hit_flash = maxf(0.0, hit_flash - delta)
	if height_layer == HeightLayer.WALL_TOP and game_ref != null \
			and game_ref.get("world_map") != null:
		var current_map: WorldMap = game_ref.world_map
		if not current_map.is_fortification_world_point(global_position):
			_fall_from_destroyed_wall(current_map)
	_update_wall_state()
	_tick_visuals(delta)
	if wall_descent_pending and on_wall:
		_descend_toward(delta, wall_descent_ground_point)
		return
	if order_mode == &"stop":
		return
	if move_destination_active:
		if global_position.distance_squared_to(move_destination) > 64.0:
			_step_toward(move_destination, delta)
			return
		move_destination_active = false

	if shields_raised:
		target = _acquire_target()
		if target != null:
			var range_squared := effective_range() ** 2
			if global_position.distance_squared_to(target.global_position) \
					<= range_squared and cooldown <= 0.0:
				_attack_target(target)
		return

	if order_mode == &"hold":
		target = _acquire_target()
		if target != null and global_position.distance_squared_to(
				target.global_position) <= effective_range() ** 2 \
				and cooldown <= 0.0:
				_attack_target(target)
		return

	# ---------- Полевые приказы ИИ-генералов ----------
	if order_mode == &"rally":
		_tick_rally(delta)
		return
	if order_mode == &"raid":
		_tick_raid(delta)
		return
	if order_mode == &"retreat":
		_tick_retreat(delta)
		return
	if order_mode == &"harass":
		_tick_harass(delta)
		return
	if order_mode == &"bombard":
		_tick_bombard(delta)
		return
	if order_mode == &"stand_range":
		_tick_stand_range(delta)
		return
	if order_mode == &"garrison":
		_tick_garrison(delta)
		return

	target = _acquire_target()
	if target == null:
		if faction == &"enemy" and not ai_routed and game_ref != null \
				and game_ref.get("world_map") != null:
			var wm: WorldMap = game_ref.world_map
			if bool(game_ref.get("gate_open")) and not on_wall:
				_step_toward(wm.castle_center_world(), delta)
			elif on_wall:
				_tick_scale_wall(delta)
			elif ai_assault_point != Vector2.ZERO:
				if global_position.distance_squared_to(ai_assault_point) > 2304.0:
					_step_toward(ai_assault_point, delta)
				else:
					_tick_scale_wall(delta)
		return
	var distance_squared := global_position.distance_squared_to(target.global_position)
	if faction == &"enemy" and ai_routed \
			and distance_squared > ai_aggro_range * ai_aggro_range:
		return
	if faction == &"enemy" \
			and distance_squared > ai_aggro_range * ai_aggro_range:
		if ai_assault_point != Vector2.ZERO \
				and global_position.distance_squared_to(ai_assault_point) > 2304.0:
			_step_toward(ai_assault_point, delta)
		elif _should_scale_wall(target):
			_tick_scale_wall(delta, target)
		elif (game_ref != null and bool(game_ref.get("gate_open"))) \
				or ai_assault_point == Vector2.ZERO:
			_step_toward(target.global_position, delta)
		else:
			_step_toward(ai_assault_point, delta)
		return
	if _should_scale_wall(target):
		_tick_scale_wall(delta, target)
		return
	if _is_ranged_kind(unit_kind):
		_tick_ranged_engagement(target, delta)
		return
	if distance_squared <= effective_range() ** 2:
		if cooldown <= 0.0:
			_attack_target(target)
		return
	_step_toward(target.global_position, delta)


func find_target() -> BattleUnit:
	var best: BattleUnit
	var best_score := INF
	var scan_radius := _target_scan_radius()
	var max_dist_sq: float = scan_radius * scan_radius * 1.8
	_sync_game_ref_cache()
	var candidates: Array
	if _has_get_units_near_into or _has_get_units_near:
		candidates = _get_nearby_units(global_position, scan_radius)
	else:
		candidates = get_tree().get_nodes_in_group("battle_units")
	var castle_position: Vector2 = game_ref.castle_center() \
			if faction == &"defender" and _has_castle_center else Vector2.ZERO
	var my_pos := global_position
	for other in candidates:
		if other == self or not is_instance_valid(other):
			continue
		if not other is BattleUnit:
			continue
		var cand: BattleUnit = other as BattleUnit
		if cand.faction == faction or cand.v2_dying >= 0.0 or cand.climbing_wall:
			continue
		if my_pos.distance_squared_to(cand.global_position) > max_dist_sq:
			continue
		var score: float = _target_score(cand, castle_position)
		if score < best_score:
			best = cand
			best_score = score
	return best


func _sync_game_ref_cache() -> void:
	if game_ref == null:
		_cached_game_ref_id = 0
		_has_get_units_near_into = false
		_has_get_units_near = false
		_has_castle_center = false
		return
	var ref_id: int = game_ref.get_instance_id()
	if ref_id == _cached_game_ref_id:
		return
	_cached_game_ref_id = ref_id
	_has_get_units_near_into = game_ref.has_method("get_units_near_into")
	_has_get_units_near = game_ref.has_method("get_units_near")
	_has_castle_center = game_ref.has_method("castle_center")


func _get_nearby_units(center: Vector2, radius: float) -> Array:
	nearby_units_buffer.clear()
	if game_ref == null:
		return nearby_units_buffer
	_sync_game_ref_cache()
	if _has_get_units_near_into:
		game_ref.get_units_near_into(center, radius, nearby_units_buffer)
		return nearby_units_buffer
	if _has_get_units_near:
		return game_ref.get_units_near(center, radius)
	return nearby_units_buffer


func _acquire_target(force_rescan: bool = false) -> BattleUnit:
	if is_instance_valid(target):
		if not _is_valid_target(target):
			target = null
			force_rescan = true
	elif target != null:
		target = null
		force_rescan = true
	if not force_rescan and target_scan_timer > 0.0:
		return target
	target_scan_timer = target_rescan_interval + randf_range(-0.025, 0.025)
	var candidate := find_target()
	if candidate == null:
		return target
	if is_instance_valid(target):
		var castle_pos: Vector2 = _castle_position_for_targeting()
		var current_score := _target_score(target, castle_pos)
		var candidate_score := _target_score(candidate, castle_pos)
		if candidate != target and candidate_score >= current_score * 0.84:
			return target
	target = candidate
	return target


func _is_valid_target(candidate: BattleUnit) -> bool:
	if not is_instance_valid(candidate) or candidate.faction == faction \
			or candidate.v2_dying >= 0.0 or candidate.climbing_wall \
			or not candidate.is_in_group("battle_units"):
		return false
	var scan_radius := _target_scan_radius()
	return global_position.distance_squared_to(candidate.global_position) \
			<= scan_radius * scan_radius * 1.8


func _target_scan_radius() -> float:
	if faction == &"defender":
		return 1050.0 if selected else 620.0
	return maxf(180.0, ai_aggro_range * 1.5 + effective_range())


func _castle_position_for_targeting() -> Vector2:
	_sync_game_ref_cache()
	if _has_castle_center:
		return game_ref.castle_center()
	return Vector2.ZERO


func _target_score(candidate: BattleUnit, castle_position: Vector2) -> float:
	var distance_squared := global_position.distance_squared_to(candidate.global_position)
	var health_ratio := clampf(candidate.hp / maxf(1.0, candidate.max_hp), 0.0, 1.0)
	var score := distance_squared * (0.88 + health_ratio * 0.24)
	if candidate.target == self:
		score *= 0.84
	if faction == &"defender":
		if candidate.unit_kind in [&"enemy_catapult", &"enemy_trebuchet"]:
			score *= 0.48
		elif candidate.unit_kind == &"enemy_general":
			score *= 0.62
		elif candidate.unit_kind == &"enemy_champion":
			score *= 0.82
		if unit_kind == &"pikeman" and _is_cavalry_kind(candidate.unit_kind):
			score *= 0.62
		elif _is_cavalry_kind(unit_kind) and _is_ranged_kind(candidate.unit_kind):
			score *= 0.78
		if castle_position != Vector2.ZERO:
			var castle_distance_squared := candidate.global_position.distance_squared_to(castle_position)
			score *= lerpf(0.68, 1.0, clampf(
					castle_distance_squared / (650.0 * 650.0), 0.0, 1.0))
		if not on_wall and candidate.on_wall and not _is_ranged_kind(unit_kind):
			score *= 1.18
	else:
		if _is_cavalry_kind(unit_kind) and _is_ranged_kind(candidate.unit_kind):
			score *= 0.72
		if candidate.selected:
			score *= 0.88
	return score


func _is_ranged_kind(kind: StringName) -> bool:
	return kind in [&"archer", &"crossbow", &"horse_archer", &"enemy_archer"]


func _is_cavalry_kind(kind: StringName) -> bool:
	return kind in [&"light_cavalry", &"heavy_cavalry", &"horse_archer",
			&"enemy_cav", &"enemy_champion", &"enemy_general"]


func _tick_ranged_engagement(victim: BattleUnit, delta: float) -> void:
	var attack_distance := effective_range()
	var distance_squared := global_position.distance_squared_to(victim.global_position)
	if distance_squared <= attack_distance * attack_distance:
		if cooldown <= 0.0:
			_attack_target(victim)
		if not _is_ranged_kind(victim.unit_kind) \
				and distance_squared < (attack_distance * 0.48) ** 2:
			var away := (global_position - victim.global_position).normalized()
			if away == Vector2.ZERO:
				away = Vector2.RIGHT.rotated(float(get_instance_id() % 360) * TAU / 360.0)
			_step_toward(global_position + away * maxf(48.0, attack_distance * 0.5), delta)
	else:
		var direction := (victim.global_position - global_position).normalized()
		var preferred_gap := minf(attack_distance * 0.72, 180.0)
		_step_toward(victim.global_position - direction * preferred_gap, delta)
func take_damage(amount: float, source: Vector2, damage_kind: StringName = &"melee", pierce: float = 0.0) -> void:
	if v2_dying >= 0.0:
		return  # уже умирает
	if climbing_wall and wall_climb_via_tower:
		return
	var block := armor_melee if damage_kind == &"melee" else armor_ranged
	# Осадный удар (камни/брёвна): по правилам ТЗ игнорирует броню цели.
	if damage_kind == &"siege":
		if siege_ignores_armor:
			pierce = 1.0
		else:
			block = armor_ranged
	# Строй (черепаха/круг) даёт дополнительную защиту от стрел.
	elif damage_kind == &"ranged" and form_ranged_block > 0.0:
		block = maxf(block, form_ranged_block)
	if shields_raised and damage_kind != &"siege":
		block = maxf(block, 0.55 if damage_kind == &"melee" else 0.65)
	# Укрытие парапета: стрелковый урон по стоящим на стене ослаблен.
	if damage_kind == &"ranged" and on_wall:
		amount *= wall_cover_ranged_mult
	# Стоящий на стене недосягаем для ближнего боя с земли.
	if on_wall and damage_kind == &"melee" and not _point_on_wall(source):
		block = maxf(block, 0.45)
	if faction == &"defender" and game_ref != null \
			and game_ref.get("course_manager") != null:
		var course_modifiers: Dictionary = game_ref.course_manager.get_modifiers()
		if float(course_modifiers.get("trade_armor_mult", 1.0)) > 1.0:
			block = minf(0.85, block + 0.10)
	# Броня из припасов добавляется к классу брони (потолок 85%).
	block = clampf(block + extra_block, 0.0, 0.85)
	var effective_block := block * (1.0 - pierce)
	hp -= amount * (1.0 - effective_block)
	hit_flash = 0.14
	if hp <= 0.0:
		died.emit(self)
		_start_v2_death()
	queue_redraw()


## Смерть с анимацией: сразу выбываем из группы и приказов, узел освобождается
## после последнего кадра.
func _start_v2_death() -> void:
	Sfx.play("death_male", global_position)
	v2_dying = 0.0  # защита от повторного died.emit в тот же кадр
	if not v2_active or unit_sprite == null:
		_recycle_or_free()
		return
	remove_from_group("battle_units")
	selected = false
	target = null
	order_mode = &"stop"
	queue_redraw()


func _recycle_or_free() -> void:
	if is_instance_valid(game_ref) \
			and game_ref.has_method("recycle_battle_unit"):
		game_ref.call("recycle_battle_unit", self)
	else:
		queue_free()


## ---------- Обработчики полевых приказов ----------

func _step_toward(point: Vector2, delta: float) -> void:
	path_cooldown = maxf(0.0, path_cooldown - delta)
	if path_request_pending:
		if path_goal.distance_squared_to(point) > 56.0 * 56.0:
			path_goal = point
		return
	var wm: WorldMap = game_ref.world_map if game_ref != null else null
	var gate_open := bool(game_ref.get("gate_open")) if game_ref != null else true
	var allow_water := faction == &"enemy"
	if path_failed and wm != null and path_goal.distance_squared_to(point) <= 56.0 * 56.0 \
			and path_failed_gate_open == gate_open \
			and path_failed_allow_water == allow_water \
			and path_failed_revision == wm.navigation_revision:
		return
	var route_is_current := not path_waypoints.is_empty() \
			and path_goal.distance_squared_to(point) <= 56.0 * 56.0 \
			and (wm == null or path_revision == wm.navigation_revision) \
			and path_gate_open == gate_open
	if not route_is_current:
		# Проверяем прямую видимость только при создании/смене маршрута,
		# а не повторяем дорогой проход по всей сетке каждый кадр.
		if _line_passable(global_position, point):
			_drop_path()
			_try_step(_separated_direction(point - global_position, delta)
					* speed * form_speed_mult * course_speed_mult * delta)
			return
		if path_cooldown <= 0.0:
			_request_path(point)
	if path_waypoints.is_empty():
		return
	while path_index < path_waypoints.size() \
			and global_position.distance_squared_to(path_waypoints[path_index]) < 100.0:
		path_index += 1
	if path_index >= path_waypoints.size():
		if global_position.distance_squared_to(point) <= 12.0 * 12.0:
			return
		if path_cooldown <= 0.0:
			_request_path(point)
		return
	var waypoint := path_waypoints[path_index]
	_try_step(_separated_direction(waypoint - global_position, delta)
			* speed * form_speed_mult * course_speed_mult * delta)


func _separated_direction(desired: Vector2, delta: float) -> Vector2:
	var direction := desired.normalized()
	if game_ref == null:
		return direction
	_sync_game_ref_cache()
	if not _has_get_units_near_into and not _has_get_units_near:
		return direction
	separation_timer -= delta
	if separation_timer <= 0.0:
		cached_separation = _calculate_separation()
		separation_timer = separation_refresh_interval + randf_range(0.0, 0.04)
	if cached_separation.length_squared() < 0.001:
		return direction
	var adjusted := (direction + cached_separation * 0.9).normalized()
	if adjusted == Vector2.ZERO or not _tile_passable(global_position + adjusted * 4.0):
		return direction
	return adjusted


func _calculate_separation() -> Vector2:
	var separation := Vector2.ZERO
	var radius := unit_separation_radius
	var radius_sq := radius * radius
	var inv_radius := 1.0 / maxf(radius, 0.001)
	var my_pos := global_position
	var checked := 0
	for ally in _get_nearby_units(my_pos, radius):
		if checked >= MAX_SEPARATION_NEIGHBORS:
			break
		if ally == self:
			continue
		if not ally is BattleUnit or ally.climbing_wall \
				or ally.height_layer != height_layer:
			continue
		var away: Vector2 = my_pos - ally.global_position
		var distance_squared := away.length_squared()
		if distance_squared >= radius_sq:
			continue
		if distance_squared < 0.001:
			var id_difference: int = get_instance_id() - ally.get_instance_id()
			var angle := float(abs(id_difference) % 360) * TAU / 360.0
			if id_difference < 0:
				angle += PI
			separation += Vector2.RIGHT.rotated(angle)
		else:
			var dist := sqrt(distance_squared)
			separation += (away / dist) * (1.0 - dist * inv_radius)
		checked += 1
	return separation


func _attack_target(victim: BattleUnit) -> void:
	if not fire_at_will and _is_ranged_kind(unit_kind):
		return
	var outgoing := damage * morale_mult * damage_mult * aura_damage_mult
	if game_ref != null and game_ref.get("course_manager") != null:
		var course_modifiers: Dictionary = game_ref.course_manager.get_modifiers()
		outgoing *= float(course_modifiers.get("ration_damage", 1.0))
		if faction == &"defender":
			outgoing *= float(course_modifiers.get("trade_attack_mult", 1.0))
	if unit_kind in [&"pikeman", &"enemy_spear"] \
			and victim.unit_kind in [&"light_cavalry", &"heavy_cavalry", &"enemy_cav"]:
		outgoing *= vs_cavalry_mult
	if not charge_used and unit_kind in [&"light_cavalry", &"heavy_cavalry", &"enemy_cav", &"enemy_champion"]:
		outgoing *= charge_bonus * form_charge_mult
		charge_used = true
	var damage_kind := &"ranged" if unit_kind in [
		&"archer", &"crossbow", &"horse_archer", &"enemy_archer"] else &"melee"
	if unit_kind in [&"enemy_catapult", &"enemy_trebuchet"]:
		damage_kind = &"siege"  # камни/брёвна: игнорируют броню (rules ТЗ)
	if damage_kind == &"ranged" or damage_kind == &"siege":
		var projectile_kind := "projectile/arrow"
		if unit_kind == &"crossbow":
			projectile_kind = "projectile/bolt"
		elif damage_kind == &"siege":
			projectile_kind = "projectile/boulder" \
					if unit_kind == &"enemy_trebuchet" else "projectile/stone"
		if not _launch_ranged_projectile(victim, outgoing, projectile_kind, damage_kind):
			return
	else:
		victim.take_damage(outgoing, global_position, damage_kind, pierce_ratio)
		_play_attack_sound(victim, damage_kind)
	cooldown = attack_cooldown * cooldown_mult
	# Анимация выпада в сторону жертвы.
	attack_anim = 0.18
	attack_dir = (victim.global_position - global_position).normalized()


func _launch_ranged_projectile(victim: BattleUnit, amount: float,
		projectile_kind: String = "projectile/arrow",
		projectile_damage_kind: StringName = &"ranged") -> bool:
	var projectile_parent: Node = game_ref if is_instance_valid(game_ref) else get_parent()
	if projectile_parent == null:
		push_warning("Cannot fire ranged projectile without a scene parent")
		return false
	var projectile: ArrowProjectile
	if projectile_parent.has_method("acquire_ranged_projectile"):
		projectile = projectile_parent.call("acquire_ranged_projectile") as ArrowProjectile
	else:
		projectile = RangedProjectileScene.instantiate() as ArrowProjectile
		projectile_parent.add_child(projectile)
	if projectile == null:
		return false
	projectile.global_position = global_position + Vector2(0.0, -6.0)
	projectile.launch(victim, amount, pierce_ratio, global_position,
			projectile_kind, projectile_damage_kind)
	Sfx.projectile(projectile_kind, "fire", global_position)
	return true


func _play_attack_sound(victim: BattleUnit, damage_kind: StringName) -> void:
	if unit_kind in [&"pikeman", &"enemy_spear"]:
		Sfx.play("spear_thrust", global_position)
		Sfx.play("spear_hit", victim.global_position)
	elif unit_kind in [&"light_cavalry", &"heavy_cavalry", &"enemy_cav",
			&"enemy_champion", &"enemy_general", &"bogatyr"]:
		Sfx.play("cavalry_impact", victim.global_position)
	elif unit_kind in [&"shield", &"enemy", &"enemy_infantry"]:
		Sfx.play("militia_hit", victim.global_position)
	else:
		Sfx.play("sword_swing", global_position)
		Sfx.play("sword_hit_shield" if victim.shields_raised else "sword_hit_flesh",
				victim.global_position)


func _tick_rally(delta: float) -> void:
	# Во время сбора и перестроения не вступаем в бой.
	var rally := ai_rally_point if ai_rally_point != Vector2.ZERO else global_position
	if global_position.distance_squared_to(rally) > 64.0:
		_step_toward(rally, delta)


func _tick_raid(delta: float) -> void:
	# Рейдеры игнорируют бой: их цель — обозы с едой.
	var wagon: Node = _nearest_wagon()
	if wagon == null:
		order_mode = &"search"
		return
	if global_position.distance_squared_to(wagon.global_position) <= 900.0:
		if cooldown <= 0.0:
			wagon.take_damage(damage * morale_mult, global_position)
			cooldown = attack_cooldown * cooldown_mult
	else:
		_step_toward(wagon.global_position, delta)


func _nearest_wagon() -> Node:
	if game_ref == null:
		return null
	var best: Node = null
	var best_distance_squared := INF
	for wagon in game_ref.get_wagons():
		if is_instance_valid(wagon):
			var distance_squared := global_position.distance_squared_to(wagon.global_position)
			if distance_squared < best_distance_squared:
				best_distance_squared = distance_squared
				best = wagon
	return best


func _tick_retreat(delta: float) -> void:
	# Отходим, отбиваясь на ходу.
	target = _acquire_target()
	if target != null and global_position.distance_squared_to(target.global_position) \
			<= effective_range() ** 2 \
			and cooldown <= 0.0:
		_attack_target(target)
	var point := retreat_point if retreat_point != Vector2.ZERO else ai_rally_point
	if point != Vector2.ZERO:
		_step_toward(point, delta)


func _tick_harass(delta: float) -> void:
	# Вылазка: подходим на выстрел, бьём, отходим, если прижали.
	harass_timer -= delta
	if harass_timer <= 0.0:
		order_mode = &"search"
		return
	target = _acquire_target()
	if target == null:
		if global_position.distance_squared_to(harass_anchor) > 100.0:
			_step_toward(harass_anchor, delta)
		return
	var distance_squared := global_position.distance_squared_to(target.global_position)
	if distance_squared < 4900.0:
		var away := (global_position - target.global_position).normalized()
		_try_step(away * speed * form_speed_mult * course_speed_mult * delta)
	elif distance_squared <= effective_range() ** 2:
		if cooldown <= 0.0:
			_attack_target(target)
	else:
		_step_toward(target.global_position, delta)


func _tick_bombard(delta: float) -> void:
	# Осадные машины держат позицию и обстреливают защитников, не стены.
	if game_ref == null:
		return
	target = _acquire_target()
	if target != null:
		var distance_squared := global_position.distance_squared_to(target.global_position)
		if distance_squared <= attack_range * attack_range:
			if cooldown <= 0.0:
				_attack_target(target)
			return
	var position := ai_rally_point if ai_rally_point != Vector2.ZERO \
			else ai_assault_point
	if position != Vector2.ZERO \
			and global_position.distance_squared_to(position) > 256.0:
		_step_toward(position, delta)


func _draw() -> void:
	var health_ratio := clampf(hp / max_hp, 0.0, 1.0)
	if bool(SettingsManager.get_setting("shadows", true)) and not on_wall:
		draw_circle(Vector2(2.0, 5.0), 6.0, Color(0.0, 0.0, 0.0, 0.22))
	var show_health := SettingsManager.should_show_health_bar(selected, hp, max_hp)
	if unit_kind in [&"enemy_catapult", &"enemy_trebuchet"]:
		# Тело машины рисует спрайт из siege/; здесь только полоса здоровья.
		if show_health:
			draw_rect(Rect2(-11.0, -30.0, 22.0, 2.5), Color(0.12, 0.12, 0.12))
			draw_rect(Rect2(-11.0, -30.0, 22.0 * health_ratio, 2.5),
					Color(0.9, 0.5, 0.2))
		return
	if selected and _is_ranged_kind(unit_kind):
		draw_arc(Vector2.ZERO, effective_range(), 0.0, TAU, 96,
				Color(0.35, 0.8, 1.0, 0.18), 2.0, true)
	var bar_width := 14.0
	var bar_color := Color(0.2, 0.85, 0.3)
	if faction == &"enemy":
		bar_color = Color(0.9, 0.3, 0.25)
	if is_general_banner:
		# Знамя генерала: древко, вымпел, золотая полоска здоровья
		draw_line(Vector2(0.0, 2.0), Vector2(0.0, -26.0), Color(0.35, 0.22, 0.12), 2.0)
		draw_polygon(PackedVector2Array([
			Vector2(0.0, -26.0), Vector2(16.0, -22.0), Vector2(0.0, -18.0)
		]), PackedColorArray([Color(0.75, 0.15, 0.12)]))
		draw_circle(Vector2(0.0, -26.0), 3.0, Color(0.95, 0.85, 0.3))
		if show_health:
			draw_rect(Rect2(-9.0, -16.0, 18.0, 3.5), Color(0.12, 0.12, 0.12))
			draw_rect(Rect2(-9.0, -16.0, 18.0 * health_ratio, 3.5),
					Color(0.95, 0.8, 0.25))
	elif unit_kind == &"enemy_general":
		pass
	else:
		if show_health:
			var bar_y := -17.0 if v2_active else -12.0
			draw_rect(Rect2(-7.0, bar_y, bar_width, 2.5), Color(0.12, 0.12, 0.12))
			draw_rect(Rect2(-7.0, bar_y, bar_width * health_ratio, 2.5), bar_color)
	if selected:
		draw_circle(Vector2.ZERO, 10.0, Color(1.0, 0.82, 0.25, 0.15), false, 2.0)
	if shields_raised:
		draw_rect(Rect2(-10.0, -3.0, 20.0, 6.0), Color(0.75, 0.82, 0.9))
## ---------- Передвижение с препятствиями (вода/стены/закрытые ворота) ----------

## Виден ли прямой путь: замер тайлов по линии каждые 8 пикселей.
func _line_passable(from: Vector2, to: Vector2) -> bool:
	var wm: WorldMap = game_ref.world_map if game_ref != null else null
	if wm == null:
		return true
	var gate_open := bool(game_ref.get("gate_open"))
	var allow_walls := on_wall
	var allow_water := faction == &"enemy"
	return wm.navigation_segment_passable(from, to,
			navigation_collision_radius(), gate_open, allow_walls, allow_water)


func navigation_collision_radius() -> float:
	if navigation_radius_override > 0.0:
		return navigation_radius_override
	var mounted_or_siege := unit_kind in [
		&"horse_archer", &"light_cavalry", &"heavy_cavalry", &"enemy_cav",
		&"enemy_general", &"enemy_champion", &"bogatyr",
		&"enemy_catapult", &"enemy_trebuchet",
	]
	var base_radius := LARGE_UNIT_NAVIGATION_RADIUS \
			if mounted_or_siege else INFANTRY_NAVIGATION_RADIUS
	return minf(LARGE_UNIT_NAVIGATION_RADIUS,
			base_radius * maxf(1.0, sprite_scale_override))


## Маршрут по сетке от текущей клетки к цели.
func _request_path(point: Vector2) -> void:
	if path_request_pending:
		path_goal = point
		return
	path_cooldown = 0.4
	path_goal = point
	path_waypoints = PackedVector2Array()
	path_index = 0
	path_failed = false
	path_request_pending = true
	if game_ref != null and game_ref.has_method("queue_unit_path_request"):
		game_ref.call("queue_unit_path_request", self)
		return
	resolve_path_request()


func issue_wall_order(point: Vector2) -> void:
	garrison_point = point
	wall_entry_point = Vector2.ZERO
	wall_approach_point = Vector2.ZERO
	wall_route_retry_timer = 0.0
	move_destination_active = false
	wall_descent_pending = false
	wall_exit_after_climb = false
	order_mode = &"garrison"
	target = null
	_drop_path()


func issue_ground_order(point: Vector2) -> void:
	wall_entry_point = Vector2.ZERO
	wall_approach_point = Vector2.ZERO
	wall_route_retry_timer = 0.0
	if on_wall:
		wall_descent_ground_point = point
		wall_descent_pending = true
		move_destination = point
		move_destination_active = true
		order_mode = &"search"
		target = null
		_drop_path()
		return
	if climbing_wall:
		if wall_climb_via_tower and wall_descent_pending:
			wall_descent_ground_point = point
			move_destination = point
			move_destination_active = true
			order_mode = &"search"
			target = null
			_drop_path()
			return
		wall_dismount_target = point
		wall_exit_after_climb = true
		move_destination = point
		move_destination_active = true
		order_mode = &"search"
		target = null
		_drop_path()
		return
	move_destination = point
	move_destination_active = true
	if order_mode in [&"stop", &"garrison", &"stand_range"]:
		order_mode = &"search"


func resolve_path_request() -> void:
	path_request_pending = false
	if game_ref == null or game_ref.get("world_map") == null:
		path_failed = true
		return
	var wm: WorldMap = game_ref.world_map
	path_failed_gate_open = bool(game_ref.get("gate_open"))
	path_failed_allow_water = faction == &"enemy"
	path_failed_revision = wm.navigation_revision
	var found := wm.find_path_world(global_position, path_goal,
			path_failed_gate_open, path_failed_allow_water)
	path_revision = wm.navigation_revision
	path_gate_open = path_failed_gate_open
	if not found.is_empty():
		path_waypoints = _compress_path(found, global_position)
		path_index = 0
		path_failed = false
	else:
		path_failed = true


func _compress_path(points: PackedVector2Array, origin: Vector2) -> PackedVector2Array:
	if points.size() <= 2:
		return points
	var compressed := PackedVector2Array()
	compressed.append(points[0])
	var previous_direction := Vector2(
			sign(points[0].x - origin.x), sign(points[0].y - origin.y))
	for index in range(1, points.size()):
		var step := points[index] - points[index - 1]
		var direction := Vector2(sign(step.x), sign(step.y))
		if direction != previous_direction \
				and compressed[compressed.size() - 1] != points[index - 1]:
			compressed.append(points[index - 1])
		previous_direction = direction
	if compressed[compressed.size() - 1] != points[points.size() - 1]:
		compressed.append(points[points.size() - 1])
	return compressed


func _drop_path() -> void:
	path_waypoints = PackedVector2Array()
	path_index = 0
	path_request_pending = false
	path_failed = false

func _tile_passable(point: Vector2) -> bool:
	if game_ref == null or game_ref.get("world_map") == null:
		return true
	var wm: WorldMap = game_ref.world_map
	return wm.is_navigation_position_passable(point,
			navigation_collision_radius(), bool(game_ref.get("gate_open")),
			on_wall or climbing_wall, faction == &"enemy")


## Шаг со скольжением вдоль препятствия: если прямо нельзя,
## пробуем по X и по Y отдельно.
func _try_step(step: Vector2, slow_for_river: bool = true) -> void:
	if game_ref != null and game_ref.get("course_manager") != null:
		var course_modifiers: Dictionary = game_ref.course_manager.get_modifiers()
		step *= float(course_modifiers.get("ration_movement_speed", 1.0))
	if on_wall and game_ref != null and game_ref.get("world_map") != null:
		var wm: WorldMap = game_ref.world_map
		var proposed_position := global_position + step
		if not wm.is_fortification_world_point(proposed_position):
			wall_descent_ground_point = proposed_position
			wall_descent_pending = true
			return
	if slow_for_river and game_ref != null \
			and game_ref.get("world_map") != null:
		var river_map: WorldMap = game_ref.world_map
		var start_cell := river_map.to_grid(global_position)
		var end_cell := river_map.to_grid(global_position + step)
		var start_tile := river_map.get_tile(start_cell.x, start_cell.y)
		var end_tile := river_map.get_tile(end_cell.x, end_cell.y)
		var crosses_shallow := start_tile == WorldMap.Tile.SHALLOW_WATER \
				or end_tile == WorldMap.Tile.SHALLOW_WATER
		var enemy_crosses_legacy_water := faction == &"enemy" \
				and (start_tile == WorldMap.Tile.WATER \
						or end_tile == WorldMap.Tile.WATER)
		if crosses_shallow:
			step *= shallow_water_speed_mult
		elif enemy_crosses_legacy_water:
			step *= RIVER_CROSSING_SPEED_MULT
	var next := global_position + step
	if _tile_passable(next) and _can_move_without_crossing(next):
		global_position = next
	elif _tile_passable(Vector2(next.x, global_position.y)) \
			and _can_move_without_crossing(Vector2(next.x, global_position.y)):
		global_position = Vector2(next.x, global_position.y)
	elif _tile_passable(Vector2(global_position.x, next.y)) \
			and _can_move_without_crossing(Vector2(global_position.x, next.y)):
		global_position = Vector2(global_position.x, next.y)


func _can_move_without_crossing(destination: Vector2) -> bool:
	if game_ref == null:
		return true
	var movement := destination - global_position
	if movement.length_squared() < 0.001:
		return true
	var wm: WorldMap = game_ref.world_map if game_ref.get("world_map") != null else null
	if wm != null and movement.length_squared() > float(WorldMap.NAV_CELL_SIZE * WorldMap.NAV_CELL_SIZE):
		if not wm.navigation_segment_passable(global_position,
				destination, navigation_collision_radius(),
				bool(game_ref.get("gate_open")), on_wall or climbing_wall,
				faction == &"enemy"):
			return false
	if not game_ref.has_method("get_units_near_into") \
			and not game_ref.has_method("get_units_near"):
		return true
	var midpoint := (global_position + destination) * 0.5
	var own_radius := navigation_collision_radius()
	var search_radius := own_radius + LARGE_UNIT_NAVIGATION_RADIUS \
			+ movement.length() * 0.5
	for other in _get_nearby_units(midpoint, search_radius):
		if not is_instance_valid(other) or other == self or not other is BattleUnit \
				or other.v2_dying >= 0.0 or other.climbing_wall \
				or other.height_layer != height_layer:
			continue
		var min_center_distance := maxf(min_unit_center_distance,
				own_radius + other.navigation_collision_radius())
		var min_distance_squared := min_center_distance * min_center_distance
		var current_distance_squared := global_position.distance_squared_to(
				other.global_position)
		var along_movement := clampf(
				(other.global_position - global_position).dot(movement)
						/ movement.length_squared(), 0.0, 1.0)
		var closest_point := global_position + movement * along_movement
		var closest_distance_squared := closest_point.distance_squared_to(
				other.global_position)
		if current_distance_squared >= min_distance_squared:
			if closest_distance_squared < min_distance_squared:
				return false
		elif closest_distance_squared < current_distance_squared - 0.01:
			return false
	return true


func effective_range() -> float:
	var range_multiplier := 1.3 if on_wall else 1.0
	if on_wall and faction == &"defender" and _is_ranged_kind(unit_kind):
		range_multiplier *= wall_archer_range_mult
	return attack_range * range_multiplier


func _point_on_wall(point: Vector2) -> bool:
	if game_ref == null or game_ref.get("world_map") == null:
		return false
	var wm: WorldMap = game_ref.world_map
	var cell := wm.to_grid(point)
	var tile: int = wm.get_tile(cell.x, cell.y)
	return tile == WorldMap.Tile.WALL or tile == WorldMap.Tile.GATE


func _update_wall_state() -> void:
	if game_ref == null or game_ref.get("world_map") == null:
		on_wall = false
		wall_state_map = null
		wall_state_cell = Vector2i(-1, -1)
		wall_state_revision = -1
		return
	var wm: WorldMap = game_ref.world_map
	var cell := wm.to_grid(global_position)
	if wm == wall_state_map and cell == wall_state_cell \
			and wm.navigation_revision == wall_state_revision:
		return
	wall_state_map = wm
	wall_state_cell = cell
	wall_state_revision = wm.navigation_revision
	var tile: int = wm.get_tile(cell.x, cell.y)
	# Наземные юниты, идущие через открытые ворота, НЕ должны подниматься на стену.
	on_wall = tile == WorldMap.Tile.WALL or (on_wall and tile == WorldMap.Tile.GATE)


## ---------- Процедурная анимация ----------

func _is_on_screen() -> bool:
	if game_ref == null:
		return true
	var rect: Rect2 = game_ref.camera_visible_rect
	if rect.size.x <= 0.0:
		return true
	return rect.has_point(global_position)


func _tick_visuals(delta: float) -> void:
	if v2_dying < 0.0 and not climbing_wall and not selected and not _is_on_screen():
		return
	if unit_sprite == null:
		return
	if v2_dying >= 0.0:
		# Пять кадров смерти, затем растворение и queue_free.
		v2_dying += delta
		var death_anim := "dead%d" % clampi(int(v2_dying / 0.1), 0, 4)
		if v2_active:
			unit_sprite.region_rect = _v2_rect(death_anim)
			unit_sprite.modulate = Color(1.0, 1.0, 1.0,
					1.0 - clampf((v2_dying - 0.5) / 0.4, 0.0, 1.0))
		if v2_dying > 0.9:
			_recycle_or_free()
		return
	var moved := global_position - anim_last_pos
	var walking := moved.length() > 0.4
	anim_last_pos = global_position
	if moved.length() > 0.1:
		footstep_distance += moved.length()
		if footstep_distance >= 18.0:
			footstep_distance = fposmod(footstep_distance, 18.0)
			var footstep_frame := 0 if footstep_count % 2 == 0 else 4
			footstep_count += 1
			Sfx.unit_frame(str(balance_key), "walk", footstep_frame, global_position,
					_footstep_surface())
	if not facing_sample_initialized:
		facing_sample_position = global_position
		facing_sample_initialized = true
	facing_sample_timer += delta
	if walking:
		walk_phase += delta * 11.0
	if facing_sample_timer >= 0.12:
		var facing_delta := global_position - facing_sample_position
		if facing_delta.length_squared() >= 2.25:
			if absf(facing_delta.x) >= absf(facing_delta.y):
				v2_facing = &"e" if facing_delta.x > 0.0 else &"w"
			else:
				v2_facing = &"s" if facing_delta.y > 0.0 else &"n"
		facing_sample_position = global_position
		facing_sample_timer = fposmod(facing_sample_timer, 0.12)
	if v2_active:
		_update_v2_frame(walking)
	else:
		_update_siege_sprite_frame()
	var bob := (sin(walk_phase) * 1.6) if walking and not v2_active else 0.0
	var lift_target := -9.0 * (1.0 if on_wall else wall_climb_progress)
	visual_lift = lerpf(visual_lift, lift_target, minf(1.0, delta * 9.0))
	var lift := visual_lift
	var lunge := Vector2.ZERO
	if attack_anim > 0.0:
		lunge = attack_dir * 4.5 * (attack_anim / 0.18)
	var climb_scale := lerpf(0.85, 1.0, clampf(wall_climb_progress, 0.0, 1.0)) \
			if climbing_wall else 1.0
	unit_sprite.scale = wall_climb_base_scale * climb_scale
	unit_sprite.position = sprite_offset_override + Vector2(0.0, bob + lift) + lunge
	if hit_flash > 0.0 and bool(SettingsManager.get_setting("combat_effects", true)):
		unit_sprite.modulate = Color(1.8, 0.5, 0.5)
	else:
		unit_sprite.modulate = v2_tint if v2_active else Color(1.0, 1.0, 1.0)


func _update_siege_sprite_frame() -> void:
	var frame_name := ""
	match unit_kind:
		&"enemy_catapult":
			frame_name = "catapult"
		&"enemy_trebuchet":
			frame_name = "trebuchet"
	if frame_name.is_empty():
		return
	var frame_index := "1" if attack_anim > 0.0 else "0"
	unit_sprite.texture = PixelThemeScript.frame_texture(
			&"siege", frame_name + "/" + frame_index)


## Выбор кадра атласа v2 по состоянию: выпад → урон → шаг → покой.
func _update_v2_frame(walking: bool) -> void:
	var anim := "idle0"
	if attack_anim > 0.0:
		# Выпад: 6 кадров за 0.18 с.
		var phase := 1.0 - attack_anim / 0.18
		anim = "attack%d" % clampi(int(phase * 6.0), 0, 5)
	elif hit_flash > 0.0 \
			and bool(SettingsManager.get_setting("combat_effects", true)):
		anim = "hurt0"
	elif walking:
		anim = "walk%d" % clampi(int(fposmod(walk_phase / TAU, 1.0) * 8.0), 0, 7)
	else:
		anim = "idle%d" % clampi(int(fposmod(walk_phase / TAU, 1.0) * 4.0), 0, 3)
	v2_anim = anim
	var rect := _v2_rect(anim)
	if unit_sprite.region_rect != rect:
		unit_sprite.region_rect = rect  # спрайт перерисуется сам, без redraw родителя


func _footstep_surface() -> String:
	if game_ref == null or game_ref.get("world_map") == null:
		return "grass"
	var wm: WorldMap = game_ref.world_map
	var cell := wm.to_grid(global_position)
	var tile: int = wm.get_tile(cell.x, cell.y)
	if tile in [WorldMap.Tile.WALL, WorldMap.Tile.GATE, WorldMap.Tile.KEEP,
			WorldMap.Tile.COURTYARD, WorldMap.Tile.ROAD]:
		return "stone"
	if tile == WorldMap.Tile.BRIDGE:
		return "wood"
	return "grass"


## ---------- Новые приказы игрока ----------

func _tick_stand_range(delta: float) -> void:
	# «Стать на расстоянии»: не подпускать врага, держать дистанцию.
	target = _acquire_target()
	if target == null:
		return
	var distance_squared := global_position.distance_squared_to(target.global_position)
	var ideal := effective_range() * 0.8
	if distance_squared < ideal * ideal:
		_try_step((global_position - target.global_position).normalized()
				* speed * form_speed_mult * course_speed_mult * delta)
	elif distance_squared > effective_range() ** 2:
		_try_step((target.global_position - global_position).normalized()
				* speed * form_speed_mult * course_speed_mult * delta)
	elif cooldown <= 0.0:
		_attack_target(target)


func _tick_garrison(delta: float) -> void:
	# Гарнизон: подняться по ближайшей башне, затем идти по стене к своей точке.
	if game_ref == null or game_ref.get("world_map") == null:
		order_mode = &"hold"
		return
	if not on_wall:
		wall_route_retry_timer = maxf(0.0, wall_route_retry_timer - delta)
		vertical_state = VerticalState.APPROACHING_TOWER
		if wall_entry_point == Vector2.ZERO or wall_approach_point == Vector2.ZERO:
			if wall_route_retry_timer > 0.0:
				return
			var route := nearest_climb_route(global_position)
			if route.is_empty():
				order_mode = &"hold"
				return
			wall_entry_point = route["climb"]
			wall_approach_point = route["approach"]
		if global_position.distance_squared_to(wall_approach_point) > 1296.0:
			_step_toward(wall_approach_point, delta)
			return
		if wall_route_retry_timer > 0.0:
			return
		if not _climb_onto_wall(wall_entry_point):
			var wm: WorldMap = game_ref.world_map
			var renderer := game_ref.get("map_renderer") as MapRenderer
			if renderer != null and renderer.is_climb_cell_busy(
					wm.to_grid(wall_entry_point), self):
				wall_entry_point = Vector2.ZERO
				wall_approach_point = Vector2.ZERO
				_drop_path()
			wall_route_retry_timer = 0.3
			return
		if climbing_wall:
			return
	_walk_wall_toward(delta, garrison_point)
	target = _acquire_target()
	if target != null and global_position.distance_squared_to(target.global_position) \
			<= effective_range() ** 2 \
			and cooldown <= 0.0:
		_attack_target(target)


## ---------- Штурм стен: подъём/спуск/ходьба по периметру ----------

func nearest_climb_route(from_point: Vector2) -> Dictionary:
	if game_ref == null or game_ref.get("world_map") == null:
		return {}
	var wm: WorldMap = game_ref.world_map
	var inside_castle := wm.castle_contains_cell(wm.to_grid(from_point))
	var map_renderer := game_ref.get("map_renderer") as MapRenderer
	var best_climb := Vector2.ZERO
	var best_approach := Vector2.ZERO
	var best_distance := INF
	var best_available_climb := Vector2.ZERO
	var best_available_approach := Vector2.ZERO
	var best_available_distance := INF
	var assigned_routes: Dictionary = {}
	if is_inside_tree():
		_sync_game_ref_cache()
		var nearby_climbers: Array = _get_nearby_units(from_point, 320.0) \
				if (_has_get_units_near_into or _has_get_units_near) \
				else get_tree().get_nodes_in_group("battle_units")
		for other in nearby_climbers:
			if not other is BattleUnit or other == self \
					or other.on_wall or other.climbing_wall \
					or other.wall_entry_point == Vector2.ZERO:
				continue
			var assigned_cell: Vector2i = wm.to_grid(other.wall_entry_point)
			assigned_routes[assigned_cell] = int(
					assigned_routes.get(assigned_cell, 0)) + 1
	for climb in wm.climb_points_world():
		var climb_cell := wm.to_grid(climb)
		var route_penalty := float(assigned_routes.get(climb_cell, 0)) \
				* CLIMB_ROUTE_LOAD_PENALTY
		var tile: int = wm.get_tile(climb_cell.x, climb_cell.y)
		var is_tower: bool = wm.is_tower_climb_cell(climb_cell)
		if tile != WorldMap.Tile.WALL \
				or (not is_tower and not wm.is_wall_climb_cell(climb_cell)):
			continue
		# Защитники предпочитают башни, но могут подниматься и по стене напрямую
		if faction != &"enemy" and not is_tower and not inside_castle \
				and (map_renderer == null or not map_renderer.siege_ladders.has(climb_cell)):
			continue
		if is_tower:
			var approach: Vector2 = wm.tower_entry_point(climb_cell,
					inside_castle, navigation_collision_radius())
			if approach == Vector2.ZERO:
				continue
			if not _tile_passable(approach):
				var outward: Vector2 = (climb - wm.castle_center_world()).normalized()
				if outward.length_squared() == 0.0:
					outward = Vector2.DOWN
				var side: float = -1.0 if inside_castle else 1.0
				var fallback_found := false
				for mult in [1.45, 1.85, 2.25]:
					var probe: Vector2 = climb + outward * side * (WorldMap.TILE_SIZE * float(mult))
					if _tile_passable(probe):
						approach = probe
						fallback_found = true
						break
				if not fallback_found:
					approach = wm.nearest_passable_world(approach, bool(game_ref.get("gate_open")))
			var distance := from_point.distance_squared_to(approach) + route_penalty
			if map_renderer != null \
					and map_renderer.is_climb_cell_busy(climb_cell, self):
				if distance < best_distance:
					best_distance = distance
					best_climb = climb
					best_approach = approach
				continue
			if distance < best_available_distance:
				best_available_distance = distance
				best_available_climb = climb
				best_available_approach = approach
			if distance < best_distance:
				best_distance = distance
				best_climb = climb
				best_approach = approach
			continue
		for offset in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
			var approach_cell: Vector2i = climb_cell + offset
			if wm.castle_contains_cell(approach_cell) != inside_castle:
				continue
			var approach := wm.to_world(approach_cell)
			if not _tile_passable(approach):
				continue
			var distance := from_point.distance_squared_to(approach) + route_penalty
			if map_renderer != null \
					and map_renderer.is_climb_cell_busy(climb_cell, self):
				if distance < best_distance:
					best_distance = distance
					best_climb = climb
					best_approach = approach
				continue
			if distance < best_available_distance:
				best_available_distance = distance
				best_available_climb = climb
				best_available_approach = approach
			if distance < best_distance:
				best_distance = distance
				best_climb = climb
				best_approach = approach
	if best_available_climb != Vector2.ZERO:
		return {"climb": best_available_climb, "approach": best_available_approach}
	if best_climb == Vector2.ZERO:
		return {}
	wall_entry_point = Vector2.ZERO
	wall_approach_point = Vector2.ZERO
	return {"climb": best_climb, "approach": best_approach}


## Прямой путь перекрыт, а обхода по сетке нет — цель за сплошным кольцом стен.
func _should_scale_wall(target: BattleUnit) -> bool:
	if game_ref == null or faction != &"enemy":
		return false
	var gate_open := bool(game_ref.get("gate_open"))
	if gate_open and not on_wall:
		return false
	var wm: WorldMap = game_ref.get("world_map")
	if on_wall:
		return true
	if wm == null or wm.castle_contains_cell(wm.to_grid(global_position)):
		return false
	return target.on_wall or wm.castle_contains_cell(
			wm.to_grid(target.global_position))


func _climb_onto_wall(point: Vector2, delay: float = WALL_CLIMB_DELAY) -> bool:
	var wm: WorldMap = game_ref.world_map
	var cell := wm.to_grid(point)
	var is_tower: bool = wm.is_tower_climb_cell(cell)
	if not is_tower and not wm.is_wall_climb_cell(cell):
		return false
	var map_renderer := game_ref.get("map_renderer") as MapRenderer
	if map_renderer == null:
		return false
	var approach_cell := wm.to_grid(global_position)
	var approach_offset := approach_cell - cell
	if not is_tower and absi(approach_offset.x) + absi(approach_offset.y) != 1:
		return false
	if is_tower:
		var approach_inside: bool = wm.is_tower_inner_side(cell, global_position)
		var doorway: Vector2 = wm.tower_entry_point(cell, approach_inside,
				navigation_collision_radius())
		var doorway_limit: float = navigation_collision_radius() + WorldMap.TILE_SIZE * 2.2
		if doorway == Vector2.ZERO \
				or global_position.distance_squared_to(doorway) \
						> doorway_limit * doorway_limit:
			return false
	elif not _tile_passable(global_position):
		return false
	if not is_tower and not map_renderer.siege_ladders.has(cell):
		var defender_inside: bool = faction != &"enemy" and wm.castle_contains_cell(approach_cell)
		if not defender_inside:
			if faction != &"enemy" or not game_ref.has_method("deploy_siege_ladder"):
				return false
			game_ref.deploy_siege_ladder(cell, approach_cell)
			if not map_renderer.siege_ladders.has(cell):
				return false
	# В башню может зайти несколько юнитов сразу — они исчезают внутри на 3–4 сек
	if not is_tower and not map_renderer.try_claim_climb_cell(cell, self):
		return false
	climbing_wall = true
	wall_climb_duration = randf_range(3.0, 4.0) if is_tower else maxf(delay, 0.001)
	wall_climb_remaining = wall_climb_duration
	wall_climb_progress = 0.0
	wall_climb_cell = cell
	wall_climb_via_tower = is_tower
	wall_descent_pending = false
	wall_climb_start_position = global_position
	wall_climb_approach_cell = approach_cell
	wall_entry_point = Vector2.ZERO
	wall_approach_point = Vector2.ZERO
	if is_tower:
		visible = false
	_drop_path()
	return true


func _tick_wall_climb(delta: float) -> void:
	if game_ref == null or game_ref.get("world_map") == null:
		if is_instance_valid(game_ref) and game_ref.get("map_renderer") != null:
			var renderer := game_ref.get("map_renderer") as MapRenderer
			renderer.release_climb_cell(wall_climb_cell, self)
		global_position = wall_climb_start_position
		climbing_wall = false
		wall_climb_progress = 0.0
		wall_climb_via_tower = false
		visual_lift = 0.0
		visible = true
		return
	var wm: WorldMap = game_ref.world_map
	var map_renderer := game_ref.get("map_renderer") as MapRenderer
	if wall_climb_via_tower and not wm.is_tower_climb_cell(wall_climb_cell):
		_abort_tower_traversal()
		return
	var approach_offset := wall_climb_approach_cell - wall_climb_cell
	var is_tower: bool = wm.is_tower_climb_cell(wall_climb_cell)
	var has_valid_approach: bool = is_tower \
			or absi(approach_offset.x) + absi(approach_offset.y) == 1
	var can_finish_climb: bool = has_valid_approach and (
			is_tower or (wm.is_wall_climb_cell(wall_climb_cell)
					and ((map_renderer != null and map_renderer.siege_ladders.has(wall_climb_cell))
							or (faction != &"enemy" and wm.castle_contains_cell(wall_climb_approach_cell)))))
	if not can_finish_climb:
		if map_renderer != null:
			map_renderer.release_climb_cell(wall_climb_cell, self)
		global_position = wall_climb_start_position
		climbing_wall = false
		wall_climb_progress = 0.0
		wall_climb_via_tower = false
		visible = true
		_tick_visuals(delta)
		return
	if wall_climb_via_tower:
		wall_climb_remaining = maxf(0.0, wall_climb_remaining - delta)
		if wall_climb_remaining > 0.0:
			return
		if wall_descent_pending and wall_descent_ground_point != Vector2.ZERO:
			var ground_point := wall_descent_ground_point
			if not wm.is_navigation_position_passable(ground_point,
					navigation_collision_radius(),
					bool(game_ref.get("gate_open")), false,
					faction == &"enemy"):
				ground_point = wm.tower_entry_point(wall_climb_cell,
						wm.castle_contains_cell(wm.to_grid(ground_point)),
						navigation_collision_radius())
			global_position = ground_point
			on_wall = false
			climbing_wall = false
			wall_climb_via_tower = false
			wall_descent_pending = false
			visible = true
			visual_lift = 0.0
			if map_renderer != null:
				map_renderer.release_climb_cell(wall_climb_cell, self)
			_tick_visuals(delta)
			return
		var tower_top := wm.to_world(wall_climb_cell)
		global_position = tower_top
		on_wall = true
		climbing_wall = false
		wall_climb_via_tower = false
		visible = true
		if map_renderer != null:
			map_renderer.release_climb_cell(wall_climb_cell, self)
		if wall_exit_after_climb:
			wall_exit_after_climb = false
			wall_descent_pending = true
			wall_descent_ground_point = wall_dismount_target
		_tick_visuals(delta)
		return
	var next_remaining := maxf(0.0, wall_climb_remaining - delta)
	var next_progress := 1.0 - next_remaining / wall_climb_duration
	var climb_end := wm.to_world(wall_climb_cell)
	var next_position := wall_climb_start_position.lerp(climb_end, next_progress)
	if not _can_move_without_crossing(next_position):
		_tick_visuals(delta)
		return
	global_position = next_position
	wall_climb_remaining = next_remaining
	wall_climb_progress = next_progress
	if wall_climb_remaining <= 0.0:
		global_position = climb_end
		on_wall = true
		climbing_wall = false
		wall_climb_progress = 0.0
		if wall_exit_after_climb:
			wall_exit_after_climb = false
			wall_descent_pending = true
			wall_descent_ground_point = wall_dismount_target
	_tick_visuals(delta)


func _tick_scale_wall(delta: float, target: BattleUnit = null) -> void:
	if climbing_wall:
		_tick_wall_climb(delta)
		return
	if not on_wall:
		if wall_entry_point == Vector2.ZERO or wall_approach_point == Vector2.ZERO:
			var route := nearest_climb_route(global_position)
			if route.is_empty():
				if target != null:
					_step_toward(target.global_position, delta)
				return
			wall_entry_point = route["climb"]
			wall_approach_point = route["approach"]
		if global_position.distance_squared_to(wall_approach_point) > 1296.0:
			_step_toward(wall_approach_point, delta)
			return
		var climb_multiplier := 1.0
		if game_ref.has_method("enemy_ladder_climb_multiplier"):
			climb_multiplier = float(game_ref.enemy_ladder_climb_multiplier())
		if not _climb_onto_wall(wall_entry_point,
				ENEMY_WALL_CLIMB_DELAY * climb_multiplier):
			wall_entry_point = Vector2.ZERO
			wall_approach_point = Vector2.ZERO
			return
		if climbing_wall:
			return
	# На стене: цель на стене — идём по периметру и бьём; иначе слезаем к цели.
	if target != null and target.on_wall:
		_walk_wall_toward(delta, target.global_position)
		if global_position.distance_squared_to(target.global_position) \
				<= effective_range() ** 2 \
				and cooldown <= 0.0:
			_attack_target(target)
		return
	var descent_goal := target.global_position if target != null \
			else (game_ref.world_map as WorldMap).castle_center_world()
	_descend_toward(delta, descent_goal)


## Ходьба по центр-линии периметра стен к точке.
func _walk_wall_toward(delta: float, goal: Vector2) -> void:
	var wm: WorldMap = game_ref.world_map
	var my_t := float(wm.wall_t(global_position))
	var goal_t := float(wm.wall_t(goal))
	var ring := float(wm.wall_perimeter_length())
	var diff := fposmod(goal_t - my_t + ring * 0.5, ring) - ring * 0.5
	if absf(diff) > 8.0:
		var step_amount := signf(diff) * minf(absf(diff),
				speed * form_speed_mult * course_speed_mult * delta)
		var next_position := wm.wall_point(my_t + step_amount)
		if _can_move_without_crossing(next_position):
			global_position = next_position
		_release_climb_claim_if_clear()


## Спуск со стены в сторону цели: идём по периметру к ближайшей к цели
## точке и слезаем с внешней/внутренней стороны.
func _descend_toward(delta: float, goal: Vector2) -> void:
	var wm: WorldMap = game_ref.world_map
	var map_renderer := game_ref.get("map_renderer") as MapRenderer
	var my_t := float(wm.wall_t(global_position))
	var ring := float(wm.wall_perimeter_length())
	var best_tower := Vector2i(-1, -1)
	var best_position := Vector2.ZERO
	var best_distance := INF
	for tower_cell in wm.tower_climb_cells():
		var tower_position := wm.to_world(tower_cell)
		var tower_t := float(wm.wall_t(tower_position))
		var distance := absf(fposmod(tower_t - my_t + ring * 0.5,
				ring) - ring * 0.5)
		if distance >= best_distance:
			continue
		if map_renderer != null \
				and map_renderer.is_climb_cell_busy(tower_cell, self):
			continue
		best_distance = distance
		best_tower = tower_cell
		best_position = tower_position
	if best_tower.x < 0:
		return
	if global_position.distance_squared_to(best_position) > 100.0:
		_walk_wall_toward(delta, best_position)
		_release_climb_claim_if_clear()
		return
	var inside := wm.castle_contains_cell(wm.to_grid(goal))
	var doorway: Vector2 = wm.tower_entry_point(best_tower, inside,
			navigation_collision_radius())
	if doorway == Vector2.ZERO:
		return
	if map_renderer != null \
			and not map_renderer.try_claim_climb_cell(best_tower, self):
		return
	wall_climb_cell = best_tower
	wall_climb_start_position = global_position
	wall_climb_approach_cell = wm.to_grid(global_position)
	wall_descent_ground_point = doorway
	wall_climb_duration = TOWER_CLIMB_DELAY
	wall_climb_remaining = wall_climb_duration
	wall_climb_progress = 0.0
	wall_climb_via_tower = true
	wall_descent_pending = true
	climbing_wall = true
	visible = false
	target = null


func _abort_tower_traversal() -> void:
	var map_renderer := game_ref.get("map_renderer") as MapRenderer
	if map_renderer != null:
		map_renderer.release_climb_cell(wall_climb_cell, self)
	if climbing_wall:
		global_position = wall_climb_start_position
	climbing_wall = false
	on_wall = false
	wall_climb_via_tower = false
	wall_descent_pending = false
	visible = true
	visual_lift = 0.0
	take_damage(maxf(1.0, max_hp * 0.1), global_position, &"siege")
	_tick_visuals(0.0)


func _fall_from_destroyed_wall(wm: WorldMap) -> void:
	var fall_point := global_position
	var map_renderer := game_ref.get("map_renderer") as MapRenderer
	if map_renderer != null:
		map_renderer.release_climb_cell(wall_climb_cell, self)
	on_wall = false
	climbing_wall = false
	wall_climb_via_tower = false
	wall_climb_progress = 0.0
	wall_descent_pending = false
	wall_exit_after_climb = false
	visible = true
	visual_lift = 0.0
	var safe_point: Vector2 = wm.nearest_navigation_position(fall_point,
			navigation_collision_radius(), bool(game_ref.get("gate_open")),
			faction == &"enemy")
	if safe_point.x >= 0.0:
		global_position = safe_point
	take_damage(maxf(1.0, max_hp * 0.2), fall_point, &"siege")


func _release_climb_claim_if_clear() -> void:
	if climbing_wall or game_ref == null or game_ref.get("world_map") == null:
		return
	var map_renderer := game_ref.get("map_renderer") as MapRenderer
	if map_renderer == null:
		return
	var wm: WorldMap = game_ref.world_map
	if global_position.distance_squared_to(wm.to_world(wall_climb_cell)) > 256.0:
		map_renderer.release_climb_cell(wall_climb_cell, self)
