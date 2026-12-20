class_name WorldMap
extends RefCounted
## Оркестратор процедурной генерации: замок игрока среди природного ландшафта.
## Порядок: рельеф → реки → замок → леса → дороги → декор → валидация.
## Подсистемы подключаются динамически: если файла нет — работает запасная
## встроенная генерация, игра не ломается.
## Публичный API сохранён (от него зависит боевая логика): TILE_SIZE 32,
## процедурный замок игрока с воротами на юге, wall-функции, to_grid/to_world.

signal fortifications_changed

const TILE_SIZE := 32
const NAV_CELL_SIZE := 8
const NAV_CELLS_PER_TILE := 4
const WorldGenerationPipeline = preload("res://scripts/worldgen/world_generation_pipeline.gd")

## Ограничения размеров замка в клетках; фактическая форма и площадь меняются.
const CASTLE_MIN_AREA_CELLS := 1800
const CASTLE_MAX_AREA_CELLS := 2300
## Запретная для воды и деревьев зона вокруг замка — 8 клеток от стен.
const CASTLE_WALL_CLEARANCE_CELLS := 8
## Максимальные полуразмеры контура (сохраняют совместимость со старым API).
const CASTLE_HALF_W := 34
const CASTLE_HALF_H := 24
const CASTLE_SHAPES := ["pentagon", "square", "rectangle", "hexagon", "octagon"]

enum Tile {
	GRASS,
	DRY_GRASS,
	DIRT,
	SAND,
	WATER,
	FOREST,
	ROAD,
	COURTYARD,
	WALL,
	GATE,
	KEEP,
	BRIDGE,
	BUILDING,
	PALISADE,
	FIELD,
	SHALLOW_WATER,
	DEEP_WATER
}

enum NavigationStatus { FREE, WALL, WATER, GATE, STRUCTURE, DEEP_WATER, OUTSIDE }

var columns: int
var rows: int
var seed_value: int
var generation_revision := 0
var castle_position := Vector2i.ZERO
var castle_shape := "pentagon"
var castle_area_cells := 0
var castle_target_area_cells := 0
var _castle_vertices: Array[Vector2i] = []
var _castle_contains_cache: Dictionary = {}
var _castle_wall_buffer: Dictionary = {}
var tiles: Array = []
var _path_grids: Dictionary = {}
var _navigation_status := PackedByteArray()
var navigation_status_overrides: Dictionary = {}
var navigation_revision := 0
var _fortification_navigation_cells: Array[Vector2i] = []
## Пропсы: {kind: String, cell: Vector2i, variant: int}
var props: Array[Dictionary] = []
## Клетки ворот (2 шт., горизонтально) — рендер ставит по ним створки.
var gate_cells: Array[Vector2i] = []
var gate_open := true
## Внутренние ворота в конце gatehouse, также горизонтальная пара клеток.
var inner_gate_cells: Array[Vector2i] = []
## Здания используют sprite_key атласа; жилые дополнительно хранят roof и sprite_shape.
var buildings: Array[Dictionary] = []
## Башни: {cell: Vector2i (лево-верх), kind: "round_stone"/"square_wood"}
var towers: Array[Dictionary] = []
## Реки: массив рек, каждая — Array[Vector2i] клеток русла по течению.
var rivers: Array = []
var lakes: Array = []
var river_depths: Array[int] = []
## Все клетки воды (реки + озёра) для быстрого доступа.
var river_cells: Array[Vector2i] = []
## Возвышенности (elevation > 0.7) — хвойный лес, камни, вид валидатора.
var highland_cells: Array[Vector2i] = []
## Город замка: {name, cell, layout, shape, area}.
var cities: Array[Dictionary] = []
## Отчёт валидатора карты.
var validation_log: Array[String] = []
## Рельеф и влага (0..1) — результат TerrainGenerator.
var elevation: Array = []
var moisture: Array = []
## Прямоугольники, занятые структурами (замки, города) — для взаимных отступов.
var reserved_rects: Array[Rect2i] = []
var fortification_level := 0
var fortification_gatehouses: Array[Dictionary] = []
var wall_segments: Array[Dictionary] = []
var wall_geometry_cells: Dictionary = {}
var castle_road_cells: Dictionary = {}
var castle_residential_road_cells: Dictionary = {}
var _generation_random := RandomNumberGenerator.new()
var _generation_stage_completed := -1
var _generation_uses_subsystems := false


func generate(p_columns: int, p_rows: int, p_seed: int = 0) -> void:
	begin_generation(p_columns, p_rows, p_seed)
	for stage in range(7):
		if not generate_stage(stage):
			return
	for message in validation_log:
		print("WorldGen: ", message)


func begin_generation(p_columns: int, p_rows: int, p_seed: int = 0) -> void:
	WorldGenerationPipeline.begin_generation(self, p_columns, p_rows, p_seed)


func generate_stage(stage: int) -> bool:
	return WorldGenerationPipeline.generate_stage(self, stage)


## Запуск подсистем по порядку ТЗ. false — если ключевых нет, уходим в запасную.
func _run_subsystems(random: RandomNumberGenerator) -> bool:
	if not _generation_uses_subsystems:
		return false
	_generation_random = random
	_generation_stage_completed = -1
	for stage in range(7):
		if not generate_stage(stage):
			return false
	return true


## ---------- Запасная генерация (если подсистемы ещё не готовы) ----------


func _legacy_generate(random: RandomNumberGenerator) -> void:
	var elevation_noise := FastNoiseLite.new()
	elevation_noise.seed = seed_value
	elevation_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	elevation_noise.frequency = 0.05
	var moisture_noise := FastNoiseLite.new()
	moisture_noise.seed = seed_value + 101
	moisture_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	moisture_noise.frequency = 0.09
	var woods_noise := FastNoiseLite.new()
	woods_noise.seed = seed_value + 202
	woods_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	woods_noise.frequency = 0.075
	tiles.resize(rows)
	for y in rows:
		var row: Array = []
		row.resize(columns)
		for x in columns:
			row[x] = _legacy_terrain_at(x, y, elevation_noise, moisture_noise, woods_noise)
		tiles[y] = row
	_clear_water_near_castle()
	_legacy_castle()
	_legacy_props(random)


func _legacy_terrain_at(
	x: int,
	y: int,
	elevation_noise: FastNoiseLite,
	moisture_noise: FastNoiseLite,
	woods_noise: FastNoiseLite
) -> int:
	var elev := elevation_noise.get_noise_2d(float(x), float(y))
	if elev < -0.46:
		return Tile.WATER
	if elev < -0.34:
		return Tile.SAND
	if woods_noise.get_noise_2d(float(x), float(y)) > 0.34:
		return Tile.FOREST
	var wet := moisture_noise.get_noise_2d(float(x), float(y))
	if wet > 0.42:
		return Tile.DIRT
	if wet < -0.52:
		return Tile.DRY_GRASS
	return Tile.GRASS


func castle_wall_buffer_cells() -> Dictionary:
	if not _castle_wall_buffer.is_empty():
		return _castle_wall_buffer
	for y in range(rows):
		for x in range(columns):
			var cell := Vector2i(x, y)
			if castle_contains_cell(cell):
				_castle_wall_buffer[cell] = true
	var radius_squared := CASTLE_WALL_CLEARANCE_CELLS * CASTLE_WALL_CLEARANCE_CELLS
	for wall_cell in castle_wall_cells():
		for dy in range(-CASTLE_WALL_CLEARANCE_CELLS, CASTLE_WALL_CLEARANCE_CELLS + 1):
			for dx in range(-CASTLE_WALL_CLEARANCE_CELLS, CASTLE_WALL_CLEARANCE_CELLS + 1):
				if dx * dx + dy * dy <= radius_squared:
					_castle_wall_buffer[wall_cell + Vector2i(dx, dy)] = true
	return _castle_wall_buffer


func _clear_water_near_castle() -> void:
	var cleared := 0
	for cell: Vector2i in castle_wall_buffer_cells():
		if cell.x < 0 or cell.y < 0 or cell.x >= columns or cell.y >= rows:
			continue
		if is_water_tile(get_tile(cell.x, cell.y)):
			set_tile(cell.x, cell.y, Tile.GRASS)
			cleared += 1
	if cleared > 0:
		validation_log.append("Замок: удалено клеток воды в защитной зоне — %d" % cleared)


func _legacy_castle() -> void:
	var bounds := castle_cell_bounds()
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			var cell := Vector2i(x, y)
			if castle_contains_cell(cell):
				set_tile(x, y, Tile.COURTYARD)
	for cell in castle_wall_cells():
		set_tile(cell.x, cell.y, Tile.WALL)
	gate_cells = castle_gate_cells()
	for cell in gate_cells:
		set_tile(cell.x, cell.y, Tile.GATE)
	var chapel_cell := Vector2i(castle_position.x - 5, castle_position.y - 4)
	for offset in [
		Vector2i(0, 1),
		Vector2i(0, 2),
		Vector2i(1, 0),
		Vector2i(1, 1),
		Vector2i(1, 2),
		Vector2i(1, 3),
		Vector2i(2, 0),
		Vector2i(2, 1),
		Vector2i(2, 2),
		Vector2i(2, 3),
		Vector2i(3, 1),
		Vector2i(3, 2)
	]:
		set_tile(chapel_cell.x + offset.x, chapel_cell.y + offset.y, Tile.BUILDING)
	buildings.append(
		{
			"kind": "chapel",
			"cell": chapel_cell,
			"w": 4,
			"h": 4,
			"district": "castle",
			"sprite_key": "civic/chapel/slate",
			"door_cell": chapel_cell + Vector2i(1, 4)
		}
	)
	var warehouse_cell := Vector2i(castle_position.x + 5, castle_position.y - 2)
	for y in range(3):
		for x in range(5):
			set_tile(warehouse_cell.x + x, warehouse_cell.y + y, Tile.BUILDING)
	buildings.append(
		{
			"kind": "warehouse",
			"cell": warehouse_cell,
			"w": 5,
			"h": 3,
			"district": "castle",
			"sprite_key": "warehouse/food/full",
			"door_cell": warehouse_cell + Vector2i(2, 3)
		}
	)
	if gate_cells.size() >= 2:
		for y in range(gate_cells[0].y + 1, rows):
			for gate_cell in gate_cells:
				set_tile(gate_cell.x, y, Tile.ROAD)
	for corner in castle_wall_vertices():
		towers.append({"cell": corner, "kind": "round_stone", "size": "large"})


func _legacy_props(random: RandomNumberGenerator) -> void:
	var tree_exclusion := castle_wall_buffer_cells()
	for y in rows:
		for x in columns:
			var tile: int = tiles[y][x]
			var cell := Vector2i(x, y)
			if tree_exclusion.has(cell):
				if tile == Tile.FOREST:
					set_tile(x, y, Tile.GRASS)
				continue
			match tile:
				Tile.FOREST:
					var roll := random.randf()
					if roll < 0.7:
						props.append(
							{"kind": "tree/oak", "cell": cell, "variant": random.randi_range(0, 2)}
						)
					elif roll < 0.85:
						props.append(
							{"kind": "tree/pine", "cell": cell, "variant": random.randi_range(0, 1)}
						)
					elif roll < 0.9:
						props.append(
							{
								"kind": "tree/small",
								"cell": cell,
								"variant": random.randi_range(0, 1)
							}
						)
					elif roll < 0.94:
						props.append(
							{"kind": "bush", "cell": cell, "variant": random.randi_range(0, 2)}
						)
				Tile.GRASS, Tile.DRY_GRASS, Tile.DIRT:
					var grass_roll := random.randf()
					if grass_roll < 0.018:
						props.append(
							{"kind": "bush", "cell": cell, "variant": random.randi_range(0, 2)}
						)
					elif grass_roll < 0.021:
						props.append({"kind": "stump", "cell": cell, "variant": 0})
					elif grass_roll < 0.024:
						props.append(
							{
								"kind": "tree/small",
								"cell": cell,
								"variant": random.randi_range(0, 1)
							}
						)


func _configure_castle_shape(random: RandomNumberGenerator) -> void:
	castle_shape = CASTLE_SHAPES[random.randi_range(0, CASTLE_SHAPES.size() - 1)]
	var variant := random.randi_range(0, 1) if castle_shape == "pentagon" else 0
	var aspect := 1.0
	var area_ratio := 1.0
	match castle_shape:
		"rectangle":
			aspect = random.randf_range(1.15, 1.55)
		"pentagon":
			aspect = random.randf_range(1.25, 1.5)
			area_ratio = 0.77
		"hexagon":
			aspect = random.randf_range(1.15, 1.45)
			area_ratio = 0.84
		"octagon":
			aspect = random.randf_range(1.15, 1.45)
			area_ratio = 0.95
	var max_half_w := mini(CASTLE_HALF_W, (columns - 3) / 2)
	var max_half_h := mini(CASTLE_HALF_H, (rows - 3) / 2)
	var max_area: int
	if castle_shape == "square":
		var max_half_side := mini(max_half_w, max_half_h)
		max_area = _polygon_area_cells(
			_castle_polygon_for_dimensions(max_half_side, max_half_side, variant)
		)
	else:
		max_area = _polygon_area_cells(
			_castle_polygon_for_dimensions(max_half_w, max_half_h, variant)
		)
	var target_min := mini(CASTLE_MIN_AREA_CELLS + 100, max_area)
	var target_max := mini(CASTLE_MAX_AREA_CELLS - 100, max_area)
	castle_target_area_cells = random.randi_range(target_min, target_max)
	var target_bounds_area := float(castle_target_area_cells) / area_ratio
	var half_w := clampi(roundi(sqrt(target_bounds_area * aspect) * 0.5), 12, max_half_w)
	var half_h := clampi(roundi(sqrt(target_bounds_area / aspect) * 0.5), 12, max_half_h)
	var vertices := _castle_polygon_for_dimensions(half_w, half_h, variant)
	var area := _polygon_area_cells(vertices)
	var attempts := 0
	while area < castle_target_area_cells and attempts < 100:
		if castle_shape == "square" and half_w < max_half_w and half_h < max_half_h:
			half_w += 1
			half_h += 1
		elif float(half_w) / float(half_h) < aspect and half_w < max_half_w:
			half_w += 1
		elif half_h < max_half_h:
			half_h += 1
		elif half_w < max_half_w:
			half_w += 1
		else:
			break
		vertices = _castle_polygon_for_dimensions(half_w, half_h, variant)
		area = _polygon_area_cells(vertices)
		attempts += 1
	if castle_shape == "square":
		var half_side := mini(maxi(half_w, half_h), mini(max_half_w, max_half_h))
		while (
			half_side < mini(max_half_w, max_half_h)
			and (
				_polygon_area_cells(_castle_polygon_for_dimensions(half_side, half_side, variant))
				< castle_target_area_cells
			)
		):
			half_side += 1
		half_w = half_side
		half_h = half_side
		vertices = _castle_polygon_for_dimensions(half_w, half_h, variant)
		area = _polygon_area_cells(vertices)
	while area > CASTLE_MAX_AREA_CELLS and attempts < 200:
		if castle_shape == "square" and half_w > 12 and half_h > 12:
			half_w -= 1
			half_h -= 1
		elif float(half_w) / float(half_h) > aspect and half_w > 12:
			half_w -= 1
		elif half_h > 12:
			half_h -= 1
		elif half_w > 12:
			half_w -= 1
		else:
			break
		vertices = _castle_polygon_for_dimensions(half_w, half_h, variant)
		area = _polygon_area_cells(vertices)
		attempts += 1

	_castle_vertices = vertices
	_castle_contains_cache.clear()
	castle_area_cells = area
	if castle_area_cells < CASTLE_MIN_AREA_CELLS or castle_area_cells > CASTLE_MAX_AREA_CELLS:
		push_error(
			(
				"Castle shape %s has invalid area %d (allowed %d-%d)"
				% [castle_shape, castle_area_cells, CASTLE_MIN_AREA_CELLS, CASTLE_MAX_AREA_CELLS]
			)
		)


func _castle_polygon_for_dimensions(half_w: int, half_h: int, variant: int) -> Array[Vector2i]:
	var offsets: Array[Vector2i] = []
	match castle_shape:
		"square", "rectangle":
			offsets = [
				Vector2i(-half_w, -half_h),
				Vector2i(half_w, -half_h),
				Vector2i(half_w, half_h),
				Vector2i(-half_w, half_h),
			]
		"pentagon":
			if variant == 0:
				var shoulder_y := -maxi(2, roundi(float(half_h) * 0.3))
				var lower_x := roundi(float(half_w) * 0.86)
				offsets = [
					Vector2i(0, -half_h),
					Vector2i(half_w, shoulder_y),
					Vector2i(lower_x, half_h),
					Vector2i(-lower_x, half_h),
					Vector2i(-half_w, shoulder_y),
				]
			else:
				var shoulder_x := roundi(float(half_w) * 0.72)
				var lower_x := roundi(float(half_w) * 0.8)
				var shoulder_y := -maxi(2, roundi(float(half_h) * 0.45))
				offsets = [
					Vector2i(-shoulder_x, shoulder_y),
					Vector2i(0, -half_h),
					Vector2i(shoulder_x, shoulder_y),
					Vector2i(lower_x, half_h),
					Vector2i(-lower_x, half_h),
				]
		"hexagon":
			var cut_x := maxi(2, roundi(float(half_w) * 0.32))
			offsets = [
				Vector2i(-half_w + cut_x, -half_h),
				Vector2i(half_w - cut_x, -half_h),
				Vector2i(half_w, 0),
				Vector2i(half_w - cut_x, half_h),
				Vector2i(-half_w + cut_x, half_h),
				Vector2i(-half_w, 0),
			]
		"octagon":
			var cut := maxi(2, roundi(float(mini(half_w, half_h)) * 0.35))
			offsets = [
				Vector2i(-half_w + cut, -half_h),
				Vector2i(half_w - cut, -half_h),
				Vector2i(half_w, -half_h + cut),
				Vector2i(half_w, half_h - cut),
				Vector2i(half_w - cut, half_h),
				Vector2i(-half_w + cut, half_h),
				Vector2i(-half_w, half_h - cut),
				Vector2i(-half_w, -half_h + cut),
			]
	var vertices: Array[Vector2i] = []
	for offset in offsets:
		vertices.append(castle_position + offset)
	return vertices


func _polygon_area_cells(vertices: Array[Vector2i]) -> int:
	var twice_area := 0.0
	for index in vertices.size():
		var current: Vector2i = vertices[index]
		var next: Vector2i = vertices[(index + 1) % vertices.size()]
		twice_area += float(current.x * next.y - next.x * current.y)
	return roundi(absf(twice_area) * 0.5)


## ---------- Публичный API (зависимости боевой логики) ----------


func get_tile(x: int, y: int) -> int:
	if x < 0 or y < 0 or x >= columns or y >= rows:
		return Tile.WATER
	return tiles[y][x]


static func is_water_tile(tile: int) -> bool:
	return tile == Tile.WATER or tile == Tile.SHALLOW_WATER or tile == Tile.DEEP_WATER


func set_tile(x: int, y: int, tile: int) -> void:
	if x >= 0 and y >= 0 and x < columns and y < rows:
		if tiles[y][x] != tile:
			tiles[y][x] = tile
			_invalidate_navigation()


func set_gate_open(open: bool) -> void:
	if gate_open == open:
		return
	gate_open = open
	_invalidate_navigation()


func to_grid(world_position: Vector2) -> Vector2i:
	return Vector2i(floori(world_position.x / TILE_SIZE), floori(world_position.y / TILE_SIZE))


func to_world(grid_position: Vector2i) -> Vector2:
	return Vector2(
		grid_position.x * TILE_SIZE + TILE_SIZE * 0.5, grid_position.y * TILE_SIZE + TILE_SIZE * 0.5
	)


func navigation_grid(world_position: Vector2) -> Vector2i:
	return Vector2i(
		floori(world_position.x / NAV_CELL_SIZE), floori(world_position.y / NAV_CELL_SIZE)
	)


func navigation_world(grid_position: Vector2i) -> Vector2:
	return Vector2(
		grid_position.x * NAV_CELL_SIZE + NAV_CELL_SIZE * 0.5,
		grid_position.y * NAV_CELL_SIZE + NAV_CELL_SIZE * 0.5
	)


func navigation_size() -> Vector2i:
	return Vector2i(columns * NAV_CELLS_PER_TILE, rows * NAV_CELLS_PER_TILE)


func navigation_status_at(cell: Vector2i) -> int:
	var size := navigation_size()
	if cell.x < 0 or cell.y < 0 or cell.x >= size.x or cell.y >= size.y:
		return NavigationStatus.OUTSIDE
	_ensure_navigation_status()
	return int(_navigation_status[cell.y * size.x + cell.x])


func set_navigation_status_cells(cells: Array[Vector2i], status: int) -> void:
	var size := navigation_size()
	var changed := false
	for cell in cells:
		if cell.x < 0 or cell.y < 0 or cell.x >= size.x or cell.y >= size.y:
			continue
		if status == NavigationStatus.FREE:
			changed = navigation_status_overrides.erase(cell) or changed
		elif int(navigation_status_overrides.get(cell, -1)) != status:
			navigation_status_overrides[cell] = status
			changed = true
	if changed:
		_invalidate_navigation()


func is_navigation_cell_passable(
	cell: Vector2i,
	p_gate_open: bool = true,
	allow_walls: bool = false,
	allow_water: bool = false
) -> bool:
	match navigation_status_at(cell):
		NavigationStatus.FREE:
			return true
		NavigationStatus.WATER:
			return allow_water
		NavigationStatus.GATE:
			return p_gate_open or allow_walls
		NavigationStatus.WALL:
			return allow_walls
	return false


func prepare_navigation() -> void:
	_ensure_navigation_status()
	for gate_is_open in [false, true]:
		for allow_water in [false, true]:
			_path_grid(gate_is_open, allow_water)


func refresh_navigation_obstacles() -> void:
	for cell in _fortification_navigation_cells:
		if int(navigation_status_overrides.get(cell, -1)) == NavigationStatus.WALL:
			navigation_status_overrides.erase(cell)
	_fortification_navigation_cells.clear()
	var size := navigation_size()
	for tower in towers:
		var center: Vector2 = tower.get("world_position",
				to_world(tower.get("cell", Vector2i(-1, -1))))
		var radius := float(tower.get("collision_radius", 16.0))
		_mark_fortification_circle(center, radius, size)
	for segment in wall_segments:
		_mark_fortification_segment(
			segment.get("start", Vector2.ZERO),
			segment.get("finish", Vector2.ZERO),
			float(segment.get("thickness", TILE_SIZE)),
			size
		)
	for cell in _fortification_navigation_cells:
		var tile_x := floori(float(cell.x) / float(NAV_CELLS_PER_TILE))
		var tile_y := floori(float(cell.y) / float(NAV_CELLS_PER_TILE))
		if get_tile(tile_x, tile_y) == Tile.GATE:
			continue
		navigation_status_overrides[cell] = NavigationStatus.WALL
	_invalidate_navigation()


func _mark_fortification_circle(center: Vector2, radius: float, size: Vector2i) -> void:
	var padding := radius + NAV_CELL_SIZE * 0.71
	var min_cell := navigation_grid(center - Vector2.ONE * padding)
	var max_cell := navigation_grid(center + Vector2.ONE * padding)
	for y in range(maxi(0, min_cell.y), mini(size.y, max_cell.y + 1)):
		for x in range(maxi(0, min_cell.x), mini(size.x, max_cell.x + 1)):
			var cell := Vector2i(x, y)
			if navigation_world(cell).distance_to(center) <= padding:
				if not _fortification_navigation_cells.has(cell):
					_fortification_navigation_cells.append(cell)


func _mark_fortification_segment(
	start: Vector2, finish: Vector2, thickness: float, size: Vector2i
) -> void:
	var padding := thickness * 0.5 + NAV_CELL_SIZE * 0.71
	var bounds := Rect2(start, finish - start).abs().grow(padding)
	var min_cell := navigation_grid(bounds.position)
	var max_cell := navigation_grid(bounds.end)
	var edge := finish - start
	var edge_length_squared := edge.length_squared()
	for y in range(maxi(0, min_cell.y), mini(size.y, max_cell.y + 1)):
		for x in range(maxi(0, min_cell.x), mini(size.x, max_cell.x + 1)):
			var cell := Vector2i(x, y)
			var point := navigation_world(cell)
			var ratio := 0.0
			if edge_length_squared > 0.0:
				ratio = clampf((point - start).dot(edge) / edge_length_squared, 0.0, 1.0)
			if point.distance_to(start + edge * ratio) <= padding:
				if not _fortification_navigation_cells.has(cell):
					_fortification_navigation_cells.append(cell)


func is_navigation_position_passable(
	world_position: Vector2,
	radius: float = 0.0,
	p_gate_open: bool = true,
	allow_walls: bool = false,
	allow_water: bool = false
) -> bool:
	var safe_radius := maxf(radius, 0.0)
	var min_cell := navigation_grid(world_position - Vector2.ONE * safe_radius)
	var max_cell := navigation_grid(world_position + Vector2.ONE * safe_radius)
	for y in range(min_cell.y, max_cell.y + 1):
		for x in range(min_cell.x, max_cell.x + 1):
			var cell := Vector2i(x, y)
			if is_navigation_cell_passable(cell, p_gate_open, allow_walls, allow_water):
				continue
			var rect := Rect2(
				Vector2(cell) * NAV_CELL_SIZE,
				Vector2.ONE * NAV_CELL_SIZE
			)
			var closest := Vector2(
				clampf(world_position.x, rect.position.x, rect.end.x),
				clampf(world_position.y, rect.position.y, rect.end.y)
			)
			if world_position.distance_squared_to(closest) <= safe_radius * safe_radius:
				return false
	return true


func navigation_segment_passable(
	start: Vector2,
	finish: Vector2,
	radius: float = 0.0,
	p_gate_open: bool = true,
	allow_walls: bool = false,
	allow_water: bool = false
) -> bool:
	var distance := start.distance_to(finish)
	var steps := maxi(1, ceili(distance / float(NAV_CELL_SIZE * 0.5)))
	for step in range(steps + 1):
		var point := start.lerp(finish, float(step) / float(steps))
		if not is_navigation_position_passable(
			point, radius, p_gate_open, allow_walls, allow_water
		):
			return false
	return true


func nearest_navigation_position(
	world_position: Vector2,
	radius: float = 0.0,
	p_gate_open: bool = true,
	allow_water: bool = false
) -> Vector2:
	if is_navigation_position_passable(
		world_position, radius, p_gate_open, false, allow_water
	):
		return world_position
	var origin := navigation_grid(world_position)
	var size := navigation_size()
	for search_radius in range(1, 13):
		var best := Vector2(-1.0, -1.0)
		var best_distance := INF
		for dy in range(-search_radius, search_radius + 1):
			for dx in range(-search_radius, search_radius + 1):
				if maxi(absi(dx), absi(dy)) != search_radius:
					continue
				var cell := origin + Vector2i(dx, dy)
				if cell.x < 0 or cell.y < 0 or cell.x >= size.x or cell.y >= size.y:
					continue
				var candidate := navigation_world(cell)
				if not is_navigation_position_passable(
					candidate, radius, p_gate_open, false, allow_water
				):
					continue
				var candidate_distance := candidate.distance_squared_to(world_position)
				if candidate_distance < best_distance:
					best = candidate
					best_distance = candidate_distance
		if best.x >= 0.0:
			return best
	return Vector2(-1.0, -1.0)


func _invalidate_navigation() -> void:
	_navigation_status.clear()
	_path_grids.clear()
	navigation_revision += 1


func _ensure_navigation_status() -> void:
	if not _navigation_status.is_empty():
		return
	var size := navigation_size()
	_navigation_status.resize(size.x * size.y)
	for y in range(size.y):
		for x in range(size.x):
			var tile_x := floori(float(x) / float(NAV_CELLS_PER_TILE))
			var tile_y := floori(float(y) / float(NAV_CELLS_PER_TILE))
			var tile: int = get_tile(tile_x, tile_y)
			var status := NavigationStatus.FREE
			if tile == Tile.DEEP_WATER:
				status = NavigationStatus.DEEP_WATER
			elif tile == Tile.WATER:
				status = NavigationStatus.WATER
			elif tile == Tile.SHALLOW_WATER:
				status = NavigationStatus.FREE
			else:
				match tile:
					Tile.WALL:
						status = NavigationStatus.WALL
					Tile.GATE:
						status = NavigationStatus.GATE
					Tile.KEEP, Tile.BUILDING, Tile.PALISADE:
						status = NavigationStatus.STRUCTURE
			_navigation_status[y * size.x + x] = status
	for cell: Vector2i in navigation_status_overrides:
		if cell.x >= 0 and cell.y >= 0 and cell.x < size.x and cell.y < size.y:
			_navigation_status[cell.y * size.x + cell.x] = int(navigation_status_overrides[cell])


func is_buildable(grid_position: Vector2i) -> bool:
	if (
		grid_position.x < 0
		or grid_position.y < 0
		or grid_position.x >= columns
		or grid_position.y >= rows
	):
		return false
	var tile := get_tile(grid_position.x, grid_position.y)
	return tile == Tile.GRASS or tile == Tile.DRY_GRASS or tile == Tile.DIRT


## ---------- Периметр стен (гарнизон: подъём на башню, ходьба по стене) ----------


## Размер ограничивающего прямоугольника замка в клетках.
func castle_wall_size() -> Vector2i:
	return castle_cell_bounds().size


func castle_cell_bounds() -> Rect2i:
	if _castle_vertices.is_empty():
		return Rect2i(
			castle_position.x - CASTLE_HALF_W,
			castle_position.y - CASTLE_HALF_H,
			CASTLE_HALF_W * 2 + 1,
			CASTLE_HALF_H * 2 + 1
		)
	var min_x := _castle_vertices[0].x
	var max_x := _castle_vertices[0].x
	var min_y := _castle_vertices[0].y
	var max_y := _castle_vertices[0].y
	for vertex in _castle_vertices:
		min_x = mini(min_x, vertex.x)
		max_x = maxi(max_x, vertex.x)
		min_y = mini(min_y, vertex.y)
		max_y = maxi(max_y, vertex.y)
	return Rect2i(Vector2i(min_x, min_y), Vector2i(max_x - min_x + 1, max_y - min_y + 1))


func castle_wall_vertices() -> Array[Vector2i]:
	return _castle_vertices.duplicate()


func loading_outer_polygon() -> Array[Vector2]:
	return [
		Vector2.ZERO,
		Vector2(columns * TILE_SIZE, 0.0),
		Vector2(columns * TILE_SIZE, rows * TILE_SIZE),
		Vector2(0.0, rows * TILE_SIZE),
	]


func loading_kingdom_polygon() -> Array[Vector2]:
	var polygon: Array[Vector2] = []
	for vertex in _castle_vertices:
		polygon.append(to_world(vertex))
	return polygon


func castle_contains_cell(cell: Vector2i) -> bool:
	if _castle_vertices.is_empty():
		return false
	if _castle_contains_cache.has(cell):
		return bool(_castle_contains_cache[cell])
	var polygon := PackedVector2Array()
	for vertex in _castle_vertices:
		polygon.append(Vector2(vertex) + Vector2(0.5, 0.5))
	var contains := Geometry2D.is_point_in_polygon(Vector2(cell) + Vector2(0.5, 0.5), polygon)
	_castle_contains_cache[cell] = contains
	return contains


func castle_wall_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var vertices := castle_wall_vertices()
	for index in vertices.size():
		var start: Vector2i = vertices[index]
		var finish: Vector2i = vertices[(index + 1) % vertices.size()]
		var delta := finish - start
		var steps := maxi(absi(delta.x), absi(delta.y))
		var previous := start
		for step in range(steps + 1):
			var cell := (
				start
				+ Vector2i(
					roundi(float(delta.x) * float(step) / float(steps)),
					roundi(float(delta.y) * float(step) / float(steps))
				)
			)
			if step > 0 and absi(cell.x - previous.x) == 1 and absi(cell.y - previous.y) == 1:
				var inner_a := Vector2i(cell.x, previous.y)
				var inner_b := Vector2i(previous.x, cell.y)
				var extra := inner_a if castle_contains_cell(inner_a) else inner_b
				if not cells.has(extra):
					cells.append(extra)
			if not cells.has(cell):
				cells.append(cell)
			previous = cell
	return cells


func castle_gate_cells(preferred_left_x: int = -1) -> Array[Vector2i]:
	var wall_cells := castle_wall_cells()
	if wall_cells.is_empty():
		return []
	var bottom_y := wall_cells[0].y
	for cell in wall_cells:
		bottom_y = maxi(bottom_y, cell.y)
	var best_left := Vector2i(-1, -1)
	var target_x := castle_position.x if preferred_left_x < 0 else preferred_left_x
	var best_distance := INF
	for cell in wall_cells:
		if cell.y != bottom_y or not wall_cells.has(cell + Vector2i.RIGHT):
			continue
		var distance := absf(float(cell.x) - float(target_x))
		if distance < best_distance:
			best_distance = distance
			best_left = cell
	if best_left.x < 0:
		return []
	return [best_left, best_left + Vector2i.RIGHT]


## Длина замкнутого контура стен в пикселях.
func wall_perimeter_length() -> float:
	var vertices := castle_wall_vertices()
	var perimeter := 0.0
	for index in vertices.size():
		perimeter += to_world(vertices[index]).distance_to(
			to_world(vertices[(index + 1) % vertices.size()])
		)
	return perimeter


## Точка на стене; t — пиксели по периметру от первой вершины.
func wall_point(t: float) -> Vector2:
	var vertices := castle_wall_vertices()
	if vertices.is_empty():
		return castle_center_world()
	var perimeter := wall_perimeter_length()
	if perimeter <= 0.0:
		return to_world(vertices[0])
	var remaining := fposmod(t, perimeter)
	for index in vertices.size():
		var start := to_world(vertices[index])
		var finish := to_world(vertices[(index + 1) % vertices.size()])
		var segment_length := start.distance_to(finish)
		if remaining <= segment_length:
			return start.lerp(finish, remaining / segment_length)
		remaining -= segment_length
	return to_world(vertices[0])


## Ближайшее значение t на периметре к мировой точке.
func wall_t(world_point: Vector2) -> float:
	var vertices := castle_wall_vertices()
	var travelled := 0.0
	var best_t := 0.0
	var best_distance := INF
	for index in vertices.size():
		var start := to_world(vertices[index])
		var edge := to_world(vertices[(index + 1) % vertices.size()]) - start
		var length_squared := edge.length_squared()
		var fraction := clampf((world_point - start).dot(edge) / length_squared, 0.0, 1.0)
		var distance := world_point.distance_to(start + edge * fraction)
		if distance < best_distance:
			best_distance = distance
			best_t = travelled + sqrt(length_squared) * fraction
		travelled += sqrt(length_squared)
	return best_t


## Ближайшая точка подъёма на стены (башни замка) в мировых координатах.
func nearest_tower_world(world_point: Vector2) -> Vector2:
	var best := castle_center_world()
	var best_d := INF
	for corner in castle_wall_vertices():
		var base := to_world(corner)
		var d := base.distance_to(world_point)
		if d < best_d:
			best_d = d
			best = base
	return best


## Точки подъёма на стены в мировых координатах: башни внутри кольца замка.
func climb_points_world() -> Array[Vector2]:
	var points: Array[Vector2] = []
	for cell in tower_climb_cells():
		points.append(to_world(cell))
	return points


func tower_climb_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var wall_cells := castle_wall_cells()
	for tower in towers:
		var cell: Vector2i = tower.get("cell", Vector2i(-1, -1))
		if wall_cells.has(cell) or castle_contains_cell(cell):
			cells.append(cell)
	return cells


func is_tower_climb_cell(cell: Vector2i) -> bool:
	return tower_climb_cells().has(cell)


func is_wall_climb_cell(cell: Vector2i) -> bool:
	return get_tile(cell.x, cell.y) == Tile.WALL \
			and castle_wall_cells().has(cell) \
			and not is_tower_climb_cell(cell)


func wall_climb_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for cell in castle_wall_cells():
		if is_wall_climb_cell(cell):
			cells.append(cell)
	return cells


func is_tower_inner_side(cell: Vector2i, world_position: Vector2) -> bool:
	var outward := (to_world(cell) - castle_center_world()).normalized()
	return outward.length_squared() > 0.0 \
			and (world_position - to_world(cell)).dot(outward) < 0.0


func tower_entry_point(
	cell: Vector2i, inside: bool, unit_radius: float = 0.0
) -> Vector2:
	if not is_tower_climb_cell(cell):
		return Vector2.ZERO
	var outward := (to_world(cell) - castle_center_world()).normalized()
	if outward.length_squared() == 0.0:
		outward = Vector2.DOWN
	var side := -1.0 if inside else 1.0
	return to_world(cell) + outward * side * (
		TILE_SIZE * 1.15 + maxf(unit_radius, 0.0)
	)


func is_fortification_world_point(world_position: Vector2) -> bool:
	var cell := to_grid(world_position)
	if get_tile(cell.x, cell.y) in [Tile.WALL, Tile.GATE] \
			or is_tower_climb_cell(cell):
		return true
	return wall_segment_index_at(world_position) >= 0


func destroy_wall_segment(segment: Dictionary) -> void:
	var index := wall_segments.find(segment)
	if index < 0:
		return
	wall_segments.remove_at(index)
	refresh_navigation_obstacles()
	emit_signal("fortifications_changed")


func destroy_tower(tower: Dictionary) -> void:
	var index := towers.find(tower)
	if index < 0:
		return
	towers.remove_at(index)
	refresh_navigation_obstacles()
	emit_signal("fortifications_changed")


## Прямоугольник замка в мировых координатах (для зон урона по замку).
func castle_rect_world() -> Rect2:
	var bounds := castle_cell_bounds()
	return Rect2(
		bounds.position.x * TILE_SIZE,
		bounds.position.y * TILE_SIZE,
		bounds.size.x * TILE_SIZE,
		bounds.size.y * TILE_SIZE
	)


func castle_center_world() -> Vector2:
	return to_world(castle_position)


func wall_segment_index_at(world_position: Vector2) -> int:
	var best_edge := -1
	var best_distance := INF
	var max_distance := 0.0
	for segment_index in wall_segments.size():
		var segment: Dictionary = wall_segments[segment_index]
		var start: Vector2 = segment["start"]
		var finish: Vector2 = segment["finish"]
		var edge := finish - start
		var ratio := 0.0
		if edge.length_squared() > 0.0:
			ratio = clampf((world_position - start).dot(edge) / edge.length_squared(), 0.0, 1.0)
		var distance := world_position.distance_to(start + edge * ratio)
		if distance < best_distance:
			best_distance = distance
			best_edge = int(segment.get("edge_index", segment_index))
			max_distance = float(segment.get("thickness", TILE_SIZE)) * 0.5
	return best_edge if best_distance <= max_distance else -1


## ---------- Поиск пути (BFS по сетке, обход стен/воды) ----------


## Проходима ли клетка для наземного движения (стены — только через ворота).
func is_cell_passable(cell: Vector2i, p_gate_open: Variant = null) -> bool:
	if cell.x < 0 or cell.y < 0 or cell.x >= columns or cell.y >= rows:
		return false
	var tile: int = tiles[cell.y][cell.x]
	if (
		is_water_tile(tile)
		or tile == Tile.KEEP
		or tile == Tile.BUILDING
		or tile == Tile.PALISADE
		or tile == Tile.WALL
	):
		return false
	if tile == Tile.GATE:
		return gate_open if p_gate_open == null else bool(p_gate_open)
	return true


func nearest_passable_world(point: Vector2, p_gate_open: bool = true) -> Vector2:
	var cell := to_grid(point)
	if is_cell_passable(cell, p_gate_open):
		return point
	var nearest := _nearest_passable_cell(cell, p_gate_open)
	if nearest.x >= 0:
		return to_world(nearest)
	var best := Vector2i(-1, -1)
	var best_distance := INF
	for y in rows:
		for x in columns:
			var candidate := Vector2i(x, y)
			if not is_cell_passable(candidate, p_gate_open):
				continue
			var distance := float(candidate.distance_squared_to(cell))
			if distance < best_distance:
				best = candidate
				best_distance = distance
	return to_world(best) if best.x >= 0 else point


func _path_grid(p_gate_open: bool, allow_water: bool = false) -> AStarGrid2D:
	var cache_key := "%d:%d" % [int(p_gate_open), int(allow_water)]
	if _path_grids.has(cache_key):
		return _path_grids[cache_key]
	var size := navigation_size()
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(0, 0, size.x, size.y)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.update()
	for y in range(size.y):
		for x in range(size.x):
			var cell := Vector2i(x, y)
			var tile_x := floori(float(x) / float(NAV_CELLS_PER_TILE))
			var tile_y := floori(float(y) / float(NAV_CELLS_PER_TILE))
			var tile: int = get_tile(tile_x, tile_y)
			if not is_navigation_cell_passable(cell, p_gate_open, false, allow_water):
				grid.set_point_solid(cell, true)
			else:
				match tile:
					Tile.FOREST:
						grid.set_point_weight_scale(cell, 1.35)
					Tile.SAND:
						grid.set_point_weight_scale(cell, 1.15)
					Tile.FIELD:
						grid.set_point_weight_scale(cell, 1.08)
	_path_grids[cache_key] = grid
	return grid


## Оптимальный A* путь по клеткам (исключая старт, включая цель).
func find_path(
	from_cell: Vector2i, to_cell: Vector2i, p_gate_open: bool = true
) -> PackedVector2Array:
	return find_path_world(to_world(from_cell), to_world(to_cell), p_gate_open)


## A* по навигационным клеткам 16×16; вода/стены/здания заняты и непроходимы.
func find_path_world(
	from_world: Vector2,
	to_world: Vector2,
	p_gate_open: bool = true,
	allow_water: bool = false
) -> PackedVector2Array:
	var path := PackedVector2Array()
	var start := navigation_grid(from_world)
	if not is_navigation_cell_passable(start, p_gate_open, false, allow_water):
		start = _nearest_passable_navigation_cell(start, p_gate_open, allow_water)
		if start.x < 0:
			return path
	var goal := navigation_grid(to_world)
	if not is_navigation_cell_passable(goal, p_gate_open, false, allow_water):
		goal = _nearest_passable_navigation_cell(goal, p_gate_open, allow_water)
		if goal.x < 0:
			return path
	if goal == start:
		return path
	var cells := _path_grid(p_gate_open, allow_water).get_id_path(start, goal)
	for index in range(1, cells.size()):
		path.append(navigation_world(cells[index]))
	return path


func _nearest_passable_navigation_cell(
	cell: Vector2i, p_gate_open: bool, allow_water: bool = false
) -> Vector2i:
	var size := navigation_size()
	for radius in range(9):
		var best := Vector2i(-1, -1)
		var best_distance := INF
		for dy in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				if maxi(absi(dx), absi(dy)) != radius:
					continue
				var candidate := cell + Vector2i(dx, dy)
				if (
					candidate.x < 0
					or candidate.y < 0
					or candidate.x >= size.x
					or candidate.y >= size.y
					or not is_navigation_cell_passable(candidate, p_gate_open, false, allow_water)
				):
					continue
				var distance := float(dx * dx + dy * dy)
				if distance < best_distance:
					best = candidate
					best_distance = distance
		if best.x >= 0:
			return best
	return Vector2i(-1, -1)


## Ближайшая проходимая клетка к заданной (спираль до радиуса 3).
func _nearest_passable_cell(cell: Vector2i, p_gate_open: bool) -> Vector2i:
	for radius in 4:
		for dy in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				if maxi(absi(dx), absi(dy)) != radius:
					continue
				var candidate := Vector2i(cell.x + dx, cell.y + dy)
				if is_cell_passable(candidate, p_gate_open):
					return candidate
	return Vector2i(-1, -1)
