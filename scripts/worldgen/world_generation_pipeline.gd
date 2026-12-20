extends RefCounted

## Названия этапов генерации для логов (индекс = номер стадии).
const STAGE_TITLES := {
	0: "рельеф",
	1: "река",
	2: "замок",
	3: "леса",
	4: "дороги",
	5: "декор",
	6: "валидация",
}

static func begin_generation(map: WorldMap, columns: int, rows: int, seed: int) -> void:
	map.generation_revision += 1
	map.columns = columns
	map.rows = rows
	map.seed_value = seed if seed != 0 else randi()
	map._invalidate_navigation()
	map.navigation_status_overrides.clear()
	map.castle_position = Vector2i(columns / 2, rows / 2)
	map._castle_vertices.clear()
	map._castle_contains_cache.clear()
	map.props.clear()
	map.gate_cells.clear()
	map.gate_open = true
	map.inner_gate_cells.clear()
	map.buildings.clear()
	map.towers.clear()
	map.rivers.clear()
	map.lakes.clear()
	map.river_depths.clear()
	map.river_cells.clear()
	map.highland_cells.clear()
	map.cities.clear()
	map.validation_log.clear()
	map.elevation.clear()
	map.moisture.clear()
	map.reserved_rects.clear()
	map.fortification_level = 0
	map.fortification_gatehouses.clear()
	map.wall_segments.clear()
	map.wall_geometry_cells.clear()
	map.castle_road_cells.clear()
	map.castle_residential_road_cells.clear()
	map._castle_wall_buffer.clear()
	map._generation_random.seed = map.seed_value
	map._generation_stage_completed = -1
	map._configure_castle_shape(map._generation_random)
	GameLogger.info("Генерация карты начата", "worldgen", {
		"seed": map.seed_value,
		"размер": "%dx%d" % [columns, rows],
	})
	var terrain_script := _load_generator("terrain_generator.gd")
	var river_script := _load_generator("river_generator.gd")
	var castle_script := _load_generator("castle_generator.gd")
	map._generation_uses_subsystems = (
		terrain_script != null and river_script != null and castle_script != null
	)


static func generate_stage(map: WorldMap, stage: int) -> bool:
	var stage_started_ms := Time.get_ticks_msec()
	if stage != map._generation_stage_completed + 1 or stage < 0 or stage > 6:
		push_error("WorldMap: generation stage %d is out of order." % stage)
		GameLogger.error("Этап генерации нарушает порядок", "worldgen",
				{"этап": stage, "ожидался": map._generation_stage_completed + 1})
		return false
	if not map._generation_uses_subsystems:
		if stage == 0:
			map._legacy_generate(map._generation_random)
		GameLogger.perf("Генерация завершена (легаси)", "worldgen",
				{"ms": Time.get_ticks_msec() - stage_started_ms})
		map._generation_stage_completed = stage
		return true
	match stage:
		0:
			var terrain_script := _load_generator("terrain_generator.gd")
			var terrain = terrain_script.new()
			terrain.generate(map, map._generation_random)
			map._clear_water_near_castle()
		1:
			var river_script := _load_generator("river_generator.gd")
			var river_generator = river_script.new()
			river_generator.generate(map, map._generation_random)
		2:
			var castle_script := _load_generator("castle_generator.gd")
			var castle_generator = castle_script.new()
			castle_generator.generate(map, map._generation_random)
			if map.gate_cells.size() != 2 or map.inner_gate_cells.size() != 2:
				# Без ворот следующие этапы работать не могут — честно сообщаем об ошибке,
				# чтобы вызывающий код (экран загрузки) взял другой сид.
				push_error("WorldMap: замок «%s» (сид %d) построен без ворот." % [map.castle_shape, map.seed_value])
				GameLogger.error("Замок построен без ворот", "worldgen",
						{"форма": map.castle_shape, "сид": map.seed_value})
				return false
		3:
			var forest_script := _load_generator("forest_generator.gd")
			if forest_script != null:
				var forest_generator = forest_script.new()
				forest_generator.generate(map, map._generation_random)
		4:
			var road_script := _load_generator("road_generator.gd")
			if road_script != null:
				var road_generator = road_script.new()
				road_generator.generate(map, map._generation_random)
		5:
			var decoration_script := _load_generator("decoration_generator.gd")
			if decoration_script != null:
				var decoration_generator = decoration_script.new()
				decoration_generator.generate(map, map._generation_random)
			else:
				map._legacy_props(map._generation_random)
		6:
			var validator_script := _load_generator("map_validator.gd")
			if validator_script != null:
				var validator = validator_script.new()
				validator.generate(map, map._generation_random)
	GameLogger.perf("Этап генерации: %s" % STAGE_TITLES.get(stage, str(stage)), "worldgen",
			{"этап": stage, "ms": Time.get_ticks_msec() - stage_started_ms})
	if stage == 6:
		_log_generation_summary(map)
	map._generation_stage_completed = stage
	return true


static func _log_generation_summary(map: WorldMap) -> void:
	GameLogger.perf("Генерация карты завершена", "worldgen", {
		"buildings": map.buildings.size(),
		"towers": map.towers.size(),
		"gates": map.gate_cells.size(),
		"cities": map.cities.size(),
		"props": map.props.size(),
	})


static func _load_generator(file_name: String) -> Script:
	return load("res://scripts/worldgen/" + file_name) as Script
