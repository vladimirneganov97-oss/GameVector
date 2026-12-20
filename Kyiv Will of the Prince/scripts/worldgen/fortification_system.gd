class_name FortificationSystem
extends RefCounted
## Геометрия укреплений, строительство углублённого gatehouse и улучшение стен.

enum MaterialTier { WOOD = 1, STONE = 2 }
const WOOD_LEVEL := MaterialTier.WOOD
const STONE_LEVEL := MaterialTier.STONE
const WALL_WOOD_HP := 320.0
const WALL_STONE_HP := 720.0
const TOWER_WOOD_HP := 520.0
const TOWER_STONE_HP := 1100.0
const GATE_WOOD_HP := 680.0
const GATE_STONE_HP := 1450.0
const WOOD_ARMOR := 0.0
const STONE_ARMOR := 18.0
# Один коэффициент масштаба для стен и ворот. При 2.5× стена занимает
# примерно 1.9 тайла, башня — 3.2 тайла, а ворота — 3.75 тайла.
const FORTIFICATION_SCALE := 2.5
const WALL_BASE_THICKNESS := WorldMap.TILE_SIZE * 0.75
const WALL_THICKNESS := WALL_BASE_THICKNESS * FORTIFICATION_SCALE
const ROUND_TOWER_DIAMETER_RATIO := 1.7
const ROUND_TOWER_RADIUS := WALL_THICKNESS * ROUND_TOWER_DIAMETER_RATIO * 0.5
const ROUND_TOWER_DIAMETER := ROUND_TOWER_RADIUS * 2.0
const SQUARE_TOWER_SIZE := ROUND_TOWER_DIAMETER
const GATE_SUPPORT_DIAMETER := WALL_THICKNESS
const GATE_BASE_WIDTH := WorldMap.TILE_SIZE * 2.16  # +20% ещё раз к ширине проёма ворот (итого ×1.44)
const GATE_WIDTH := GATE_BASE_WIDTH * FORTIFICATION_SCALE
const GATEHOUSE_DEPTH_CELLS := 1  # плоские ворота: проём равен толщине стены
const MIN_GATEHOUSE_SPAN := GATE_WIDTH + WALL_THICKNESS * 2.0
const GATE_CLEARANCE := WALL_THICKNESS * 0.25
const UPGRADE_COST := {"wood": 120, "stone": 80, "gold": 60}
const GATEHOUSE_COST := {"wood": 70, "stone": 20, "gold": 40}


static func initialize(map: WorldMap) -> void:
	map.fortification_level = MaterialTier.WOOD
	map.fortification_gatehouses.clear()
	map.wall_segments.clear()
	var vertices := map.castle_wall_vertices()
	if vertices.size() < 3 or map.gate_cells.size() < 2:
		push_error("FortificationSystem: castle perimeter or main gate is missing")
		return

	var gate_center := (map.to_world(map.gate_cells[0])
			+ map.to_world(map.gate_cells[1])) * 0.5
	var gate_edge := _nearest_edge(map, gate_center)
	var tangent := _edge_direction(map, gate_edge)
	var inner_center := (map.to_world(map.inner_gate_cells[0])
			+ map.to_world(map.inner_gate_cells[1])) * 0.5
	map.fortification_gatehouses.append({
		"edge_index": gate_edge,
		"outer_center": gate_center,
		"inner_center": inner_center,
		"tangent": tangent,
		"inward": _inward_normal(map, gate_edge),
		"width": GATE_WIDTH,
		"thickness": WALL_THICKNESS,
		"level": MaterialTier.WOOD,
		"material_tier": MaterialTier.WOOD,
		"hp": GATE_WOOD_HP,
		"max_hp": GATE_WOOD_HP,
		"armor": WOOD_ARMOR,
		"open": true,
		"generated": true,
		"outer_cells": map.gate_cells.duplicate(),
		"inner_cells": map.inner_gate_cells.duplicate(),
	})
	_add_gatehouse_support_towers(map, map.fortification_gatehouses.back())
	rebuild_wall_segments(map)
	map.refresh_navigation_obstacles()
	map.emit_signal("fortifications_changed")


static func rebuild_wall_segments(map: WorldMap) -> void:
	map.wall_segments.clear()
	var vertices := map.castle_wall_vertices()
	for edge_index in vertices.size():
		var start := _vertex_world(map, vertices[edge_index])
		var finish := _vertex_world(map, vertices[(edge_index + 1) % vertices.size()])
		var edge := finish - start
		var length := edge.length()
		if length <= 0.0:
			continue
		var direction := edge / length
		var gaps: Array[Vector2] = []
		for gatehouse: Dictionary in map.fortification_gatehouses:
			if int(gatehouse.get("edge_index", -1)) != edge_index:
				continue
			var center: Vector2 = gatehouse["outer_center"]
			var center_distance := clampf((center - start).dot(direction), 0.0, length)
			var half_width := float(gatehouse.get("width", GATE_WIDTH)) * 0.5 \
					+ GATE_CLEARANCE
			gaps.append(Vector2(maxf(0.0, center_distance - half_width),
					minf(length, center_distance + half_width)))
		gaps.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
		var tower_distances: Array[float] = []
		for tower: Dictionary in map.towers:
			if int(tower.get("edge_index", -1)) != edge_index \
					or bool(tower.get("gate_support", false)) \
					or not str(tower.get("kind", "")).begins_with("square"):
				continue
			var tower_position: Vector2 = tower.get("world_position", start)
			tower_distances.append(clampf((tower_position - start).dot(direction),
					0.0, length))
		tower_distances.sort()
		var cursor := 0.0
		for gap in gaps:
			if gap.x > cursor:
				_add_wall_range_with_towers(map, edge_index, start, direction,
						cursor, gap.x, tower_distances)
			cursor = maxf(cursor, gap.y)
		if cursor < length:
			_add_wall_range_with_towers(map, edge_index, start, direction,
					cursor, length, tower_distances)
	for gatehouse: Dictionary in map.fortification_gatehouses:
		_add_gatehouse_wall_segments(map, gatehouse)


static func _add_wall_range_with_towers(map: WorldMap, edge_index: int,
		edge_start: Vector2, direction: Vector2, range_start: float,
		range_end: float, tower_distances: Array[float]) -> void:
	var cursor := range_start
	for tower_distance in tower_distances:
		if tower_distance <= cursor + 0.01 or tower_distance >= range_end - 0.01:
			continue
		_add_wall_segment(map, edge_index, edge_start + direction * cursor,
				edge_start + direction * tower_distance, "perimeter")
		cursor = tower_distance
	if cursor < range_end:
		_add_wall_segment(map, edge_index, edge_start + direction * cursor,
				edge_start + direction * range_end, "perimeter")


static func upgrade_to_stone(map: WorldMap, resources: Dictionary) -> bool:
	if not can_upgrade_to_stone(map, resources):
		return false
	_spend(resources, UPGRADE_COST)
	_apply_stone_level(map)
	return true


static func can_upgrade_to_stone(map: WorldMap, resources: Dictionary) -> bool:
	return map.fortification_level < MaterialTier.STONE \
			and _can_afford(resources, UPGRADE_COST)


static func build_gatehouse(map: WorldMap, edge_index: int,
		resources: Dictionary) -> bool:
	var vertices := map.castle_wall_vertices()
	if edge_index < 0 or edge_index >= vertices.size() \
			or not _can_afford(resources, GATEHOUSE_COST):
		return false
	var start := _vertex_world(map, vertices[edge_index])
	var finish := _vertex_world(map, vertices[(edge_index + 1) % vertices.size()])
	var edge := finish - start
	var length := edge.length()
	if length < MIN_GATEHOUSE_SPAN:
		return false
	for existing: Dictionary in map.fortification_gatehouses:
		if int(existing.get("edge_index", -1)) == edge_index:
			return false

	var tangent := edge / length
	var inward := _inward_normal(map, edge_index)
	var center := (start + finish) * 0.5
	var inner_center := center + inward * GATEHOUSE_DEPTH_CELLS * WorldMap.TILE_SIZE
	if not _gatehouse_fits(map, center, inner_center, tangent, inward):
		return false
	var material_tier := tier_for_level(map.fortification_level)
	var gate_hp := GATE_STONE_HP if material_tier == MaterialTier.STONE \
			else GATE_WOOD_HP
	var gatehouse := {
		"edge_index": edge_index,
		"outer_center": center,
		"inner_center": inner_center,
		"tangent": tangent,
		"inward": inward,
		"width": GATE_WIDTH,
		"thickness": WALL_THICKNESS,
		"level": material_tier,
		"material_tier": material_tier,
		"hp": gate_hp,
		"max_hp": gate_hp,
		"armor": STONE_ARMOR if material_tier == MaterialTier.STONE else WOOD_ARMOR,
		"open": true,
		"generated": false,
		"outer_cells": [],
		"inner_cells": [],
	}
	var outer_cells := _opening_cells(map, center, tangent, GATE_WIDTH)
	var inner_cells := _opening_cells(map, inner_center, tangent, GATE_WIDTH)
	if outer_cells.is_empty() or inner_cells.is_empty():
		return false

	_spend(resources, GATEHOUSE_COST)
	gatehouse["outer_cells"] = outer_cells
	gatehouse["inner_cells"] = inner_cells
	map.fortification_gatehouses.append(gatehouse)
	_add_gatehouse_support_towers(map, gatehouse)
	_carve_gatehouse_tiles(map, gatehouse)
	rebuild_wall_segments(map)
	map.refresh_navigation_obstacles()
	map.emit_signal("fortifications_changed")
	return true


static func set_gates_open(map: WorldMap, open: bool) -> void:
	for gatehouse: Dictionary in map.fortification_gatehouses:
		gatehouse["open"] = open
	map.set_gate_open(open)
	map.emit_signal("fortifications_changed")


static func save_state(map: WorldMap) -> Dictionary:
	var additional_edges: Array[int] = []
	for gatehouse: Dictionary in map.fortification_gatehouses:
		if not bool(gatehouse.get("generated", false)):
			additional_edges.append(int(gatehouse["edge_index"]))
	return {
		"level": map.fortification_level,
		"additional_gatehouse_edges": additional_edges,
	}


static func restore_state(map: WorldMap, state: Dictionary) -> void:
	var free_resources := {"wood": 1000000, "stone": 1000000, "gold": 1000000}
	for edge_value in state.get("additional_gatehouse_edges", []):
		var edge_index := int(edge_value)
		if not build_gatehouse(map, edge_index, free_resources):
			push_error("FortificationSystem: failed to restore gatehouse on edge %d" \
					% edge_index)
	var saved_level := int(state.get("level", WOOD_LEVEL))
	if saved_level >= STONE_LEVEL and map.fortification_level < STONE_LEVEL:
		_apply_stone_level(map)


static func apply_damage(structure: Dictionary, damage: float) -> float:
	var armor := maxf(0.0, float(structure.get("armor", 0.0)))
	var applied := maxf(0.0, damage - armor)
	var hp := maxf(0.0, float(structure.get("hp", 0.0)) - applied)
	structure["hp"] = hp
	return hp


static func _add_wall_segment(map: WorldMap, edge_index: int,
		start: Vector2, finish: Vector2, kind: String = "gatehouse") -> void:
	var material_tier := tier_for_level(map.fortification_level)
	var hp := WALL_STONE_HP if material_tier == MaterialTier.STONE \
			else WALL_WOOD_HP
	map.wall_segments.append({
		"edge_index": edge_index,
		"kind": kind,
		"start": start,
		"finish": finish,
		"thickness": WALL_THICKNESS,
		"level": material_tier,
		"material_tier": material_tier,
		"hp": hp,
		"max_hp": hp,
		"armor": STONE_ARMOR if material_tier == MaterialTier.STONE else WOOD_ARMOR,
	})


static func _add_gatehouse_wall_segments(map: WorldMap,
		gatehouse: Dictionary) -> void:
	var edge_index := int(gatehouse["edge_index"])
	var outer: Vector2 = gatehouse["outer_center"]
	var inner: Vector2 = gatehouse["inner_center"]
	var tangent: Vector2 = gatehouse["tangent"]
	var half_gate := float(gatehouse["width"]) * 0.5
	var side_offset := half_gate + WALL_THICKNESS * 0.5
	var end_offset := side_offset
	_add_wall_segment(map, edge_index, outer - tangent * side_offset,
			inner - tangent * side_offset, "gatehouse_side")
	_add_wall_segment(map, edge_index, outer + tangent * side_offset,
			inner + tangent * side_offset, "gatehouse_side")
	_add_wall_segment(map, edge_index, inner - tangent * end_offset,
			inner - tangent * half_gate, "gatehouse_front")
	_add_wall_segment(map, edge_index, inner + tangent * half_gate,
			inner + tangent * end_offset, "gatehouse_front")


static func _add_gatehouse_support_towers(map: WorldMap,
		gatehouse: Dictionary) -> void:
	var material_tier := int(gatehouse.get("material_tier",
			tier_for_level(int(gatehouse.get("level", WOOD_LEVEL)))))
	var hp := TOWER_STONE_HP if material_tier == MaterialTier.STONE \
			else TOWER_WOOD_HP
	var edge_index := int(gatehouse["edge_index"])
	var existing_supports: Array[Dictionary] = []
	for tower: Dictionary in map.towers:
		if bool(tower.get("gate_support", false)) \
				and int(tower.get("edge_index", -1)) == edge_index:
			existing_supports.append(tower)
	if existing_supports.size() == 2:
		for tower in existing_supports:
			tower["level"] = material_tier
			tower["material_tier"] = material_tier
			tower["collision_radius"] = FortificationSystem.WALL_THICKNESS * 0.5
			_set_durability(tower, hp, STONE_ARMOR if material_tier \
					== MaterialTier.STONE else WOOD_ARMOR)
		return
	var tangent: Vector2 = gatehouse["tangent"]
	var side_offset := float(gatehouse["width"]) * 0.5 + WALL_THICKNESS * 0.5
	var center: Vector2 = gatehouse["outer_center"]  # на линии стены, вровень с ней
	for side: float in [-1.0, 1.0]:
		var position := center + tangent * side * side_offset
		map.towers.append({
			"cell": map.to_grid(position),
			"world_position": position,
			"kind": "square_wood",
			"gate_support": true,
			"collision_radius": WALL_THICKNESS * 0.5,
			"edge_index": edge_index,
			"size": "large",
			"level": material_tier,
			"material_tier": material_tier,
			"hp": hp,
			"max_hp": hp,
			"armor": STONE_ARMOR if material_tier == MaterialTier.STONE \
					else WOOD_ARMOR,
		})


static func _set_durability(structure: Dictionary, hp: float, armor: float) -> void:
	structure["hp"] = hp
	structure["max_hp"] = hp
	structure["armor"] = armor


static func _apply_stone_level(map: WorldMap) -> void:
	map.fortification_level = MaterialTier.STONE
	for segment: Dictionary in map.wall_segments:
		segment["level"] = MaterialTier.STONE
		segment["material_tier"] = MaterialTier.STONE
		_set_durability(segment, WALL_STONE_HP, STONE_ARMOR)
	for tower: Dictionary in map.towers:
		tower["level"] = MaterialTier.STONE
		tower["material_tier"] = MaterialTier.STONE
		_set_durability(tower, TOWER_STONE_HP, STONE_ARMOR)
	for gatehouse: Dictionary in map.fortification_gatehouses:
		gatehouse["level"] = MaterialTier.STONE
		gatehouse["material_tier"] = MaterialTier.STONE
		_set_durability(gatehouse, GATE_STONE_HP, STONE_ARMOR)
	map.refresh_navigation_obstacles()
	map.emit_signal("fortifications_changed")


static func tier_for_level(level: int) -> int:
	return MaterialTier.STONE if level >= MaterialTier.STONE else MaterialTier.WOOD


static func _can_afford(resources: Dictionary, cost: Dictionary) -> bool:
	for resource in cost:
		if not resources.has(resource) or int(resources[resource]) < int(cost[resource]):
			return false
	return true


static func _spend(resources: Dictionary, cost: Dictionary) -> void:
	for resource in cost:
		resources[resource] = int(resources[resource]) - int(cost[resource])


static func _vertex_world(map: WorldMap, vertex: Vector2i) -> Vector2:
	return Vector2(vertex) * WorldMap.TILE_SIZE + Vector2.ONE * WorldMap.TILE_SIZE * 0.5


static func _edge_direction(map: WorldMap, edge_index: int) -> Vector2:
	var vertices := map.castle_wall_vertices()
	var start := _vertex_world(map, vertices[edge_index])
	var finish := _vertex_world(map, vertices[(edge_index + 1) % vertices.size()])
	return (finish - start).normalized()


static func _nearest_edge(map: WorldMap, point: Vector2) -> int:
	var vertices := map.castle_wall_vertices()
	var closest_index := 0
	var closest_distance := INF
	for edge_index in vertices.size():
		var start := _vertex_world(map, vertices[edge_index])
		var finish := _vertex_world(map, vertices[(edge_index + 1) % vertices.size()])
		var edge := finish - start
		var ratio := clampf((point - start).dot(edge) / edge.length_squared(), 0.0, 1.0)
		var distance := point.distance_squared_to(start + edge * ratio)
		if distance < closest_distance:
			closest_distance = distance
			closest_index = edge_index
	return closest_index


static func _inward_normal(map: WorldMap, edge_index: int) -> Vector2:
	var vertices := map.castle_wall_vertices()
	var start := _vertex_world(map, vertices[edge_index])
	var finish := _vertex_world(map, vertices[(edge_index + 1) % vertices.size()])
	var direction := (finish - start).normalized()
	var normal := direction.rotated(PI * 0.5)
	var midpoint := (start + finish) * 0.5
	if not map.castle_contains_cell(map.to_grid(midpoint + normal * WorldMap.TILE_SIZE)):
		normal = -normal
	return normal


static func _gatehouse_fits(map: WorldMap, outer: Vector2, inner: Vector2,
		tangent: Vector2, inward: Vector2) -> bool:
	for step in range(GATEHOUSE_DEPTH_CELLS + 1):
		var ratio := float(step) / float(GATEHOUSE_DEPTH_CELLS)
		var center := outer.lerp(inner, ratio)
		for side: float in [-1.0, 0.0, 1.0]:
			var point: Vector2 = center \
					+ tangent * side * (GATE_WIDTH * 0.5 + WALL_THICKNESS * 0.5)
			var cell := map.to_grid(point)
			if not map.castle_contains_cell(cell):
				return false
			if step > 0 and step < GATEHOUSE_DEPTH_CELLS \
					and map.get_tile(cell.x, cell.y) in [
						WorldMap.Tile.BUILDING, WorldMap.Tile.KEEP,
						WorldMap.Tile.WATER, WorldMap.Tile.SHALLOW_WATER,
						WorldMap.Tile.DEEP_WATER, WorldMap.Tile.WALL]:
				return false
	return map.castle_contains_cell(map.to_grid(inner + inward * WorldMap.TILE_SIZE))


static func _opening_cells(map: WorldMap, center: Vector2, tangent: Vector2,
		width: float) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var seen: Dictionary = {}
	var samples := maxi(2, ceili(width / (WorldMap.TILE_SIZE * 0.4)))
	for sample_index in samples + 1:
		var ratio := float(sample_index) / float(samples) - 0.5
		var cell := map.to_grid(center + tangent * ratio * width)
		if not map.castle_contains_cell(cell) or seen.has(cell):
			continue
		seen[cell] = true
		cells.append(cell)
	return cells


static func _carve_gatehouse_tiles(map: WorldMap, gatehouse: Dictionary) -> void:
	var outer: Vector2 = gatehouse["outer_center"]
	var inner: Vector2 = gatehouse["inner_center"]
	var tangent: Vector2 = gatehouse["tangent"]
	var inward: Vector2 = gatehouse["inward"]
	var half_width := float(gatehouse["width"]) * 0.5
	var outer_cells: Array = gatehouse["outer_cells"]
	var inner_cells: Array = gatehouse["inner_cells"]
	for cell: Vector2i in outer_cells + inner_cells:
		map.set_tile(cell.x, cell.y, WorldMap.Tile.GATE)

	for side: float in [-1.0, 1.0]:
		var side_offset := half_width + WALL_THICKNESS * 0.5
		var start: Vector2 = outer + tangent * side_offset * side
		var finish: Vector2 = inner + tangent * side_offset * side
		_paint_line(map, start, finish, WorldMap.Tile.WALL, true)
	for lane: float in [-0.5, 0.5]:
		var lane_offset: Vector2 = tangent * lane * WorldMap.TILE_SIZE
		_paint_line(map, outer + inward * WorldMap.TILE_SIZE + lane_offset,
				inner - inward * WorldMap.TILE_SIZE + lane_offset,
				WorldMap.Tile.ROAD, false)
	var side_offset := half_width + WALL_THICKNESS * 0.5
	_paint_line(map, inner - tangent * side_offset,
			inner - tangent * half_width, WorldMap.Tile.WALL, true)
	_paint_line(map, inner + tangent * half_width,
			inner + tangent * side_offset, WorldMap.Tile.WALL, true)
	# Дорожные «полосы» не должны затирать клетки ворот (при малой глубине они пересекаются).
	for cell: Vector2i in outer_cells + inner_cells:
		map.set_tile(cell.x, cell.y, WorldMap.Tile.GATE)


static func _paint_line(map: WorldMap, start: Vector2, finish: Vector2,
		tile: int, skip_gate_cells: bool) -> void:
	var length := start.distance_to(finish)
	var steps := maxi(1, ceili(length / (WorldMap.TILE_SIZE * 0.35)))
	for step in steps + 1:
		var point: Vector2 = start.lerp(finish, float(step) / float(steps))
		var cell := map.to_grid(point)
		if not map.castle_contains_cell(cell):
			continue
		if skip_gate_cells and map.get_tile(cell.x, cell.y) == WorldMap.Tile.GATE:
			continue
		var current := map.get_tile(cell.x, cell.y)
		if current in [WorldMap.Tile.COURTYARD, WorldMap.Tile.ROAD,
				WorldMap.Tile.GATE, WorldMap.Tile.WALL]:
			if tile == WorldMap.Tile.WALL:
				map.wall_geometry_cells[cell] = true
			map.set_tile(cell.x, cell.y, tile)
