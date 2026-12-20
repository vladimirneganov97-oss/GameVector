class_name AIDirector
extends Node
## Верховное командование врага.
## БЮДЖЕТ: на волну выдаётся чётное число очков:
##   even((base + per_wave * волна) * сложность) + перенос + очки выживших.
## ЦЕНЫ: считаются формулой из характеристик юнита (ополченец = 1 очко):
##   цена = ceil(sqrt(DPS * EHP) * range_mult * bonus_mult / база_ополченца)
##   скорость передвижения в цене не участвует.
## ТАКТИКИ: 7 исторических; на партию не повторяются.

signal warning(text: String)
## План ближайшей волны готов (для маркеров разведки на карте).
signal wave_planned(info: Dictionary)
## Включился/выключился модификатор текущей волны ("" — без модификатора).
signal modifier_changed(modifier_id: String)

const GeneralScene = preload("res://scenes/units/ai_general.tscn")
const WagonScene = preload("res://scenes/units/supply_wagon.tscn")

const SIDE_NAMES := ["западе", "востоке", "севере", "юге"]

## ---------- Модификаторы волн ----------
## Объявляются разведкой за волну вперёд. Меняют только бюджет и состав фронтов,
## за победу над ними игрок получает награду. Выключаются настройкой «wave_modifiers».
const ENABLE_WAVE_MODIFIERS := true
const MODIFIERS_FROM_WAVE := 3
const MODIFIER_CHANCE := 0.4
const WAVE_MODIFIERS := {
	"heavy": {
		"label": "Мощный натиск", "desc": "войско на четверть больше",
		"budget_mult": 1.25, "reward": {"gold": 40},
	},
	"double": {
		"label": "Двойной удар", "desc": "два фронта с противоположных сторон",
		"budget_mult": 1.1, "opposite_sides": true, "reward": {"gold": 30, "food": 20},
	},
	"scatter": {
		"label": "Рассыпной натиск", "desc": "больше отрядов, но слабее",
		"budget_mult": 0.9, "general_add": 1, "reward": {"food": 40},
	},
	"night": {
		"label": "Ночной штурм", "desc": "темнота и войско на 15% больше",
		"budget_mult": 1.15, "night": true, "reward": {"gold": 35},
	},
}
const TILE := 32
const ENEMY_WAVE_UNIT_LIMIT := 100
const ENEMY_SPAWNS_PER_FRAME := 16
const SCRIPTED_INVASION_KIND_MAP := {
	"pecheneg_raider": &"enemy_infantry",
	"pecheneg_horse_archer": &"enemy_archer",
}
## Множитель дальнего боя в цене (стрелок живёт дольше, чем успевает нанести).
const RANGED_PRICE_MULT := 2.2

var game: Node2D
var config: Dictionary = {}
var generals: Array = []
var wagons: Array = []
var wave_active := false
var current_wave := 0
var wagon_timer := 0.0
var carryover_points := 0
var used_tactics: Array = []
var used_names: Array = []
var _unit_costs: Dictionary = {}
var wave_spawn_queue: Array[Dictionary] = []
var wave_spawn_index := 0
## План ближайшей волны: {wave, count, sides, tactics, modifier, budget_mult}.
var planned_wave: Dictionary = {}
var active_modifier := ""
var last_wave_reward: Dictionary = {}


func setup(p_game: Node2D) -> void:
	game = p_game
	config = _load_config()
	_unit_costs = _compute_unit_costs()


func _load_config() -> Dictionary:
	var file := FileAccess.open("res://data/ai_generals.json", FileAccess.READ)
	if file == null:
		push_warning("ai_generals.json не найден — работают встроенные значения")
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func _cfg(path: String, fallback: Variant) -> Variant:
	var parts := path.split("/")
	var node: Variant = config
	for part in parts:
		if typeof(node) != TYPE_DICTIONARY or not node.has(part):
			return fallback
		node = node[part]
	return node


func tactic_config(id: String) -> Dictionary:
	return _cfg("tactics/%s" % id, {"название": id, "gather_timeout": 45.0,
			"gather_threshold": 0.85, "retreat_at": 0.32, "raid_chance": 0.4,
			"aggro_range": 110.0, "assault_when_engaged": true})


func formation_config(formation: String) -> Dictionary:
	return _cfg("formations/%s" % formation, {"speed_mult": 1.0,
			"ranged_block": 0.0, "charge_mult": 1.0})


## ---------- Цены из характеристик (ополченец = 1) ----------

func unit_costs() -> Dictionary:
	return _unit_costs


func _compute_unit_costs() -> Dictionary:
	var file := FileAccess.open("res://data/unit_balance.json", FileAccess.READ)
	if file == null:
		return {"infantry": 2, "archer": 2, "spear": 2, "cav": 3, "champion": 6, "catapult": 8}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"infantry": 2, "archer": 2, "spear": 2, "cav": 3, "champion": 6, "catapult": 8}
	var units: Dictionary = parsed.get("units", {})
	var armor: Dictionary = parsed.get("armor_classes", {})
	var base := _combat_power(units.get("militia", {}), armor)
	var costs := {}
	for slot in ["infantry", "archer", "spear", "cav", "champion", "catapult", "trebuchet"]:
		var kind := _slot_kind(slot)
		var stats: Dictionary = units.get(kind, {})
		if stats.is_empty():
			costs[slot] = 2
			continue
		var ratio := _combat_power(stats, armor) / maxf(1.0, base)
		costs[slot] = maxi(1, ceili(ratio))
	return costs


func _slot_kind(slot: String) -> StringName:
	match slot:
		"archer": return &"enemy_archer"
		"spear": return &"enemy_spear"
		"cav": return &"enemy_cav"
		"champion": return &"enemy_champion"
		"catapult": return &"enemy_catapult"
		"trebuchet": return &"enemy_trebuchet"
	return &"enemy_infantry"


func _combat_power(stats: Dictionary, armor: Dictionary) -> float:
	if stats.is_empty():
		return 1.0
	var damage := float(stats.get("damage", 7.0))
	var interval := maxf(0.1, float(stats.get("attack_interval", 1.2)))
	var hp := float(stats.get("hp", 60.0))
	var armor_class := StringName(str(stats.get("armor_class", "none")))
	var block_melee := float(armor.get(str(armor_class), {}).get("block_melee", 0.0))
	var dps := damage / interval
	var ehp := hp / maxf(0.1, 1.0 - block_melee)
	var power := sqrt(dps * ehp)
	var range_cells := float(stats.get("range", 1.2))
	if range_cells > 5.0:
		power *= RANGED_PRICE_MULT
	var bonus := 1.0
	bonus *= 1.0 + 0.25 * (float(stats.get("charge_bonus", 1.0)) - 1.0)
	bonus *= 1.0 + 0.30 * (float(stats.get("vs_cavalry_mult", 1.0)) - 1.0)
	return power * bonus


func points_for_count(count: int) -> int:
	# Оценочная стоимость выжившего войска (средняя цена пехоты).
	var avg := float(_unit_costs.get("infantry", 2))
	return int(round(float(count) * avg * float(_cfg("carryover/survivor_points_ratio", 0.3))))


## ---------- Бюджет волны (чётный, накопительный) ----------

func wave_budget(wave: int) -> int:
	var base := float(_cfg("budget/base", 14))
	var per_wave := float(_cfg("budget/per_wave", 7))
	var idx := clampi(game.difficulty_level, 0, 3)
	var mult: float = float(_cfg("difficulty_mult", [0.75, 1.0, 1.35, 1.75])[idx])
	var budget := int(round((base + per_wave * float(wave - 1)) * mult)) + carryover_points
	if game.course_manager != null and game.course_manager.enabled:
		budget = int(round(float(budget)
				* game.course_manager.get_modifier("enemy_budget_mult")))
	budget = int(round(float(budget) * SettingsManager.get_battle_scale_multiplier()))
	if budget % 2 != 0:
		budget += 1
	return maxi(4, budget)


## ---------- Разведка и план волны ----------

## Число генералов и принудительные фланги финальных волн (логика прежняя, вынесена в функцию).
func _wave_layout(wave: int) -> Dictionary:
	var per_wave_generals: Array = _cfg("generals_per_wave", [1, 1, 1, 2, 2, 2, 2, 2, 3, 3])
	var general_count := 1
	if wave - 1 < per_wave_generals.size():
		general_count = clampi(int(per_wave_generals[wave - 1]), 1, 3)
	else:
		general_count = 3
	if game.course_manager != null and game.course_manager.enabled:
		general_count = clampi(general_count + int(
				game.course_manager.get_modifier("enemy_general_count_add")), 1, 3)
	var final_sides: Array = []
	if game.course_manager != null and game.course_manager.enabled \
			and game.course_manager.current_year >= 1015:
		if bool(game.course_manager.flags.get("single_final_front", false)):
			general_count = 1
			final_sides = [2]
		elif bool(game.course_manager.flags.get("final_north_front", false)):
			general_count = 2
			final_sides = [2, 3]
	return {"count": general_count, "final_sides": final_sides}


func _roll_modifier(wave: int) -> String:
	if not ENABLE_WAVE_MODIFIERS or wave < MODIFIERS_FROM_WAVE:
		return ""
	if bool(game.get("tutorial_enabled")):
		return ""
	if wave >= int(game.get("victory_wave_target")):
		return ""
	if not bool(SettingsManager.get_setting("wave_modifiers", true)):
		return ""
	if randf() > MODIFIER_CHANCE:
		return ""
	var ids: Array = WAVE_MODIFIERS.keys()
	return str(ids[randi() % ids.size()])


func modifier_label(modifier_id: String) -> String:
	return str((WAVE_MODIFIERS.get(modifier_id, {}) as Dictionary).get("label", ""))


func modifier_description(modifier_id: String) -> String:
	return str((WAVE_MODIFIERS.get(modifier_id, {}) as Dictionary).get("desc", ""))


## Планирует волну заранее: фланги, тактики генералов и модификатор.
## announce=true — это разведка для игрока (сообщения и маркеры), false — запасной план при запуске.
func plan_next_wave(next_wave: int, announce: bool = true) -> void:
	planned_wave = {}
	if game == null or next_wave < 1:
		return
	var layout := _wave_layout(next_wave)
	var count := int(layout["count"])
	var forced: Array = layout["final_sides"]
	var modifier_id := _roll_modifier(next_wave) if announce and forced.is_empty() else ""
	var modifier: Dictionary = WAVE_MODIFIERS.get(modifier_id, {})
	var sides: Array
	if not forced.is_empty():
		sides = forced.duplicate()
		count = sides.size()
	elif bool(modifier.get("opposite_sides", false)):
		var first_side := int(_pick_sides(1)[0])
		sides = [first_side, first_side ^ 1]
		count = 2
	else:
		count = clampi(count + int(modifier.get("general_add", 0)), 1, 3)
		sides = _pick_sides(count)
	var tactics: Array = []
	for _i in count:
		tactics.append(_pick_tactic())
	planned_wave = {
		"wave": next_wave,
		"count": count,
		"sides": sides,
		"tactics": tactics,
		"modifier": modifier_id,
		"budget_mult": float(modifier.get("budget_mult", 1.0)),
	}
	if not announce:
		return
	wave_planned.emit(planned_wave)
	var parts: Array[String] = []
	for index in sides.size():
		var tactic_name := str(tactic_config(str(tactics[index])).get("название", tactics[index]))
		parts.append("на %s — «%s»" % [SIDE_NAMES[int(sides[index])], tactic_name])
	var text := "👁 Разведка: волна %d, удар %s" % [next_wave, "; ".join(parts)]
	if modifier_id != "":
		text += ". %s: %s" % [modifier_label(modifier_id), modifier_description(modifier_id)]
	warning.emit(text)


## Награда за победу над волной с модификатором. Забирается один раз.
func take_wave_reward() -> Dictionary:
	var reward := last_wave_reward
	last_wave_reward = {}
	return reward


## ---------- Запуск волны ----------

func launch_wave(wave: int) -> void:
	current_wave = wave
	wave_active = true
	wave_spawn_queue.clear()
	wave_spawn_index = 0
	# Если игрок не получал разведку (загрузка сохранения), план строим на лету и без модификатора.
	if int(planned_wave.get("wave", -1)) != wave:
		plan_next_wave(wave, false)
	var plan_info := planned_wave
	var general_count := int(plan_info["count"])
	var sides: Array = plan_info["sides"]
	var planned_tactics: Array = plan_info["tactics"]
	var veteran_mult := _veteran_mult(wave)
	active_modifier = str(plan_info.get("modifier", ""))
	modifier_changed.emit(active_modifier)

	var total_budget := int(round(float(wave_budget(wave)) * float(plan_info.get("budget_mult", 1.0))))
	if total_budget % 2 != 0:
		total_budget += 1
	# Бюджет делится поровну и чётно между генералами.
	var share := total_budget / general_count
	share -= share % 2

	generals.clear()
	for i in general_count:
		var general := GeneralScene.instantiate() as AIGeneral
		general.set_process(false)
		var side: int = sides[i]
		var tactic_id: String = str(planned_tactics[i]) if i < planned_tactics.size() else _pick_tactic()
		var general_name := _next_general_name()
		general.setup(game, self, general_name, tactic_id, side,
				_rally_point(side), _advance_point(side), _edge_point(side))
		game.add_child(general)
		general.announced.connect(func(text: String): warning.emit(text))
		generals.append(general)

		var banner: BattleUnit = game.spawn_unit(&"enemy_general", &"enemy",
				general.rally_point + general._world_offset(Vector2(-28.0, 0.0)))
		if banner != null:
			banner.max_hp *= (1.0 + float(_cfg("general_hp_bonus", 0.6))) * veteran_mult
			banner.hp = banner.max_hp
			general.attach_banner(banner)

		var budget_for_general := share
		if i == general_count - 1:
			budget_for_general = maxi(share, total_budget - share * (general_count - 1))
			budget_for_general -= budget_for_general % 2
		var regular_army_limit := ENEMY_WAVE_UNIT_LIMIT - general_count
		var units_per_general := floori(float(regular_army_limit) / general_count)
		var extra_units := regular_army_limit % general_count
		var general_army_limit := units_per_general + (1 if i < extra_units else 0)
		var plan := general.build_army(budget_for_general, general_army_limit)

		warning.emit("👁 Разведка: %s «%s» собирает войско на %s (бюджет %d)" % [
			general_name, tactic_config(tactic_id).get("название", tactic_id),
			SIDE_NAMES[side], budget_for_general])

		var layouts := general.detachment_layout(plan)
		for detachment_index in plan.size():
			var detachment: Dictionary = plan[detachment_index]
			var layout: Dictionary = layouts[detachment_index]
			var offsets: Array = layout["offsets"]
			var lateral_offset := float(layout["lateral"])
			for u in int(detachment["count"]):
				var local_offset: Vector2 = offsets[u] + Vector2(0.0, lateral_offset)
				var rally_slot: Vector2 = general.rally_point + general._world_offset(local_offset)
				var spawn_position := rally_slot \
						+ Vector2(randf_range(-22.0, 22.0), randf_range(-22.0, 22.0))
				wave_spawn_queue.append({
					"general": general,
					"kind": detachment["kind"],
					"position": spawn_position,
					"rally_slot": rally_slot,
					"formation": detachment["formation"],
					"veteran_mult": veteran_mult,
				})
	GameLogger.info("Старт волны %d" % wave, "ai/waves", {
		"бюджет": total_budget,
		"generals": generals.size(),
		"units_queued": wave_spawn_queue.size(),
	})

	_spawn_wave_batch()

	wagon_timer = float(_cfg("supply/first_wagon_delay", 14.0))


func spawn_scripted_invasion(unit_counts: Dictionary, faction: String) -> int:
	if faction != "pecheneg":
		GameLogger.error("Скриптованное вторжение: не поддерживаемая фракция", "ai/invasion",
				{"faction": faction})
		push_error("AI director does not support scripted invasion faction: %s" % faction)
		return 0
	var side_options := _pick_sides(1)
	var side := int(side_options[0]) if not side_options.is_empty() else 2
	var spawn_point := _edge_spawn_point(side)
	var assault_point := _advance_point(side)
	var spawned_count := 0
	for historical_kind in unit_counts:
		var historical_id := str(historical_kind)
		if not SCRIPTED_INVASION_KIND_MAP.has(historical_id):
			GameLogger.error("Скриптованное вторжение: неизвестный тип юнита", "ai/invasion",
					{"unit": historical_id})
			push_error("Unknown scripted invasion unit: %s" % historical_id)
			continue
		var count := int(unit_counts[historical_kind])
		if count < 0:
			GameLogger.error("Скриптованное вторжение: отрицательное число юнитов", "ai/invasion",
					{"unit": historical_id})
			push_error("Scripted invasion unit count cannot be negative: %s" % historical_id)
			continue
		var unit_kind: StringName = SCRIPTED_INVASION_KIND_MAP[historical_id]
		for _unit_index in count:
			var offset := Vector2(randf_range(-24.0, 24.0),
					randf_range(-24.0, 24.0))
			var unit: BattleUnit = game.spawn_unit(unit_kind, &"enemy",
					spawn_point + offset)
			if unit == null:
				continue
			unit.ai_assault_point = assault_point
			unit.order_mode = &"search"
			spawned_count += 1
	return spawned_count


func has_pending_wave_spawns() -> bool:
	return wave_spawn_index < wave_spawn_queue.size()


func _spawn_wave_batch() -> void:
	var spawned := 0
	while has_pending_wave_spawns() and spawned < ENEMY_SPAWNS_PER_FRAME:
		var spawn: Dictionary = wave_spawn_queue[wave_spawn_index]
		wave_spawn_index += 1
		spawned += 1
		var general: AIGeneral = spawn["general"]
		var unit: BattleUnit = game.spawn_unit(spawn["kind"], &"enemy", spawn["position"])
		if unit == null:
			continue
		unit.max_hp *= float(spawn["veteran_mult"])
		unit.hp = unit.max_hp
		general.recruit(unit)
		unit.ai_rally_point = spawn["rally_slot"]
		unit.army_formation = str(spawn["formation"])
	if not has_pending_wave_spawns():
		GameLogger.perf("Волна заспавнена", "ai/waves",
				{"юнитов": wave_spawn_index, "generals": generals.size()})
		wave_spawn_queue.clear()
		wave_spawn_index = 0
		for general in generals:
			if is_instance_valid(general):
				general.initial_strength = maxi(1, general.army_strength())
				general.set_process(true)


func _pick_tactic() -> String:
	var idx := clampi(game.difficulty_level, 0, 3)
	var pool: Array = _cfg("tactic_weights_by_difficulty", {}).get(str(idx + 1), ["escalade"])
	# Тактики не повторяются в партии.
	var fresh: Array = []
	for id in pool:
		if not id in used_tactics:
			fresh.append(id)
	if fresh.is_empty():
		# Все использованы — начинаем новый круг, но не подряд.
		for id in pool:
			if used_tactics.is_empty() or id != used_tactics[used_tactics.size() - 1]:
				fresh.append(id)
		if fresh.is_empty():
			fresh = pool.duplicate()
	var tactic_id: String = fresh[randi_range(0, fresh.size() - 1)]
	used_tactics.append(tactic_id)
	return tactic_id


func _next_general_name() -> String:
	var names: Array = _cfg("general_names", ["Генерал"])
	var fresh: Array = []
	for candidate in names:
		if not candidate in used_names:
			fresh.append(candidate)
	if fresh.is_empty():
		used_names.clear()
		fresh = names.duplicate()
	var chosen: String = fresh[randi_range(0, fresh.size() - 1)]
	used_names.append(chosen)
	return chosen


func _veteran_mult(wave: int) -> float:
	var start_wave := int(_cfg("veteran/start_wave", 5))
	var per_wave := float(_cfg("veteran/hp_per_wave", 0.06))
	var cap := float(_cfg("veteran/max_mult", 1.5))
	if wave < start_wave:
		return 1.0
	return minf(1.0 + per_wave * float(wave - start_wave + 1), cap)


func _pick_sides(count: int) -> Array:
	var defenders: Array[BattleUnit] = []
	for unit in game.get_tree().get_nodes_in_group("battle_units"):
		if unit is BattleUnit and unit.faction == &"defender" and is_instance_valid(unit):
			defenders.append(unit)
	var sides: Array = []
	for side in 4:
		sides.append({"side": side, "score": _flank_defense_score(side, defenders)})
	var picked: Array = []
	for _i in mini(count, sides.size()):
		var best_index := 0
		for index in range(1, sides.size()):
			var current_score := float(sides[index]["score"])
			var best_score := float(sides[best_index]["score"])
			if current_score < best_score \
					or (is_equal_approx(current_score, best_score) and randf() < 0.5):
				best_index = index
		picked.append(int(sides[best_index]["side"]))
		sides.remove_at(best_index)
	return picked


func _flank_defense_score(side: int, defenders: Array[BattleUnit]) -> float:
	var direction := _side_direction(side)
	var castle := castle_world()
	var wall_distance := _castle_wall_distance(direction)
	var score := 0.0
	for unit in defenders:
		var relative := unit.global_position - castle
		var forward := relative.dot(direction)
		if forward < -float(WorldMap.TILE_SIZE):
			continue
		var lateral := absf(relative.cross(direction))
		var lateral_cover := clampf(1.0 - lateral / 240.0, 0.0, 1.0)
		if lateral_cover <= 0.0:
			continue
		var depth_cover := clampf((forward + float(WorldMap.TILE_SIZE))
				/ maxf(1.0, wall_distance + float(WorldMap.TILE_SIZE)), 0.15, 1.0)
		var health_ratio := clampf(unit.hp / maxf(1.0, unit.max_hp), 0.25, 1.0)
		var range_bonus := 1.0 + clampf(unit.attack_range / 400.0, 0.0, 0.25)
		score += depth_cover * lateral_cover * health_ratio * range_bonus
	return score


## ---------- Геометрия ----------

func map_size() -> Vector2:
	return Vector2(game.world_map.columns * TILE, game.world_map.rows * TILE)


func castle_world() -> Vector2:
	return game.world_map.to_world(game.world_map.castle_position)


func _edge_point(side: int) -> Vector2:
	var size := map_size()
	var point: Vector2
	match side:
		0: point = Vector2(30.0, randf_range(80.0, size.y - 80.0))
		1: point = Vector2(size.x - 30.0, randf_range(80.0, size.y - 80.0))
		2: point = Vector2(randf_range(80.0, size.x - 80.0), 30.0)
		_: point = Vector2(randf_range(80.0, size.x - 80.0), size.y - 30.0)
	return game.world_map.nearest_passable_world(point, true)


func _edge_spawn_point(side: int) -> Vector2:
	var size := map_size()
	var point: Vector2
	match side:
		0: point = Vector2(WorldMap.TILE_SIZE, size.y * 0.5)
		1: point = Vector2(size.x - WorldMap.TILE_SIZE, size.y * 0.5)
		2: point = Vector2(size.x * 0.5, WorldMap.TILE_SIZE)
		_: point = Vector2(size.x * 0.5, size.y - WorldMap.TILE_SIZE)
	return game.world_map.nearest_passable_world(point, true)


func _rally_point(side: int) -> Vector2:
	return _edge_spawn_point(side)


func _side_direction(side: int) -> Vector2:
	match side:
		0: return Vector2.LEFT
		1: return Vector2.RIGHT
		2: return Vector2.UP
		_: return Vector2.DOWN


## Расстояние от центра замка до кольца стен вдоль направления (пиксели).
func _castle_wall_distance(direction: Vector2) -> float:
	var world_map: WorldMap = game.world_map
	var center := world_map.castle_center_world()
	var vertices := world_map.castle_wall_vertices()
	var best := INF
	for index in vertices.size():
		var start := world_map.to_world(vertices[index]) - center
		var finish := world_map.to_world(vertices[(index + 1) % vertices.size()]) - center
		var edge := finish - start
		var denominator := direction.cross(edge)
		if absf(denominator) < 0.001:
			continue
		var distance := start.cross(edge) / denominator
		var along_edge := start.cross(direction) / denominator
		if distance >= 0.0 and along_edge >= 0.0 and along_edge <= 1.0:
			best = minf(best, distance)
	return 0.0 if is_inf(best) else best


func _advance_point(side: int) -> Vector2:
	var castle := castle_world()
	var direction := _side_direction(side)
	var wall := _castle_wall_distance(direction)
	return game.world_map.nearest_passable_world(
			castle + direction * (wall + 280.0), true)


func assault_point(side: int) -> Vector2:
	var direction := _side_direction(side)
	var distance := _castle_wall_distance(direction) + float(WorldMap.TILE_SIZE)
	return game.world_map.nearest_passable_world(
			castle_world() + direction * distance, bool(game.get("gate_open")))


## ---------- Обозы с едой ----------

func _process(delta: float) -> void:
	if not wave_active or game.current_phase != &"siege":
		return
	if has_pending_wave_spawns():
		_spawn_wave_batch()
		if has_pending_wave_spawns():
			return
	wagon_timer -= delta
	if wagon_timer <= 0.0:
		_spawn_wagon()
		var base := float(_cfg("supply/wagon_interval", 26.0))
		var jitter := float(_cfg("supply/wagon_interval_jitter", 6.0))
		var interval := base + randf_range(-jitter, jitter)
		if game.course_manager != null and game.course_manager.enabled:
			interval *= game.course_manager.get_modifier("wagon_interval_mult")
		wagon_timer = maxf(4.0, interval)


func _spawn_wagon() -> void:
	var wagon := WagonScene.instantiate() as SupplyWagon
	game.add_child(wagon)
	wagon.global_position = _edge_point(randi_range(0, 3))
	wagon.configure(game, castle_world() + Vector2(randf_range(-40.0, 40.0), randf_range(-40.0, 40.0)),
			float(_cfg("supply/wagon_food", 35.0)), float(_cfg("supply/wagon_hp", 140.0)),
			float(_cfg("supply/wagon_speed", 60.0)))
	wagon.arrived.connect(_on_wagon_arrived)
	wagon.destroyed.connect(_on_wagon_destroyed)
	wagons.append(wagon)
	warning.emit("🛒 Обоз с продовольствием идёт к замку!")


func _on_wagon_arrived(wagon: SupplyWagon) -> void:
	wagons.erase(wagon)
	if game != null:
		game.on_wagon_arrived(wagon.cargo_food)


func _on_wagon_destroyed(_wagon: SupplyWagon) -> void:
	wagons.erase(_wagon)
	warning.emit("🔥 Обоз перехвачен! Продовольствие потеряно.")


func get_wagons() -> Array:
	return wagons


## ---------- События генералов ----------

func on_general_broke(general: AIGeneral) -> void:
	warning.emit("☠ Знамя %s пало — войско бьёт врассыпную!" % general.display_name)
	if game != null:
		game.on_general_slain()
	# Выжившие «несут опыт»: часть их стоимости уйдёт в бюджет следующей волны.
	var survivors := general.army_strength()
	if survivors > 0:
		var points := points_for_count(survivors)
		carryover_points += points
		warning.emit("🎲 Выжившие усилят следующую волну (+%d очков)" % points)


## ---------- Конец волны / загрузка ----------

func wave_cleared() -> void:
	GameLogger.info("Волна зачищена", "ai/waves", {"wave": current_wave})
	if active_modifier != "":
		last_wave_reward = ((WAVE_MODIFIERS.get(active_modifier, {}) as Dictionary)
				.get("reward", {}) as Dictionary).duplicate()
		active_modifier = ""
		modifier_changed.emit("")
	planned_wave = {}
	wave_active = false
	wave_spawn_queue.clear()
	wave_spawn_index = 0
	for wagon in wagons:
		if is_instance_valid(wagon):
			wagon.queue_free()
	wagons.clear()
	for general in generals:
		if is_instance_valid(general):
			general.queue_free()
	generals.clear()


func adopt_existing_enemies() -> void:
	var survivors: Array[BattleUnit] = []
	for node in game.get_tree().get_nodes_in_group("battle_units"):
		if node is BattleUnit and node.faction == &"enemy" and is_instance_valid(node):
			survivors.append(node)
	if survivors.is_empty():
		return
	var centroid := Vector2.ZERO
	for unit in survivors:
		centroid += unit.global_position
	centroid /= float(survivors.size())
	var best_side := 0
	var best_distance := INF
	for side in 4:
		var distance := _edge_point(side).distance_to(centroid)
		if distance < best_distance:
			best_distance = distance
			best_side = side
	var general := GeneralScene.instantiate() as AIGeneral
	general.setup(game, self, "Заместитель командующего", "escalade", best_side,
			_rally_point(best_side), _advance_point(best_side), _edge_point(best_side))
	game.add_child(general)
	general.announced.connect(func(text: String): warning.emit(text))
	generals.append(general)
	var banner: BattleUnit = game.spawn_unit(&"enemy_general", &"enemy",
			general.rally_point + Vector2(0.0, -30.0))
	if banner != null:
		banner.max_hp *= (1.0 + float(_cfg("general_hp_bonus", 0.6)))
		banner.hp = banner.max_hp
		general.attach_banner(banner)
	for unit in survivors:
		if unit.unit_kind != &"enemy_general":
			general.recruit(unit)
	general.initial_strength = maxi(1, general.army_strength())
	wave_active = true
	warning.emit("👁 Враг перегруппировывается под новым командующим!")
