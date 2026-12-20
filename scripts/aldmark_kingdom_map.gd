extends Control
## Карта королевства для экрана загрузки (как на эталонном скриншоте Aldmark).
## Повёрнутый скруглённый лист пергамента с точечной внутренней рамкой.
## Территория замка (с точками и короной), леса, холмы, травинки, река и дорога
## строятся из данных настоящей карты и появляются по мере генерации.
## Все иконки — только спрайты из Textures/UI/HUD/Minimap.

const PAPER := Color("#f5e9d1")
const INK := Color("#2b2118")
const BROWN := Color("#6b5030")
const KINGDOM_FILL := Color("#e3cb9b")
const ROAD_COLOR := Color("#7a5a3a")
const TRAIL_UNDER := Color("#eadcb8")
const WATER_SHALLOW := Color("#d9e3d6")
const WATER_DEEP := Color("#c2d2cd")
const COAST_COLOR := Color("#56685f")
## Окна построения карты по прогрессу 0..1: лист -> замок -> холмы/трава/деревья -> тропы -> вода.
const PH_SHEET := Vector2(0.0, 0.14)
const PH_CASTLE := Vector2(0.14, 0.36)
const PH_HILLS := Vector2(0.36, 0.46)
const PH_GRASS := Vector2(0.40, 0.58)
const PH_TREES := Vector2(0.46, 0.70)
const PH_TRAILS := Vector2(0.70, 0.84)
const PH_WATER := Vector2(0.84, 1.0)
const SHEET_WIDTH := 3.2
## Во сколько раз замок на схеме меньше своего «настоящего» размера (только визуально).
const CASTLE_VISUAL_SCALE := 0.7
## Отступ листа от краёв области карты — чем меньше, тем крупнее лист.
const SHEET_PADDING := 14.0
const TEX := {
	"tree": preload("res://Textures/UI/HUD/Minimap/tree.png"),
	"pine": preload("res://Textures/UI/HUD/Minimap/pine.png"),
	"bush": preload("res://Textures/UI/HUD/Minimap/bush.png"),
	"hill": preload("res://Textures/UI/HUD/Minimap/hill.png"),
	"tuft": preload("res://Textures/UI/HUD/Minimap/tuft.png"),
	"crown": preload("res://Textures/UI/HUD/Minimap/crown.png"),
	"wall_1": preload("res://Textures/UI/HUD/Minimap/wall_1.png"),
	"wall_2": preload("res://Textures/UI/HUD/Minimap/wall_2.png"),
	"wall_3": preload("res://Textures/UI/HUD/Minimap/wall_3.png"),
	"tower_round": preload("res://Textures/UI/HUD/Minimap/tower_round.png"),
	"tower_square": preload("res://Textures/UI/HUD/Minimap/tower_square.png"),
	"gate": preload("res://Textures/UI/HUD/Minimap/gate.png"),
}
const WALL_SPRITES := ["wall_1", "wall_2", "wall_3"]
const LONG_SPAN := 280.0  # длина стены (в мировых единицах), с которой ставится средняя башня
const ASPECT := {
	"tree": 1.0, "pine": 1.0, "bush": 1.0,
	"hill": 284.0 / 512.0, "tuft": 320.0 / 512.0, "crown": 448.0 / 512.0,
	"wall_1": 154.0 / 512.0, "wall_2": 154.0 / 512.0, "wall_3": 154.0 / 512.0,
	"tower_round": 1.0, "tower_square": 1.0, "gate": 171.0 / 512.0,
}

var _map: WorldMap
var _stage := -1
var _layout_key := ""
var _angle := 0.0
var _scale := 1.0
var _offset := Vector2.ZERO
var _unit := 1.0
var _outer := PackedVector2Array()
var _inner := PackedVector2Array()
var _kingdom := PackedVector2Array()
var _fort: Array[Dictionary] = []      # стены, башни, ворота
var _tower := 30.0
var _progress := 0.0
var _hill_count := 0
var _sheet_pivot := Vector2.ZERO
var _gate_edge := -1
var _crown_at := Vector2.ZERO
var _gate_at := Vector2.ZERO
var _has_gate := false
var _underlay: Array[Dictionary] = []   # холмы и травинки
var _forest: Array[Dictionary] = []     # деревья и кусты
var _water_cells := {}                       # клетки воды карты (озёра и реки)
var _water_quads: Array[Dictionary] = []
var _coast := PackedVector2Array()
var _world_center := Vector2.ZERO
var _paths: Array[Dictionary] = []          # извилистые тропы к замку
var _path_grid := {}                        # корзины точек троп для быстрых проверок
var _sprite_cache := {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	custom_minimum_size = Vector2(340.0, 380.0)
	resized.connect(queue_redraw)


## completed_stage — последний завершённый этап WorldMap.generate_stage (-1 — чистый лист).
func refresh(world_map: WorldMap, completed_stage: int) -> void:
	_map = world_map
	_stage = completed_stage
	_layout_key = ""
	queue_redraw()


## Прогресс построения 0..1 задаёт экран загрузки. Возвращает/ограничивается max_progress().
func set_build_progress(value: float) -> void:
	var clamped := clampf(value, 0.0, 1.0)
	if is_equal_approx(clamped, _progress):
		return
	_progress = clamped
	queue_redraw()


## До какого прогресса можно дойти с уже готовыми данными карты: ждём этапы генерации.
func max_progress() -> float:
	if _stage < 2:
		return PH_SHEET.y
	if _stage < 3:
		return PH_TREES.x
	return 1.0


func _phase(window: Vector2) -> float:
	return clampf((_progress - window.x) / (window.y - window.x), 0.0, 1.0)


func _scaled(points: PackedVector2Array, pivot: Vector2, factor: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	for point in points:
		result.append(pivot + (point - pivot) * factor)
	return result


func _draw() -> void:
	if _map == null or size.x < 64.0 or size.y < 64.0:
		return
	_ensure_layout()
	if _outer.size() < 3:
		return
	# 1. Ландшафт в форме замка вырастает из центра.
	var sheet_phase := _phase(PH_SHEET)
	var sheet_eased := 1.0 - pow(1.0 - sheet_phase, 2.0)
	if sheet_eased <= 0.0:
		return
	var grow := lerpf(0.25, 1.0, sheet_eased)
	var outer := _scaled(_outer, _sheet_pivot, grow)
	draw_colored_polygon(outer, Color(PAPER, minf(1.0, sheet_eased * 1.8)))
	_draw_dotted(_scaled(_inner, _sheet_pivot, grow), Color(BROWN, 0.7 * sheet_eased), 1.0, 2.0, 4.0)
	if sheet_phase < 1.0:
		_draw_closed(outer, Color(INK, minf(1.0, sheet_eased * 1.5)), SHEET_WIDTH)
		return
	# 5. Озёра и реки — клетки воды появляются сверху вниз.
	var water_count := ceili(_phase(PH_WATER) * float(_water_quads.size()))
	for index in water_count:
		var quad: Dictionary = _water_quads[index]
		draw_colored_polygon(quad["poly"], WATER_DEEP if quad["deep"] else WATER_SHALLOW)
	if water_count > 0:
		var coast_end := int((_water_quads[water_count - 1] as Dictionary)["coast_end"])
		if coast_end >= 2:
			draw_multiline(_coast.slice(0, coast_end), COAST_COLOR, 1.3, true)
	# 3. Холмы и трава.
	var hill_count := ceili(_phase(PH_HILLS) * float(_hill_count))
	var tuft_total := _underlay.size() - _hill_count
	var tuft_count := ceili(_phase(PH_GRASS) * float(tuft_total))
	for index in hill_count:
		var item: Dictionary = _underlay[index]
		_blit(item["kind"], item["at"], item["width"])
	for index in tuft_count:
		var item: Dictionary = _underlay[_hill_count + index]
		_blit(item["kind"], item["at"], item["width"])
	# 2. Замок: территория проступает, стены строятся по периметру.
	var castle_phase := _phase(PH_CASTLE)
	if _stage >= 2 and _kingdom.size() >= 3 and castle_phase > 0.0:
		draw_colored_polygon(_kingdom, Color(KINGDOM_FILL, castle_phase))
		_draw_closed(_kingdom, Color(BROWN, castle_phase), 1.3)
	# 4. Тропы вьются от ворот.
	var trail_phase := _phase(PH_TRAILS)
	if trail_phase > 0.0:
		for path in _paths:
			var main: bool = path["main"]
			var all_points: PackedVector2Array = path["points"]
			var shown := maxi(2, ceili(float(all_points.size()) * trail_phase))
			var points := all_points.slice(0, mini(shown, all_points.size()))
			draw_polyline(points, TRAIL_UNDER, (6.0 if main else 4.0) * _unit, true)
			_draw_dashed(points, ROAD_COLOR, (1.9 if main else 1.5) * _unit, 7.0 * _unit, 4.0 * _unit)
	# 3. Деревья — сверху вниз.
	var tree_count := ceili(_phase(PH_TREES) * float(_forest.size()))
	for index in tree_count:
		var tree: Dictionary = _forest[index]
		_blit(tree["kind"], tree["at"], tree["width"])
	# 2. Стены, башни и ворота — по порядку обхода периметра.
	if _stage >= 2 and _kingdom.size() >= 3 and castle_phase > 0.0:
		var built := castle_phase * float(_kingdom.size())
		for piece in _fort:
			if float(piece["order"]) <= built + 0.0001:
				_blit_rotated(piece["kind"], piece["at"], piece["width"], piece["rotation"])
		if castle_phase >= 0.92:
			_blit("crown", _crown_at, maxf(_tower * 1.6, 28.0 * _unit))
	_draw_closed(_outer, INK, SHEET_WIDTH)


# ---------------------------------------------------------------- раскладка

func _ensure_layout() -> void:
	var key := "%d|%d|%d|%d|%d" % [int(size.x), int(size.y), _map.generation_revision,
			_stage, _map.seed_value]
	if key == _layout_key:
		return
	_layout_key = key
	_build_layout()


func _to_canvas(local_point: Vector2) -> Vector2:
	return local_point.rotated(_angle) * _scale + _offset


func _cell_local(cell: Vector2i, center: Vector2) -> Vector2:
	return (Vector2(cell.x + 0.5, cell.y + 0.5) * WorldMap.TILE_SIZE) - center


func _build_layout() -> void:
	var tile := float(WorldMap.TILE_SIZE)
	var world_size := Vector2(_map.columns, _map.rows) * tile
	var center := world_size * 0.5
	var random := RandomNumberGenerator.new()
	random.seed = _map.seed_value ^ 0x5EED
	# Поворот ~75°: ландшафтная карта превращается в «стоячий» лист, как на эталоне.
	_angle = random.randf_range(1.15, 1.45) * (1.0 if random.randf() > 0.5 else -1.0)

	# Контур листа повторяет форму замка (пятиугольник, шестиугольник, восьмиугольник, прямоугольник…),
	# увеличенную до размеров карты, со скруглёнными углами.
	var rounded := _castle_shaped_sheet(center, world_size)
	if rounded.size() < 3:
		rounded = _fallback_sheet(random, world_size)

	var low_bound := Vector2(INF, INF)
	var high_bound := Vector2(-INF, -INF)
	for point in rounded:
		var rotated := point.rotated(_angle)
		low_bound = low_bound.min(rotated)
		high_bound = high_bound.max(rotated)
	var span := (high_bound - low_bound).max(Vector2.ONE)
	var room := size - Vector2(SHEET_PADDING, SHEET_PADDING) * 2.0
	_scale = minf(room.x / span.x, room.y / span.y)
	_offset = size * 0.5 - (low_bound + high_bound) * 0.5 * _scale
	_unit = clampf(minf(size.x, size.y) / 820.0, 0.75, 1.6)
	_outer = PackedVector2Array()
	for point in rounded:
		_outer.append(_to_canvas(point))
	var inset := Geometry2D.offset_polygon(_outer, -11.0 * _unit, Geometry2D.JOIN_ROUND)
	_inner = inset[0] if not inset.is_empty() else PackedVector2Array()

	_world_center = center
	_build_kingdom(center)
	if _kingdom.size() >= 3:
		_sheet_pivot = _crown_at
	else:
		_sheet_pivot = size * 0.5
	_build_water(center)
	_build_trails()
	_build_underlay(random, center)
	_build_forest(random, center)


func _castle_shaped_sheet(center: Vector2, world_size: Vector2) -> PackedVector2Array:
	var vertices := _map.castle_wall_vertices()
	if vertices.size() < 3:
		return PackedVector2Array()
	var anchor := _cell_local(_map.castle_position, center)
	var relative: Array[Vector2] = []
	var extent := Vector2.ONE
	for vertex in vertices:
		var offset := _cell_local(vertex, center) - anchor
		relative.append(offset)
		extent = extent.max(offset.abs())
	var margin := 56.0
	var factor := Vector2((world_size.x * 0.5 + margin) / extent.x,
			(world_size.y * 0.5 + margin) / extent.y)
	var shaped := PackedVector2Array()
	for offset in relative:
		shaped.append(anchor + offset * factor)
	return _round_polygon(_round_polygon(shaped))


## Запасной контур, если вершин замка ещё нет: прямоугольник со срезанными углами.
func _fallback_sheet(random: RandomNumberGenerator, world_size: Vector2) -> PackedVector2Array:
	var half := world_size * 0.5 + Vector2(40.0, 40.0)
	var short_side := minf(world_size.x, world_size.y)
	var big_diagonal := random.randf() > 0.5
	var cuts: Array[Vector2] = []
	for corner in 4:
		var is_big := (corner == 0 or corner == 2) == big_diagonal
		var low := 0.26 if is_big else 0.03
		var high := 0.40 if is_big else 0.09
		cuts.append(Vector2(random.randf_range(low, high), random.randf_range(low, high)) * short_side)
	var corners := PackedVector2Array([
		Vector2(-half.x + cuts[0].x, -half.y), Vector2(half.x - cuts[1].x, -half.y),
		Vector2(half.x, -half.y + cuts[1].y), Vector2(half.x, half.y - cuts[2].y),
		Vector2(half.x - cuts[2].x, half.y), Vector2(-half.x + cuts[3].x, half.y),
		Vector2(-half.x, half.y - cuts[3].y), Vector2(-half.x, -half.y + cuts[0].y),
	])
	return _round_polygon(_round_polygon(_round_polygon(corners)))


func _round_polygon(points: PackedVector2Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	var count := points.size()
	for index in count:
		var a: Vector2 = points[index]
		var b: Vector2 = points[(index + 1) % count]
		result.append(a.lerp(b, 0.25))
		result.append(a.lerp(b, 0.75))
	return result


func _build_kingdom(center: Vector2) -> void:
	_kingdom = PackedVector2Array()
	_fort.clear()
	_has_gate = false
	_gate_edge = -1
	var vertices := _map.castle_wall_vertices()
	if vertices.size() < 3:
		return
	var raw: Array[Vector2] = []
	var sum := Vector2.ZERO
	for vertex in vertices:
		var point := _to_canvas(_cell_local(vertex, center))
		raw.append(point)
		sum += point
	var middle := sum / float(vertices.size())
	for point in raw:
		_kingdom.append(middle + (point - middle) * CASTLE_VISUAL_SCALE)
	_crown_at = middle
	if _map.gate_cells.size() >= 2:
		var gate_cell: Vector2 = (Vector2(_map.gate_cells[0]) + Vector2(_map.gate_cells[1])) * 0.5
		var gate_canvas := _to_canvas((gate_cell + Vector2(0.5, 0.5)) * tile_size() - center)
		_gate_at = middle + (gate_canvas - middle) * CASTLE_VISUAL_SCALE
		_has_gate = true
	_build_fortress(vertices)


## Стены, башни и ворота — только из спрайтов Textures/UI/HUD/Minimap.
func _build_fortress(vertices: Array[Vector2i]) -> void:
	var count := _kingdom.size()
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for point in _kingdom:
		low = low.min(point)
		high = high.max(point)
	_tower = clampf(maxf(high.x - low.x, high.y - low.y) * 0.075, 11.0 * _unit, 30.0 * _unit)
	var gate_width := _tower * 2.35
	if _has_gate:
		var best := INF
		for index in count:
			var gap := Geometry2D.get_closest_point_to_segment(
					_gate_at, _kingdom[index], _kingdom[(index + 1) % count]).distance_to(_gate_at)
			if gap < best:
				best = gap
				_gate_edge = index
	for index in count:
		var a: Vector2 = _kingdom[index]
		var b: Vector2 = _kingdom[(index + 1) % count]
		var edge := b - a
		var length := edge.length()
		if length <= 1.0:
			continue
		var direction := edge / length
		var world_length := _map.to_world(vertices[index]).distance_to(
				_map.to_world(vertices[(index + 1) % count]))
		var marks: Array[Dictionary] = [
			{"t": 0.0, "gap": _tower * 0.42},
			{"t": 1.0, "gap": _tower * 0.42},
		]
		var gate_t := 0.5
		var gate_here := _has_gate and index == _gate_edge
		if gate_here:
			gate_t = clampf((_gate_at - a).dot(edge) / edge.length_squared(), 0.12, 0.88)
			marks.append({"t": gate_t, "gap": gate_width * 0.47})
		var long_span := world_length >= LONG_SPAN and length > _tower * 3.15
		if long_span and gate_here:
			long_span = absf(0.5 - gate_t) * length > _tower + gate_width * 0.5
		if long_span:
			marks.append({"t": 0.5, "gap": _tower * 0.44})
			_fort_add("tower_square", a.lerp(b, 0.5), _tower * 0.94, 6, direction.angle(), float(index) + 0.5)
		marks.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
			return float(x["t"]) < float(y["t"])
		)
		var sprite_base := posmod(index + _map.seed_value, WALL_SPRITES.size())
		for mark_index in range(marks.size() - 1):
			var left: Dictionary = marks[mark_index]
			var right: Dictionary = marks[mark_index + 1]
			var from := float(left["t"]) * length + float(left["gap"])
			var to := float(right["t"]) * length - float(right["gap"])
			if to - from < 5.0:
				continue
			_fort_wall(a + direction * from, a + direction * to, sprite_base + mark_index,
					float(index) + from / length, float(index) + to / length)
		_fort_add("tower_round", a, _tower, 7, 0.0, float(index))
		if gate_here:
			_fort_add("gate", a.lerp(b, gate_t), gate_width, 8, direction.angle(), float(index) + gate_t)
	_fort.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		return int(x["rank"]) < int(y["rank"])
	)


func _fort_add(kind: String, at: Vector2, width: float, rank: int, rotation: float,
		order: float = 0.0) -> void:
	_fort.append({"kind": kind, "at": at, "width": width, "rank": rank,
			"rotation": rotation, "order": order})


func _fort_wall(start: Vector2, finish: Vector2, sprite_base: int, order_from: float,
		order_to: float) -> void:
	var span := finish - start
	var span_length := span.length()
	if span_length < 6.0:
		return
	var piece := clampf(_tower * 1.45, 12.0 * _unit, 32.0 * _unit)
	var pieces := maxi(1, roundi(span_length / piece))
	var step := span / float(pieces)
	for index in pieces:
		var middle := start + step * (float(index) + 0.5)
		_fort_add(WALL_SPRITES[posmod(sprite_base + index, WALL_SPRITES.size())],
				middle, step.length() + 0.8, 5, span.angle(),
				lerpf(order_from, order_to, (float(index) + 0.5) / float(pieces)))


## Клетки карты появляются только после этапа рельефа; до него tiles пуст.
func _tiles_ready() -> bool:
	return _map != null and _map.rows > 0 and _map.columns > 0 \
			and _map.tiles.size() >= _map.rows


func tile_size() -> float:
	return float(WorldMap.TILE_SIZE)


func _inside_kingdom(point: Vector2, margin: float) -> bool:
	if _kingdom.size() < 3:
		return false
	if Geometry2D.is_point_in_polygon(point, _kingdom):
		return true
	for index in _kingdom.size():
		var a: Vector2 = _kingdom[index]
		var b: Vector2 = _kingdom[(index + 1) % _kingdom.size()]
		if Geometry2D.get_closest_point_to_segment(point, a, b).distance_to(point) < margin:
			return true
	return false


func _on_sheet(point: Vector2) -> bool:
	return _inner.size() >= 3 and Geometry2D.is_point_in_polygon(point, _inner)


func _random_on_sheet(random: RandomNumberGenerator) -> Vector2:
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for point in _inner:
		low = low.min(point)
		high = high.max(point)
	return Vector2(random.randf_range(low.x, high.x), random.randf_range(low.y, high.y))


func _build_underlay(random: RandomNumberGenerator, center: Vector2) -> void:
	_underlay.clear()
	_hill_count = 0
	var taken: Array[Vector2] = []
	# Холмы: сначала настоящие нагорья карты, затем добираем до ~14.
	var hill_spacing := 70.0 * _unit
	var highlands := _map.highland_cells
	var attempts := 0
	while taken.size() < 6 and not highlands.is_empty() and attempts < 120:
		attempts += 1
		var cell: Vector2i = highlands[random.randi_range(0, highlands.size() - 1)]
		var point := _to_canvas(_cell_local(cell, center))
		if _spot_free(point, taken, hill_spacing, _tower * 1.1):
			taken.append(point)
			_underlay.append({"kind": "hill", "at": point, "width": 36.0 * _unit})
	attempts = 0
	while taken.size() < 14 and attempts < 400:
		attempts += 1
		var point := _random_on_sheet(random)
		if _spot_free(point, taken, hill_spacing, _tower * 1.1):
			taken.append(point)
			_underlay.append({"kind": "hill", "at": point, "width": 36.0 * _unit})
	_hill_count = _underlay.size()
	# Травинки — густая россыпь.
	var tuft_taken: Array[Vector2] = taken.duplicate()
	attempts = 0
	var tufts := 0
	while tufts < 170 and attempts < 1500:
		attempts += 1
		var point := _random_on_sheet(random)
		if _spot_free(point, tuft_taken, 30.0 * _unit, _tower * 0.8):
			tuft_taken.append(point)
			_underlay.append({"kind": "tuft", "at": point, "width": 15.0 * _unit})
			tufts += 1


func _spot_free(point: Vector2, taken: Array[Vector2], spacing: float, castle_margin: float) -> bool:
	if not _on_sheet(point) or _inside_kingdom(point, castle_margin):
		return false
	if _near_trail(point, 9.0 * _unit):
		return false
	for shift in [Vector2.ZERO, Vector2(7.0, 0.0), Vector2(-7.0, 0.0), Vector2(0.0, 7.0), Vector2(0.0, -7.0)]:
		if _is_water_at(point + (shift as Vector2) * _unit):
			return false
	for other in taken:
		if other.distance_squared_to(point) < spacing * spacing:
			return false
	return true


## Вода рисуется по настоящим клеткам карты (реки с берегами и озёра), как на карте мира:
## заливка клеток + линия берега по границе с сушей.
func _build_water(center: Vector2) -> void:
	_water_cells.clear()
	_water_quads.clear()
	_coast = PackedVector2Array()
	var tile := tile_size()
	if not _tiles_ready():
		return
	for y in _map.rows:
		for x in _map.columns:
			if WorldMap.is_water_tile(_map.get_tile(x, y)):
				_water_cells[Vector2i(x, y)] = true
	var sides: Array = [
		[Vector2i(0, -1), 0, 1], [Vector2i(1, 0), 1, 2],
		[Vector2i(0, 1), 2, 3], [Vector2i(-1, 0), 3, 0],
	]
	for key in _water_cells:
		var cell: Vector2i = key
		var raw := PackedVector2Array([
			_to_canvas(Vector2(cell.x, cell.y) * tile - center),
			_to_canvas(Vector2(cell.x + 1, cell.y) * tile - center),
			_to_canvas(Vector2(cell.x + 1, cell.y + 1) * tile - center),
			_to_canvas(Vector2(cell.x, cell.y + 1) * tile - center),
		])
		var inside := true
		for corner in raw:
			if not Geometry2D.is_point_in_polygon(corner, _outer):
				inside = false
				break
		if not inside:
			continue
		var middle := (raw[0] + raw[2]) * 0.5
		var quad := PackedVector2Array()
		for corner in raw:
			quad.append(middle + (corner - middle) * 1.08)  # лёгкое перекрытие — без швов
		var quad_entry := {
			"poly": quad,
			"deep": _map.get_tile(cell.x, cell.y) == WorldMap.Tile.DEEP_WATER,
			"coast_end": 0,
		}
		_water_quads.append(quad_entry)
		for side in sides:
			var neighbor: Vector2i = cell + (side[0] as Vector2i)
			if neighbor.x < 0 or neighbor.y < 0 or neighbor.x >= _map.columns or neighbor.y >= _map.rows:
				continue
			if _water_cells.has(neighbor):
				continue
			_coast.append(raw[side[1]])
			_coast.append(raw[side[2]])
		quad_entry["coast_end"] = _coast.size()


func _is_water_at(point: Vector2) -> bool:
	var local := ((point - _offset) / _scale).rotated(-_angle)
	var tile := tile_size()
	var cell := Vector2i(floori((local.x + _world_center.x) / tile),
			floori((local.y + _world_center.y) / tile))
	return _water_cells.has(cell)


## Тропы к замку не повторяют дороги мира: это отдельная декоративная генерация.
## Главная тропа выходит из ворот и вьётся к краю листа, от неё отходят 2–3 ответвления,
## часть которых обрывается на полпути. Всё зависит от сида партии.
func _build_trails() -> void:
	_paths.clear()
	_path_grid.clear()
	if _stage < 2 or not _has_gate or _gate_edge < 0 or _kingdom.size() < 3:
		return
	var random := RandomNumberGenerator.new()
	random.seed = _map.seed_value ^ 0x7A7B
	var edge_a: Vector2 = _kingdom[_gate_edge]
	var edge_b: Vector2 = _kingdom[(_gate_edge + 1) % _kingdom.size()]
	var normal := (edge_b - edge_a).orthogonal().normalized()
	if normal.dot(_gate_at - _crown_at) < 0.0:
		normal = -normal
	var start := _gate_at + normal * _tower * 0.7
	var main_points := _walk_trail(start, normal, _pick_aim(start, normal, 0.9, random), 900, random)
	if main_points.size() < 6:
		return
	main_points.insert(0, _gate_at)
	main_points = _smooth_trail(main_points)
	_paths.append({"points": main_points, "main": true})
	var branches := random.randi_range(2, 3)
	for _branch in branches:
		var low := int(main_points.size() * 0.2)
		var high := int(main_points.size() * 0.85)
		if high - low < 4:
			break
		var at_index := random.randi_range(low, high)
		var from: Vector2 = main_points[at_index]
		var tangent := (main_points[at_index + 1] - main_points[at_index - 1]).normalized()
		var turn := random.randf_range(0.7, 1.35) * (1.0 if random.randf() > 0.5 else -1.0)
		var heading := tangent.rotated(turn)
		var target := _pick_aim(from, heading, 0.5, random)
		var limit := random.randi_range(60, 900) if random.randf() > 0.45 else random.randi_range(40, 110)
		var branch_points := _walk_trail(from, heading, target, limit, random)
		if branch_points.size() < 8:
			continue
		branch_points.insert(0, from)
		_paths.append({"points": _smooth_trail(branch_points), "main": false})
	for path in _paths:
		for point in (path["points"] as PackedVector2Array):
			var key := Vector2i(floori(point.x / 12.0), floori(point.y / 12.0))
			if not _path_grid.has(key):
				_path_grid[key] = []
			(_path_grid[key] as Array).append(point)


## Идёт от start к target, но «виляет»: направление = на цель + плавное колебание.
## Обходит замок и воду; уходит с листа — тропа заканчивается на краю.
func _walk_trail(start: Vector2, first_dir: Vector2, target: Vector2, max_steps: int,
		random: RandomNumberGenerator) -> PackedVector2Array:
	var points := PackedVector2Array()
	var step_length := 5.0 * _unit
	var heading := first_dir.angle()
	var cursor := start
	var phase_a := random.randf() * TAU
	var phase_b := random.randf() * TAU
	var swing := random.randf_range(0.8, 1.1)
	var best_distance := INF
	var best_step := 0
	for step in max_steps:
		var to_target := target - cursor
		var distance := to_target.length()
		if distance < step_length * 1.5:
			points.append(target)
			break
		# Не приближаемся к цели (упёрлись в воду или замок) — тропа просто обрывается.
		if distance < best_distance - 1.0:
			best_distance = distance
			best_step = step
		elif step - best_step > 35:
			break
		var fade := clampf(distance / (90.0 * _unit), 0.0, 1.0)
		var wander := (sin(float(step) * 0.032 + phase_a) * 0.55 + sin(float(step) * 0.085 + phase_b) * 0.22) * swing * fade
		var desired := to_target.angle() + wander
		heading += clampf(wrapf(desired - heading, -PI, PI), -0.1, 0.1)
		var next := cursor
		var moved := false
		for offset in [0.0, 0.5, -0.5, 1.0, -1.0, 1.5, -1.5]:
			var candidate: Vector2 = cursor + Vector2.from_angle(heading + float(offset)) * step_length
			if not _on_sheet(candidate):
				if not points.is_empty():
					points.append(candidate)
				return points
			if _is_water_at(candidate):
				continue
			if step > 10 and _inside_kingdom(candidate, _tower * 0.9):
				continue
			next = candidate
			heading += float(offset)
			moved = true
			break
		if not moved:
			break
		cursor = next
		points.append(cursor)
	return points


func _smooth_trail(points: PackedVector2Array) -> PackedVector2Array:
	var result := points
	for _pass in 2:
		var smooth := PackedVector2Array()
		for index in result.size():
			if index == 0 or index == result.size() - 1:
				smooth.append(result[index])
			else:
				smooth.append((result[index - 1] + result[index] * 2.0 + result[index + 1]) * 0.25)
		result = smooth
	return result


## Выбирает направление к краю листа, где меньше воды и замка и дальше всего идти.
func _pick_aim(origin: Vector2, base_dir: Vector2, spread: float, random: RandomNumberGenerator) -> Vector2:
	var best_target := _boundary_point(origin, base_dir)
	var best_score := -INF
	for _try in 10:
		var direction := base_dir.rotated(random.randf_range(-spread, spread))
		var water_hits := 0
		var length := 0.0
		for step in range(1, 400):
			var candidate := origin + direction * float(step) * 8.0
			if not _on_sheet(candidate):
				break
			length = float(step) * 8.0
			if _is_water_at(candidate) or (step > 6 and _inside_kingdom(candidate, _tower * 0.9)):
				water_hits += 1
		var score := length - float(water_hits) * 40.0
		if score > best_score:
			best_score = score
			best_target = _boundary_point(origin, direction)
	return best_target


func _boundary_point(origin: Vector2, direction: Vector2) -> Vector2:
	var unit_direction := direction.normalized()
	var last := origin
	for step in range(1, 1500):
		var candidate := origin + unit_direction * float(step) * 6.0
		if not _on_sheet(candidate):
			break
		last = candidate
	return last


func _near_trail(point: Vector2, margin: float) -> bool:
	if _path_grid.is_empty():
		return false
	var base := Vector2i(floori(point.x / 12.0), floori(point.y / 12.0))
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var key := base + Vector2i(dx, dy)
			if not _path_grid.has(key):
				continue
			for other in (_path_grid[key] as Array):
				if (other as Vector2).distance_squared_to(point) < margin * margin:
					return true
	return false


func _build_forest(random: RandomNumberGenerator, center: Vector2) -> void:
	_forest.clear()
	if _stage < 3 or not _tiles_ready():
		return
	var grid := {}
	var cell_size := 8.0 * _unit
	for y in _map.rows:
		for x in _map.columns:
			if _map.get_tile(x, y) != WorldMap.Tile.FOREST:
				continue
			if random.randf() > 0.34:
				continue
			var point := _to_canvas(_cell_local(Vector2i(x, y), center)) \
					+ Vector2(random.randf_range(-3.0, 3.0), random.randf_range(-3.0, 3.0))
			if not _on_sheet(point) or _inside_kingdom(point, _tower * 0.85) or _near_trail(point, 8.0 * _unit):
				continue
			var key := Vector2i(int(point.x / cell_size), int(point.y / cell_size))
			if grid.has(key):
				continue
			grid[key] = true
			var roll := random.randf()
			var kind := "tree" if roll < 0.45 else ("pine" if roll < 0.85 else "bush")
			var base_width: float = {"tree": 15.0, "pine": 16.0, "bush": 11.0}[kind]
			var width: float = base_width * _unit * [0.9, 1.0, 1.12][random.randi_range(0, 2)]
			_forest.append({"kind": kind, "at": point, "width": width})
			if _forest.size() >= 1100:
				break
	_forest.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a["at"] as Vector2).y < (b["at"] as Vector2).y
	)


# ---------------------------------------------------------------- рисование

func _sprite(kind: String, width: float) -> ImageTexture:
	var pixels := maxi(3, roundi(width))
	var key := "%s%d" % [kind, pixels]
	if _sprite_cache.has(key):
		return _sprite_cache[key]
	var source: Texture2D = TEX[kind]
	var image := source.get_image()
	if image == null:
		return null
	if image.is_compressed():
		image.decompress()
	image.resize(pixels, maxi(3, roundi(pixels * float(ASPECT[kind]))), Image.INTERPOLATE_LANCZOS)
	var texture := ImageTexture.create_from_image(image)
	_sprite_cache[key] = texture
	return texture


func _blit(kind: String, at: Vector2, width: float) -> void:
	var texture := _sprite(kind, width)
	if texture == null:
		return
	draw_texture(texture, (at - texture.get_size() * 0.5).round())


func _blit_rotated(kind: String, at: Vector2, width: float, rotation: float) -> void:
	var texture := _sprite(kind, width)
	if texture == null:
		return
	draw_set_transform(at, rotation, Vector2.ONE)
	draw_texture(texture, -texture.get_size() * 0.5)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_closed(points: PackedVector2Array, color: Color, width: float) -> void:
	if points.size() < 2:
		return
	var closed := points.duplicate()
	closed.append(points[0])
	draw_polyline(closed, color, width, true)


func _draw_dotted(points: PackedVector2Array, color: Color, width: float, dash: float, gap: float) -> void:
	if points.size() < 3:
		return
	var closed := points.duplicate()
	closed.append(points[0])
	_draw_dashed(closed, color, width, dash, gap)


func _draw_dashed(points: PackedVector2Array, color: Color, width: float, dash: float, gap: float) -> void:
	var drawing := true
	var remain := dash
	for index in range(1, points.size()):
		var start: Vector2 = points[index - 1]
		var finish: Vector2 = points[index]
		var span := finish - start
		var length := span.length()
		if length <= 0.001:
			continue
		var direction := span / length
		var travelled := 0.0
		while travelled < length - 0.001:
			var step := minf(remain, length - travelled)
			if drawing:
				var from := start + direction * travelled
				draw_line(from, from + direction * step, color, width, true)
			travelled += step
			remain -= step
			if remain <= 0.001:
				drawing = not drawing
				remain = dash if drawing else gap
