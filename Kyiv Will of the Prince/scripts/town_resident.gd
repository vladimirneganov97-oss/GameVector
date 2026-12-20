class_name TownResident
extends Node2D

const ATLAS_PATH := "res://Textures/Units/Civilians/Atlases/Civilians__Atlases__pixel_kit_v3__civilians__civilians_atlas.png"
const DATA_PATH := "res://Textures/Units/Civilians/Atlases/Civilians__Atlases__pixel_kit_v3__civilians__civilians_atlas.json"
const WALK_SPEED := 24.0
const TARGET_RADIUS := 5.0

enum ResidentState { IDLE, WALKING, GOING_HOME, INSIDE }

static var _atlas: Texture2D
static var _frames: Dictionary = {}

var world_map: WorldMap
var walk_cells: Array[Vector2i] = []
var homes: Array[Dictionary] = []
var citizen_kind := "peasant_man"
var palette := "a"
var state := ResidentState.IDLE
var _random := RandomNumberGenerator.new()
var _sprite: Sprite2D
var _route := PackedVector2Array()
var _route_index := 0
var _destination := Vector2.ZERO
var _timer := 0.0
var _animation_timer := 0.0
var _walk_frame := 0
var _idle_frame := 0
var _facing := "s"
var patrol_points: Array[Vector2] = []
var _patrol_index := 0
var _patrol_home_point := Vector2.ZERO


func setup(p_map: WorldMap, p_walk_cells: Array[Vector2i],
		p_homes: Array[Dictionary], p_kind: String, p_palette: String,
		random: RandomNumberGenerator) -> void:
	world_map = p_map
	walk_cells = p_walk_cells
	homes = p_homes
	citizen_kind = p_kind
	palette = p_palette
	_random.seed = random.randi()


func set_patrol_route(points: Array[Vector2], home_point: Vector2 = Vector2.ZERO) -> void:
	patrol_points = points.duplicate()
	_patrol_index = 0
	_patrol_home_point = home_point


func _ready() -> void:
	_sprite = get_node("Sprite2D") as Sprite2D
	if not _ensure_atlas():
		return
	_sprite.texture = _atlas
	_sprite.region_enabled = true
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_index = 1
	if walk_cells.is_empty() or world_map == null:
		push_warning("TownResident requires a generated castle district")
		return
	_choose_next_destination()
	_set_frame("idle0")


func _process(delta: float) -> void:
	if _sprite == null or world_map == null:
		return
	_animation_timer += delta
	if state == ResidentState.INSIDE:
		_timer -= delta
		if _timer <= 0.0:
			visible = true
			global_position = _destination
			state = ResidentState.IDLE
			_timer = _random.randf_range(0.7, 2.2)
		_set_frame("idle%d" % _idle_frame)
		return
	if state == ResidentState.IDLE:
		if _animation_timer >= 0.35:
			_animation_timer = 0.0
			_idle_frame = (_idle_frame + 1) % 4
			_set_frame("idle%d" % _idle_frame)
		_timer -= delta
		if _timer <= 0.0:
			_choose_next_destination()
		return
	_walk_toward_waypoint(delta)


func _choose_next_destination() -> void:
	if patrol_points.size() >= 2:
		var attempts_patrol := patrol_points.size()
		for _i in attempts_patrol:
			var target_point: Vector2 = patrol_points[_patrol_index]
			var is_home_stop := _patrol_home_point != Vector2.ZERO \
					and _patrol_index == 0 and _random.randf() < 0.55
			_patrol_index = (_patrol_index + 1) % patrol_points.size()
			_destination = target_point
			var next_state := ResidentState.GOING_HOME if is_home_stop else ResidentState.WALKING
			if _set_route(_destination, next_state):
				return
	if not homes.is_empty() and _random.randf() < 0.24:
		var home: Dictionary = homes[_random.randi_range(0, homes.size() - 1)]
		var door_cell: Vector2i = home["door_cell"]
		_destination = world_map.to_world(door_cell)
		if _set_route(_destination, ResidentState.GOING_HOME):
			return
	var attempts := mini(12, walk_cells.size())
	for attempt in attempts:
		var cell: Vector2i = walk_cells[_random.randi_range(0, walk_cells.size() - 1)]
		_destination = world_map.to_world(cell)
		if _set_route(_destination, ResidentState.WALKING):
			return
	state = ResidentState.IDLE
	_timer = 1.0


func _set_route(point: Vector2, next_state: ResidentState) -> bool:
	var found := world_map.find_path_world(global_position, point)
	if found.is_empty():
		if global_position.distance_to(point) > TARGET_RADIUS:
			return false
		found.append(point)
	elif found[found.size() - 1].distance_to(point) > 1.0:
		found.append(point)
	_route = found
	_route_index = 0
	state = next_state
	return true


func _walk_toward_waypoint(delta: float) -> void:
	if _route_index >= _route.size():
		_arrive_at_destination()
		return
	var waypoint := _route[_route_index]
	var offset := waypoint - global_position
	var distance := offset.length()
	if distance <= TARGET_RADIUS:
		global_position = waypoint
		_route_index += 1
		if _route_index >= _route.size():
			_arrive_at_destination()
		return
	var direction := offset / distance
	var requested_move := direction * minf(distance, WALK_SPEED * delta)
	var next_position := global_position + requested_move
	if not world_map.is_navigation_position_passable(
			next_position, 6.0, true, false, false):
		var x_slide := Vector2(next_position.x, global_position.y)
		var y_slide := Vector2(global_position.x, next_position.y)
		if world_map.is_navigation_position_passable(
				x_slide, 6.0, true, false, false):
			global_position = x_slide
		elif world_map.is_navigation_position_passable(
				y_slide, 6.0, true, false, false):
			global_position = y_slide
	else:
		global_position = next_position
	if absf(direction.x) >= absf(direction.y):
		_facing = "e" if direction.x > 0.0 else "w"
	else:
		_facing = "s" if direction.y > 0.0 else "n"
	if _animation_timer >= 0.11:
		_animation_timer = 0.0
		_walk_frame = (_walk_frame + 1) % 8
		_set_frame("walk%d" % _walk_frame)


func _arrive_at_destination() -> void:
	if state == ResidentState.GOING_HOME:
		visible = false
		state = ResidentState.INSIDE
		_timer = _random.randf_range(8.0, 16.0)
	else:
		state = ResidentState.IDLE
		_timer = _random.randf_range(0.8, 2.8)
	_route.clear()
	_route_index = 0


func _set_frame(animation: String) -> void:
	var key := "%s/%s/%s/%s" % [citizen_kind, palette, _facing, animation]
	if not _frames.has(key):
		push_warning("TownResident atlas frame is missing: " + key)
		return
	_sprite.region_rect = _frames[key]


func _ensure_atlas() -> bool:
	if _atlas != null and not _frames.is_empty():
		return true
	if not ResourceLoader.exists(ATLAS_PATH) or not FileAccess.file_exists(DATA_PATH):
		push_error("TownResident civilian atlas assets are missing")
		return false
	_atlas = load(ATLAS_PATH) as Texture2D
	var file := FileAccess.open(DATA_PATH, FileAccess.READ)
	if _atlas == null or file == null:
		push_error("TownResident failed to load civilian atlas assets")
		return false
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("TownResident civilian atlas metadata is invalid")
		return false
	var frame_table: Dictionary = parsed.get("frames", {})
	for key in frame_table:
		var frame: Variant = frame_table[key]
		if frame is Array and frame.size() >= 4:
			_frames[str(key)] = Rect2(float(frame[0]), float(frame[1]),
					float(frame[2]), float(frame[3]))
	return not _frames.is_empty()
