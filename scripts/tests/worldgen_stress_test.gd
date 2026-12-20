extends SceneTree
## Массовая проверка генерации карты без запуска игры.
## Запуск (из папки с Godot, путь к проекту свой):
##   godot --headless --path "D:\Kiev calls of the King\Kyiv Will of the Prince" ^
##         --script res://scripts/tests/worldgen_stress_test.gd -- 40 1
## Параметры после «--»: сколько сидов на каждый размер карты (по умолчанию 30)
## и стартовый сид (по умолчанию 1). Код возврата 0 — проблем нет, 1 — есть сбои.

const SIZES := [Vector2i(128, 92), Vector2i(144, 102), Vector2i(192, 132)]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var per_size := int(args[0]) if args.size() > 0 else 30
	var start_seed := int(args[1]) if args.size() > 1 else 1
	var started := Time.get_ticks_msec()
	var total := 0
	var failures: Array[String] = []
	var counters := {
		"stage_failed": 0, "no_gates": 0, "no_towers": 0, "no_buildings": 0,
		"water_near_walls": 0, "gate_tiles_broken": 0, "square_towers": 0,
	}
	var shapes := {}
	for size: Vector2i in SIZES:
		for index in per_size:
			var seed_value := start_seed + index * 7919 + size.x
			total += 1
			var map := WorldMap.new()
			map.begin_generation(size.x, size.y, seed_value)
			var finished := true
			for stage in 7:
				if not map.generate_stage(stage):
					counters["stage_failed"] += 1
					failures.append("сид %d, %dx%d, форма %s: этап %d вернул false" % [
							seed_value, size.x, size.y, map.castle_shape, stage])
					finished = false
					break
			if not finished:
				continue
			shapes[map.castle_shape] = int(shapes.get(map.castle_shape, 0)) + 1
			if map.gate_cells.size() != 2:
				counters["no_gates"] += 1
				failures.append("сид %d: нет ворот (%s)" % [seed_value, map.castle_shape])
			var gate_ok := true
			for gate_cell in map.gate_cells + map.inner_gate_cells:
				if map.get_tile(gate_cell.x, gate_cell.y) != WorldMap.Tile.GATE:
					gate_ok = false
			if not gate_ok:
				counters["gate_tiles_broken"] += 1
				failures.append("сид %d: клетки ворот затёрты (%s)" % [seed_value, map.castle_shape])
			for tower: Dictionary in map.towers:
				if str(tower.get("kind", "")) == "square_wood" and not bool(tower.get("gate_support", false)):
					counters["square_towers"] += 1
			if map.towers.is_empty():
				counters["no_towers"] += 1
				failures.append("сид %d: нет башен (%s)" % [seed_value, map.castle_shape])
			if map.buildings.is_empty():
				counters["no_buildings"] += 1
			var wet := 0
			for key in map.castle_wall_buffer_cells():
				var cell: Vector2i = key
				if cell.x >= 0 and cell.y >= 0 and cell.x < map.columns and cell.y < map.rows \
						and WorldMap.is_water_tile(map.get_tile(cell.x, cell.y)):
					wet += 1
			if wet > 0:
				counters["water_near_walls"] += 1
				failures.append("сид %d: %d клеток воды у стен (%s)" % [seed_value, wet, map.castle_shape])
	print("=== Проверка генерации: %d карт за %.1f с ===" % [total, (Time.get_ticks_msec() - started) / 1000.0])
	print("Формы замков: ", shapes)
	print("Счётчики: ", counters)
	for line in failures.slice(0, 40):
		print("  - ", line)
	if failures.size() > 40:
		print("  … и ещё %d" % (failures.size() - 40))
	print("ИТОГ: ", "ВСЁ В ПОРЯДКЕ" if failures.is_empty() else "ЕСТЬ ПРОБЛЕМЫ (%d)" % failures.size())
	quit(0 if failures.is_empty() else 1)
