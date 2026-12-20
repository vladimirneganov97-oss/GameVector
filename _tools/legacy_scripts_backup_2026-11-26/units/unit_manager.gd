class_name UnitManager
extends Node2D
## ЕДИНЫЙ обработчик юнитов: один _process на всех, AI-тик 20 Гц,
## пространственная сетка вместо перебора всех пар, пул снарядов.
## На слабом ПК именно это держит FPS ровным при 150+ юнитах.

const AI_TICK := 1.0 / 20.0
const GRID_CELL := 512.0
const MELEE_REACH := 120.0
const GARRISON_RANGE_BONUS := 1.3
const MAX_PROJECTILES := 120
const ARROW_SPEED := 900.0

var layout: CastleLayout
var map_visuals: MapVisuals
var gate_controller: GateController
var supply_system
var main

var defenders: Array[BattleUnitLite] = []
var enemies: Array[BattleUnitLite] = []
var sections: Array[Dictionary] = []
var _grid: Dictionary = {}
var _ai_accum := 0.0
var _projectiles: Array[Dictionary] = []
var _projectile_pool: Array[Sprite2D] = []
var _tracers: Array[Dictionary] = []
var _hits: Array[Dictionary] = []
var _pending_spawns: Array[Dictionary] = []


func setup(p_layout: CastleLayout, p_visuals: MapVisuals, p_main) -> void:
	layout = p_layout
	map_visuals = p_visuals
	main = p_main
	y_sort_enabled = true
	sections = layout.build_sections()
	map_visuals.build_castle(sections)
	z_index = 1


func section_by_id(id: int) -> Dictionary:
	for section in sections:
		if int(section["id"]) == id:
			return section
	return {}


func nearest_section(world_pos: Vector2, kinds: Array = [&"wall", &"gate", &"tower"]) -> Dictionary:
	var best: Dictionary = {}
	var best_dist := INF
	for section in sections:
		if not kinds.has(section["kind"]):
			continue
		if bool(section.get("destroyed", false)):
			continue
		var dist: float = section["world_pos"].distance_squared_to(world_pos)
		if dist < best_dist:
			best_dist = dist
			best = section
	return best


## ---------- Спавн ----------

func _cap_reached() -> bool:
	var cap := GameSettings.unit_cap
	return cap > 0 and defenders.size() + enemies.size() >= cap


func spawn_defender(kind: StringName, world_pos: Vector2) -> BattleUnitLite:
	if _cap_reached():
		return null
	var unit := _make_unit(&"defender", kind, world_pos)
	defenders.append(unit)
	return unit


func spawn_enemy(kind: StringName, world_pos: Vector2) -> BattleUnitLite:
	if _cap_reached():
		_pending_spawns.append({"kind": kind, "pos": world_pos})
		return null
	return _make_unit(&"enemy", kind, world_pos)


func _make_unit(faction: StringName, kind: StringName, world_pos: Vector2) -> BattleUnitLite:
	var unit := BattleUnitLite.new()
	unit.configure(faction, kind, Balance.unit_stats(kind))
	unit.position = world_pos
	add_child(unit)
	return unit


func queue_enemy(kind: StringName, world_pos: Vector2) -> void:
	# Отложенный спавн: выйдет из очереди, когда лимит юнитов позволит.
	_pending_spawns.append({"kind": kind, "pos": world_pos})


func clear_all() -> void:
	for unit in defenders + enemies:
		if is_instance_valid(unit):
			unit.queue_free()
	defenders.clear()
	enemies.clear()
	_pending_spawns.clear()
	_projectiles.clear()
	for sprite in _projectile_pool:
		if is_instance_valid(sprite):
			sprite.queue_free()
	_projectile_pool.clear()


## ================================================================
## ЧАСТЬ 2: цикл, пространственная сетка, движение
## ================================================================

const UNIT_RADIUS := 30.0        # радиус юнита для расталкивания
const SCAN_TICKS := 4            # переприцеливание раз в 0.2 с (заметки: разд. 8)
const CHASE_LEASH := 1600.0      # привязь погони (заметки: разд. 6)
const AGGRO_MELEE := 900.0       # радиус агрессии ближнего боя
const AGGRO_RANGED := 1300.0     # радиус агрессии стрелков

var _ai_frame := 0


func _process(delta: float) -> void:
	_rebuild_grid()
	_tick_movement(delta)
	_ai_accum += delta
	while _ai_accum >= AI_TICK:
		_ai_accum -= AI_TICK
		_ai_frame += 1
		_run_ai()
	_update_projectiles(delta)
	queue_redraw()


## ---------- Пространственная сетка (spatial hash, разд. 3 заметок) ----------

func _rebuild_grid() -> void:
	_grid.clear()
	for unit in defenders:
		if unit.alive:
			_grid_insert(_grid, unit)
	for unit in enemies:
		if unit.alive:
			_grid_insert(_grid, unit)


func _grid_insert(grid: Dictionary, unit: BattleUnitLite) -> void:
	var key := Vector2i(floori(unit.position.x / GRID_CELL), floori(unit.position.y / GRID_CELL))
	if grid.has(key):
		grid[key].append(unit)
	else:
		grid[key] = [unit]


## Все юниты в ячейке и 8 соседних.
func _neighbors(pos: Vector2) -> Array:
	var cx := floori(pos.x / GRID_CELL)
	var cy := floori(pos.y / GRID_CELL)
	var result: Array = []
	for ox in range(-1, 2):
		for oy in range(-1, 2):
			var bucket: Array = _grid.get(Vector2i(cx + ox, cy + oy), [])
			result.append_array(bucket)
	return result


## ---------- Движение ----------

func _tick_movement(dt: float) -> void:
	for unit in defenders:
		_move_unit(unit, dt)
	for unit in enemies:
		_move_unit(unit, dt)
	_decay_corpses()


func _move_unit(unit: BattleUnitLite, dt: float) -> void:
	if not unit.alive or unit.state == BattleUnitLite.State.GARRISONED:
		return
	if unit.hit_flash > 0.0:
		unit.hit_flash -= dt

	var goal := Vector2.ZERO
	var moving := false
	if unit.has_move_order:
		goal = unit.move_target
		moving = true
	elif unit.target != null and is_instance_valid(unit.target) and unit.target.alive:
		# Преследование цели: к слоту атаки или к самой цели.
		goal = unit.attack_slot if unit.attack_slot != Vector2.ZERO else unit.target.position
		moving = true

	if moving:
		var to_goal := goal - unit.position
		var dist := to_goal.length()
		if unit.has_move_order and dist < 8.0:
			unit.has_move_order = false
			unit.state = BattleUnitLite.State.IDLE
			return
		var speed := float(unit.stats.get("speed", 40.0))
		var step := minf(speed * dt, dist)
		if dist > 0.01:
			unit.position += to_goal / dist * step
		_push_apart(unit)
		unit.state = BattleUnitLite.State.MOVING


## Локальное избегание: простое расталкивание (заметки по путям, разд. 9).
func _push_apart(unit: BattleUnitLite) -> void:
	for other in _neighbors(unit.position):
		if other == unit or not other.alive:
			continue
		if other.state == BattleUnitLite.State.GARRISONED:
			continue
		var diff := unit.position - other.position
		var d := diff.length()
		if d < UNIT_RADIUS and d > 0.01:
			unit.position += diff * ((UNIT_RADIUS - d) / d) * 0.3


## ---------- Тик ИИ (20 Гц) ----------

func _run_ai() -> void:
	_flush_pending_spawns()
	for unit in defenders:
		if unit.alive:
			_think_defender(unit)
	if main.current_phase == &"battle":
		for unit in enemies:
			if unit.alive:
				_think_enemy(unit)


## Отложенные враги выходят из очереди, когда лимит юнитов позволяет.
func _flush_pending_spawns() -> void:
	if _pending_spawns.is_empty():
		return
	var still: Array[Dictionary] = []
	for item in _pending_spawns:
		if _cap_reached():
			still.append(item)
		else:
			_make_unit(&"enemy", item["kind"], item["pos"])
	_pending_spawns = still


## Мёртвых убираем из списков и сцены (трупов-объектов не держим).
func _decay_corpses() -> void:
	for i in range(defenders.size() - 1, -1, -1):
		var unit := defenders[i]
		if not is_instance_valid(unit) or not unit.alive:
			if is_instance_valid(unit):
				unit.queue_free()
			defenders.remove_at(i)
	for i in range(enemies.size() - 1, -1, -1):
		var unit := enemies[i]
		if not is_instance_valid(unit) or not unit.alive:
			if is_instance_valid(unit):
				unit.queue_free()
			enemies.remove_at(i)
