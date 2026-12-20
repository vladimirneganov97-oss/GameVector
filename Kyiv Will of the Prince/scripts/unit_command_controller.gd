class_name UnitCommandController
extends Node2D

signal reserve_changed(kind: StringName, remaining: int)
signal selection_changed
signal gate_selection_changed
signal command_state_changed

var game
var reserve_units: Dictionary = {
	&"swordsman": 50,
	&"archer": 50,
}
const DEPLOYMENT_SPACING := 22.0
var selected_reserve_kind: StringName = &""
var selected_units: Array[BattleUnit] = []
var selected_formation: StringName = &"rectangle"
var selected_gate_index := -1
var right_button_held := false
var right_dragging := false
var drag_start := Vector2.ZERO
var last_left_click_kind: StringName = &""
var last_left_click_time := -1.0
var last_right_click_time := -1.0
var suppress_next_right_order := false


func setup(game_node: Node) -> void:
	game = game_node
	set_process_unhandled_input(false)


func reset_deployment_reserve() -> void:
	var battle_scale := SettingsManager.get_battle_scale_multiplier()
	reserve_units = {
		&"swordsman": roundi(50.0 * battle_scale),
		&"archer": roundi(50.0 * battle_scale),
	}
	selected_reserve_kind = &""


func place_selected_unit(position: Vector2) -> void:
	if selected_reserve_kind.is_empty():
		return
	var reserve_kind := selected_reserve_kind
	var count := get_reserve_count(reserve_kind)
	if count <= 0:
		return
	var positions := _find_deployment_square(position, count)
	if positions.is_empty():
		game.status_label.text = "Не найдено свободного места для всего отряда квадратом."
		return
	var kind_map := {
		&"militia": &"shield",
		&"swordsman": &"light_sword",
		&"spearman": &"pikeman",
		&"archer": &"archer",
		&"crossbowman": &"crossbow",
		&"light_cavalry": &"light_cavalry",
		&"heavy_cavalry": &"heavy_cavalry"
	}
	for unit_position in positions:
		game.spawn_unit(kind_map[reserve_kind], &"defender", unit_position)
	reserve_units[reserve_kind] = 0
	selected_reserve_kind = &""
	reserve_changed.emit(reserve_kind, 0)
	game.status_label.text = "%s ×%d размещены квадратом." % [
		unit_name(reserve_kind), count
	]
	game.update_ui()


func _find_deployment_square(target_position: Vector2, count: int) -> Array[Vector2]:
	var map: WorldMap = game.world_map
	var candidate_centers: Array[Vector2] = []
	var bounds := map.castle_cell_bounds()
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			var cell := Vector2i(x, y)
			if not map.castle_contains_cell(cell):
				continue
			var tile: int = map.get_tile(x, y)
			if tile in [WorldMap.Tile.COURTYARD, WorldMap.Tile.ROAD]:
				candidate_centers.append(map.to_world(cell))
	candidate_centers.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		return a.distance_squared_to(target_position) < b.distance_squared_to(target_position))

	var occupied_positions: Array[Vector2] = []
	for unit in game.get_tree().get_nodes_in_group("battle_units"):
		if unit is BattleUnit and unit.faction == &"defender":
			occupied_positions.append(unit.global_position)
	for center in candidate_centers:
		var positions := _square_positions(center, count)
		if _is_clear_deployment_square(positions, occupied_positions):
			return positions
	return []


func _square_positions(center: Vector2, count: int) -> Array[Vector2]:
	var positions: Array[Vector2] = []
	var side := ceili(sqrt(float(count)))
	var half_span := float(side - 1) * DEPLOYMENT_SPACING * 0.5
	for index in count:
		var column := index % side
		var row := index / side
		positions.append(center + Vector2(
				float(column) * DEPLOYMENT_SPACING - half_span,
				float(row) * DEPLOYMENT_SPACING - half_span))
	return positions


func _is_clear_deployment_square(positions: Array[Vector2],
		occupied_positions: Array[Vector2]) -> bool:
	for position in positions:
		var cell: Vector2i = game.world_map.to_grid(position)
		if not game.world_map.castle_contains_cell(cell):
			return false
		var tile: int = game.world_map.get_tile(cell.x, cell.y)
		if tile not in [WorldMap.Tile.COURTYARD, WorldMap.Tile.ROAD]:
			return false
		for occupied in occupied_positions:
			if position.distance_squared_to(occupied) < 324.0:
				return false
	return true


func handle_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_handle_left_click(game.get_global_mouse_position())
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				var now := Time.get_ticks_msec() * 0.001
				if not selected_units.is_empty() \
						and now - last_right_click_time <= 0.4:
					suppress_next_right_order = true
					if game.hud != null:
						game.hud.set_selected_squad_active(false)
				last_right_click_time = now
				right_button_held = true
				right_dragging = false
				drag_start = game.get_global_mouse_position()
			else:
				right_button_held = false
				if right_dragging:
					_complete_box_selection(game.get_global_mouse_position())
				elif suppress_next_right_order:
					suppress_next_right_order = false
				elif not selected_units.is_empty():
					_issue_move_order(game.get_global_mouse_position())
				right_dragging = false
	elif event is InputEventMouseMotion and right_button_held:
		if drag_start.distance_to(game.get_global_mouse_position()) >= 12.0:
			right_dragging = true
		queue_redraw()


func _process(_delta: float) -> void:
	_purge_dead()
	if right_button_held:
		queue_redraw()


## Убираем из выделения уничтоженных юнитов — иначе краш
## "assignment on a base object of type 'previously freed'".
func _purge_dead() -> void:
	for i in range(selected_units.size() - 1, -1, -1):
		if not is_instance_valid(selected_units[i]):
			selected_units.remove_at(i)


func _draw() -> void:
	if not right_button_held or not right_dragging:
		return
	var current_position: Vector2 = game.get_global_mouse_position()
	var rect := Rect2(drag_start, current_position - drag_start).abs()
	draw_rect(rect, Color(1.0, 0.82, 0.25, 0.12), true)
	draw_rect(rect, Color(1.0, 0.82, 0.25), false, 2.0)


func select_reserve_unit(kind: StringName) -> void:
	selected_reserve_kind = kind
	game.status_label.text = "Разместите отряд в замке: " + unit_name(kind) + " (ЛКМ)"


func get_reserve_count(kind: StringName) -> int:
	return int(reserve_units.get(kind, 0))


func _handle_left_click(position: Vector2) -> void:
	if not selected_reserve_kind.is_empty():
		place_selected_unit(position)
		return
	var clicked_unit: BattleUnit
	var nearest_distance := INF
	for unit in game.get_tree().get_nodes_in_group("battle_units"):
		if unit is BattleUnit and unit.faction == &"defender":
			var distance: float = unit.global_position.distance_to(position)
			if distance < 24.0 and distance < nearest_distance:
				clicked_unit = unit
				nearest_distance = distance
	if clicked_unit == null:
		_clear_selection()
		return

	var now := Time.get_ticks_msec() * 0.001
	if last_left_click_kind == clicked_unit.unit_kind and now - last_left_click_time < 0.45:
		_select_all_of_kind(clicked_unit.unit_kind)
	else:
		_clear_selection()
		clicked_unit.set_selected(true)
		selected_units.append(clicked_unit)
	_update_selection_hud()
	last_left_click_kind = clicked_unit.unit_kind
	last_left_click_time = now
	game.status_label.text = "Выбрано: %d" % selected_units.size()


func unit_name(kind: StringName) -> String:
	match kind:
		&"militia": return "пехота со щитом"
		&"swordsman": return "мечники со щитами"
		&"spearman": return "копейщики"
		&"archer": return "лучники"
		&"crossbowman": return "арбалетчики"
		&"light_cavalry": return "лёгкая конница"
		&"heavy_cavalry": return "тяжёлая конница"
	return str(kind)


func _clear_selection() -> void:
	for unit in selected_units:
		if is_instance_valid(unit):
			unit.set_selected(false)
	selected_units.clear()
	selected_gate_index = -1
	suppress_next_right_order = false
	_update_selection_hud()


func select_gatehouse(index: int) -> void:
	if game == null or game.world_map == null \
			or index < 0 or index >= game.world_map.fortification_gatehouses.size():
		return
	_clear_selection()
	selected_gate_index = index
	gate_selection_changed.emit()


func _select_all_of_kind(kind: StringName) -> void:
	_clear_selection()
	for unit in game.get_tree().get_nodes_in_group("battle_units"):
		if unit is BattleUnit and unit.faction == &"defender" and unit.unit_kind == kind:
			unit.set_selected(true)
			selected_units.append(unit)
	game.status_label.text = "Выбраны все юниты типа: %d" % selected_units.size()
	_update_selection_hud()


func _complete_box_selection(end_position: Vector2) -> void:
	var rect := Rect2(drag_start, end_position - drag_start).abs()
	_clear_selection()
	for unit in game.get_tree().get_nodes_in_group("battle_units"):
		if unit is BattleUnit and unit.faction == &"defender" and rect.has_point(unit.global_position):
			unit.set_selected(true)
			selected_units.append(unit)
	game.status_label.text = "Выбрано рамкой: %d" % selected_units.size()
	_update_selection_hud()


func _update_selection_hud() -> void:
	selection_changed.emit()


func _issue_move_order(destination: Vector2) -> void:
	_purge_dead()
	if selected_units.is_empty():
		return
	var offsets := _formation_offsets(selected_units.size(), selected_formation)
	for index in selected_units.size():
		var unit := selected_units[index]
		unit.move_destination = destination + offsets[index]
		unit.move_destination_active = true
		unit.garrison_point = Vector2.ZERO
		if unit.order_mode in [&"stop", &"garrison", &"stand_range"]:
			unit.order_mode = &"search"
	game.status_label.text = "Отряд движется строем: " + str(selected_formation)


func _formation_offsets(count: int, formation: StringName) -> Array[Vector2]:
	var offsets: Array[Vector2] = []
	if count <= 0:
		return offsets
	match formation:
		&"rectangle":
			var columns := ceili(sqrt(count))
			for i in count:
				offsets.append(Vector2(float(i % columns) * 18.0 - columns * 9.0, float(i / columns) * 18.0))
		&"square":
			var side := ceili(sqrt(count))
			for i in count:
				offsets.append(Vector2(float(i % side) * 18.0 - side * 9.0, float(i / side) * 18.0 - side * 9.0))
		&"circle", &"hollow_circle":
			var radius := 72.0 if formation == &"circle" else 112.0
			for i in count:
				var angle := TAU * i / float(count)
				offsets.append(Vector2(cos(angle), sin(angle)) * radius)
		&"diamond":
			var side := ceili(sqrt(count))
			for i in count:
				var x := i % side
				var y := i / side
				offsets.append(Vector2(float(x - y) * 12.0, float(x + y - side) * 12.0))
		&"triangle":
			var row := 0
			var position_in_row := 0
			for i in count:
				if position_in_row >= row + 1:
					row += 1
					position_in_row = 0
				offsets.append(Vector2(float(position_in_row - row) * 18.0, float(row) * 18.0))
				position_in_row += 1
		&"shields":
			for i in count:
				offsets.append(Vector2(float(i % 10) * 14.0 - 63.0, float(i / 10) * 18.0))
		&"line":
			# Растянутся: одна шеренга с шагом 26px.
			var spacing := 26.0
			var half := float(count - 1) * spacing * 0.5
			for i in count:
				offsets.append(Vector2(float(i) * spacing - half, 0.0))
		_:
			for i in count:
				offsets.append(Vector2(float(i % 8) * 16.0 - 56.0, float(i / 8) * 16.0))
	return offsets


func set_formation(formation: StringName) -> void:
	_purge_dead()
	selected_formation = formation
	for unit in selected_units:
		if is_instance_valid(unit):
			unit.set_shields_raised(formation == &"shields")
	game.status_label.text = "Строй: " + str(formation)
	command_state_changed.emit()


func _selection_centroid() -> Vector2:
	var centroid := Vector2.ZERO
	var count := 0
	for unit in selected_units:
		if is_instance_valid(unit):
			centroid += unit.global_position
			count += 1
	return centroid / float(count) if count > 0 else Vector2.ZERO


func _require_selection() -> bool:
	_purge_dead()
	if selected_units.is_empty():
		game.status_label.text = "Сначала выделите отряд"
		return false
	return true


func set_order(order: StringName) -> void:
	_purge_dead()
	for unit in selected_units:
		if is_instance_valid(unit):
			unit.order_mode = order
			unit.move_destination_active = false
			if order != &"garrison":
				unit.garrison_point = Vector2.ZERO
				unit.wall_entry_point = Vector2.ZERO
				unit.wall_approach_point = Vector2.ZERO
			if order in [&"search", &"stand_range", &"stop", &"garrison"]:
				unit.set_shields_raised(false)
	game.status_label.text = "Приказ: " + str(order)
	command_state_changed.emit()


## ---------- Команды войск (кнопки HUD) ----------

## «Защищать позиции»: стоят на месте, бьют только то, что подошло.
func command_hold_position() -> void:
	if not _require_selection():
		return
	set_order(&"hold")
	game.hud.add_warning("🛡 Позиция держится — ждём врага")


## «Поиск и уничтожение»: сами находят и атакуют ближайшего врага.
func command_search_destroy() -> void:
	if not _require_selection():
		return
	set_order(&"search")
	game.hud.add_warning("⚔ Поиск и уничтожение")


## «Стать на расстоянии»: стрелки держат дистанцию, отходят от напора.
func command_stand_range() -> void:
	if not _require_selection():
		return
	set_order(&"stand_range")
	game.hud.add_warning("🏹 Держим дистанцию")


## «Встать в плотный строй»: квадрат в центре выделения.
func command_form_tight() -> void:
	if not _require_selection():
		return
	selected_formation = &"square"
	for unit in selected_units:
		if is_instance_valid(unit):
			unit.set_shields_raised(false)
			unit.garrison_point = Vector2.ZERO
			unit.order_mode = &"hold"
	_issue_move_order(_selection_centroid())
	game.hud.add_warning("🧱 Плотный строй — квадрат!")
	command_state_changed.emit()


## «Растянуться»: сразу строит линию вокруг центра отряда (ПКМ — перенести линию).
func command_spread_line() -> void:
	if not _require_selection():
		return
	selected_formation = &"line"
	for unit in selected_units:
		if is_instance_valid(unit):
			unit.set_shields_raised(false)
			unit.garrison_point = Vector2.ZERO
			unit.order_mode = &"hold"
	_issue_move_order(_selection_centroid())
	game.status_label.text = "Строй: линия (ПКМ по карте — перенести)"
	game.hud.add_warning("↔ Отряд растянут в линию!")
	command_state_changed.emit()


## «На стены»: поднимаются по башням и расходятся по периметру стен.
func command_garrison_walls() -> void:
	if not _require_selection():
		return
	var points: Array[Vector2] = game.wall_garrison_points(selected_units.size())
	if points.is_empty():
		game.status_label.text = "Стены недоступны"
		return
	for index in selected_units.size():
		var unit := selected_units[index]
		if is_instance_valid(unit):
			unit.move_destination_active = false
			unit.set_shields_raised(false)
			unit.wall_descent_pending = false
			unit.wall_entry_point = Vector2.ZERO
			unit.wall_approach_point = Vector2.ZERO
			unit.garrison_point = points[index % points.size()]
			unit.order_mode = &"garrison"
	game.status_label.text = "Гарнизон: на стены! (%d)" % selected_units.size()
	game.hud.add_warning("🏰 Гарнизон на стены — по башням на периметр!")
	command_state_changed.emit()


## «Сойти со стен»: спускаются к двору и снова в свободный поиск.
func command_dismount_walls() -> void:
	if not _require_selection():
		return
	var center: Vector2 = game.castle_center()
	for unit in selected_units:
		if is_instance_valid(unit):
			unit.garrison_point = Vector2.ZERO
			unit.wall_entry_point = Vector2.ZERO
			unit.wall_approach_point = Vector2.ZERO
			unit.set_shields_raised(false)
			if unit.order_mode == &"garrison" or unit.order_mode == &"stop":
				unit.order_mode = &"search"
			var to_center: Vector2 = (center - unit.global_position).normalized()
			if to_center == Vector2.ZERO:
				to_center = Vector2.DOWN
			unit.move_destination = unit.global_position + to_center * 56.0
			unit.move_destination_active = true
	game.status_label.text = "Гарнизон сошёл со стен"
	game.hud.add_warning("⬇ Спуск со стен к двору")
	command_state_changed.emit()


## «Ворота»: закрыть/открыть створы.
func command_toggle_gate() -> void:
	game.toggle_gate()
	gate_selection_changed.emit()
	command_state_changed.emit()


## «Стена копий»: копейщики/щитоносцы встают плотным фронтом со щитами.
func command_pike_wall() -> void:
	if not _require_selection():
		return
	set_formation(&"shields")
	for unit in selected_units:
		if is_instance_valid(unit):
			unit.garrison_point = Vector2.ZERO
			unit.order_mode = &"hold"
			unit.set_shields_raised(true)
	_issue_move_order(_selection_centroid())
	game.status_label.text = "Строй: стена копий и щитов"
	game.hud.add_warning("🛡 Стена копий и щитов!")
	command_state_changed.emit()


## «Рассыпаться»: распустить строй и перейти в свободный поиск.
func command_break_ranks() -> void:
	if not _require_selection():
		return
	selected_formation = &"line"
	for unit in selected_units:
		if is_instance_valid(unit):
			unit.move_destination_active = false
			unit.set_shields_raised(false)
			unit.garrison_point = Vector2.ZERO
			unit.wall_entry_point = Vector2.ZERO
			unit.wall_approach_point = Vector2.ZERO
			unit.order_mode = &"search"
	game.status_label.text = "Отряд рассыпался в свободный поиск"
	game.hud.add_warning("💨 Ряды рассыпаны")
	command_state_changed.emit()


## «Огонь»: переключить разрешение на стрельбу по усмотрению.
func command_toggle_fire() -> void:
	if not _require_selection():
		return
	var any_firing := false
	for unit in selected_units:
		if is_instance_valid(unit) and unit.fire_at_will:
			any_firing = true
			break
	var new_state := not any_firing
	for unit in selected_units:
		if is_instance_valid(unit):
			unit.fire_at_will = new_state
	var msg := "🏹 Огонь по усмотрению разрешён" if new_state else "🚫 Приказ: не стрелять!"
	game.status_label.text = msg
	game.hud.add_warning(msg)
	command_state_changed.emit()


## «Стоп»: мгновенно остановить отряд и отменить движение.
func command_halt() -> void:
	if not _require_selection():
		return
	for unit in selected_units:
		if is_instance_valid(unit):
			unit.move_destination_active = false
			unit.garrison_point = Vector2.ZERO
			unit.wall_entry_point = Vector2.ZERO
			unit.wall_approach_point = Vector2.ZERO
			unit.set_shields_raised(false)
			unit.order_mode = &"stop"
	game.status_label.text = "Отряд остановлен"
	game.hud.add_warning("✋ Стоп!")
	command_state_changed.emit()


## «Разделить»: оставить выделенной ровно половину текущего отряда.
func command_split_selection() -> void:
	if not _require_selection():
		return
	if selected_units.size() <= 1:
		game.status_label.text = "Для разделения нужно выбрать минимум 2 юнита"
		return
	var keep_count := ceili(float(selected_units.size()) * 0.5)
	for i in range(selected_units.size() - 1, keep_count - 1, -1):
		var unit := selected_units[i]
		if is_instance_valid(unit):
			unit.set_selected(false)
		selected_units.remove_at(i)
	game.status_label.text = "Отряд разделён: выбрано %d" % selected_units.size()
	game.hud.add_warning("✂ Отряд разделён: выбрано %d" % selected_units.size())
	_update_selection_hud()
