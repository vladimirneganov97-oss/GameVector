class_name CastleLayout
extends RefCounted
## Данные карты в координатах арта (640x400 пикселей картинки castle_map.png).
## Мировые пиксели = координаты арта * scale. Масштаб растёт с уровнем боя —
## карта с каждым боем всё больше (механика роста карт из Aldmark).
##
## ЕСЛИ НАРИСОВАННЫЙ НА АРТЕ ЗАМОК НЕ ПО ЦЕНТРУ — подвинь CASTLE_CENTER,
## карта замка и весь бой поедут за ним.

const MAP_IMAGE_SIZE := Vector2(640, 400)

## Центр замка в координатах арта. Подстрой по preview-сцене.
const CASTLE_CENTER := Vector2(320, 200)

## Габарит крепостного кольца в координатах арта (от центра).
const RING_HALF := Vector2(160, 64)
## Сегмент стены 64x32, башня 64x64 (нативный размер спрайтов).
const SEGMENT := Vector2(64, 32)
const TOWER_SIZE := Vector2(64, 64)

## Мировой масштаб по умолчанию; растёт с уровнем: 8 + 0.5 за бой, потолок 12.
const BASE_SCALE := 8.0
const SCALE_PER_LEVEL := 0.5
const MAX_SCALE := 12.0

## Маяки (координаты арта). Встают на карту, игрок зажигает между волнами.
const BEACON_SPOTS := [
	Vector2(80, 70),    # СЗ холм
	Vector2(560, 70),   # СВ холм
	Vector2(90, 345),   # ЮЗ у дороги
	Vector2(550, 345)   # ЮВ у дороги
]

## Дорога снабжения: от западного края к южным воротам (ломаная, координаты арта).
const SUPPLY_ROUTE := [
	Vector2(8, 340), Vector2(150, 340), Vector2(300, 340), Vector2(320, 290)
]
## Посты снабжения вдоль дороги (координаты арта).
const SUPPLY_POSTS := [Vector2(70, 340), Vector2(180, 340), Vector2(280, 335)]

## Точки спавна врагов: середины сторон карты.
const SPAWN_POINTS := [
	Vector2(320, 14), Vector2(320, 386), Vector2(14, 200), Vector2(626, 200)
]

var seed_value: int = 0
var world_scale: float = BASE_SCALE
var prop_spots: Array[Vector2] = []


func setup(p_seed: int, battle_level: int) -> void:
	seed_value = p_seed if p_seed != 0 else randi()
	world_scale = minf(BASE_SCALE + SCALE_PER_LEVEL * float(battle_level - 1), MAX_SCALE)
	_scatter_props()


func world_size() -> Vector2:
	return MAP_IMAGE_SIZE * world_scale


func to_world(map_point: Vector2) -> Vector2:
	return map_point * world_scale


func to_map(world_point: Vector2) -> Vector2:
	return world_point / world_scale


func castle_center_world() -> Vector2:
	return to_world(CASTLE_CENTER)


## Кольцо стен: возвращает список секций.
## Каждая секция: id, world_pos (центр спрайта), hp, slots (мировые точки),
## kind ("wall"/"gate"/"tower"/"keep"), rotated.
func build_sections() -> Array[Dictionary]:
	var sections: Array[Dictionary] = []
	var center := CASTLE_CENTER
	var top_y := center.y - RING_HALF.y
	var bottom_y := center.y + RING_HALF.y
	var left_x := center.x - RING_HALF.x
	var right_x := center.x + RING_HALF.x
	var section_id := 0

	# Верхняя стена: 5 сегментов по 64 = 320 ширины
	for i in 5:
		var map_pos := Vector2(left_x + 32.0 + i * 64.0, top_y)
		sections.append(_wall_section(section_id, map_pos, false))
		section_id += 1

	# Нижняя стена: 2 сегмента слева, ВОРОТА по центру, 2 справа
	for i in 2:
		var map_pos := Vector2(left_x + 32.0 + i * 64.0, bottom_y)
		sections.append(_wall_section(section_id, map_pos, false))
		section_id += 1
	sections.append({
		"id": section_id, "kind": &"gate",
		"map_pos": Vector2(center.x, bottom_y),
		"world_pos": to_world(Vector2(center.x, bottom_y)),
		"hp": _gate_hp(), "max_hp": _gate_hp(), "slots": []
	})
	section_id += 1
	for i in 2:
		var map_pos := Vector2(center.x + 96.0 + i * 64.0, bottom_y)
		sections.append(_wall_section(section_id, map_pos, false))
		section_id += 1

	# Боковые стены: повёрнутые сегменты, 2 на сторону
	for side_x in [left_x, right_x]:
		for i in 2:
			var map_pos := Vector2(side_x, top_y + 32.0 + i * 64.0)
			sections.append(_wall_section(section_id, map_pos, true))
			section_id += 1

	# Угловые башни
	for corner in [
		Vector2(left_x, top_y), Vector2(right_x, top_y),
		Vector2(left_x, bottom_y), Vector2(right_x, bottom_y)
	]:
		sections.append({
			"id": section_id, "kind": &"tower",
			"map_pos": corner, "world_pos": to_world(corner),
			"hp": _tower_hp(), "max_hp": _tower_hp(),
			"slots": _tower_slots(corner)
		})
		section_id += 1

	# Донжон (цитадель) в центре
	sections.append({
		"id": section_id, "kind": &"keep",
		"map_pos": center, "world_pos": to_world(center),
		"hp": _keep_hp(), "max_hp": _keep_hp(), "slots": []
	})
	return sections


func _wall_section(id: int, map_pos: Vector2, rotated: bool) -> Dictionary:
	var slots: Array[Vector2] = []
	# Ячейки гарнизона: 3 точки вдоль сегмента (на верхней кромке в мире).
	for s in 3:
		var offset := Vector2(-20.0 + s * 20.0, -8.0)
		if rotated:
			offset = Vector2(-8.0, -20.0 + s * 20.0)
		slots.append(to_world(map_pos + offset))
	return {
		"id": id, "kind": &"wall", "rotated": rotated,
		"map_pos": map_pos, "world_pos": to_world(map_pos),
		"hp": _wall_hp(), "max_hp": _wall_hp(), "slots": slots
	}


func _tower_slots(map_pos: Vector2) -> Array[Vector2]:
	var slots: Array[Vector2] = []
	for s in 4:
		var offset := Vector2(-24.0 + (s % 2) * 48.0, -10.0 - (s / 2) * 14.0)
		slots.append(to_world(map_pos + offset))
	return slots


func _wall_hp() -> float:
	var lvl := int(Balance.muster.get("walls", 0))
	return Balance.WALL_MAX_HP * (1.0 + 0.25 * lvl)


func _tower_hp() -> float:
	var lvl := int(Balance.muster.get("walls", 0))
	return Balance.TOWER_MAX_HP * (1.0 + 0.25 * lvl)


func _gate_hp() -> float:
	var lvl := int(Balance.muster.get("gates", 0))
	return Balance.GATE_MAX_HP * (1.0 + 0.25 * lvl)


func _keep_hp() -> float:
	return Balance.KEEP_MAX_HP


## Раскидка деревьев/камней по полю (процедурная часть карты).
func _scatter_props() -> void:
	prop_spots.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var attempts := 140
	var count := 0
	while attempts > 0 and count < 44:
		attempts -= 1
		var spot := Vector2(rng.randf_range(24, 616), rng.randf_range(24, 376))
		var to_center := spot - CASTLE_CENTER
		# Не сажаем деревья внутри и вплотную к замку, не на дороге снабжения.
		if absf(to_center.x) < RING_HALF.x + 40 and absf(to_center.y) < RING_HALF.y + 40:
			continue
		if _near_route(spot, 26.0):
			continue
		prop_spots.append(spot)
		count += 1


func _near_route(spot: Vector2, threshold: float) -> bool:
	for point in SUPPLY_ROUTE:
		if spot.distance_to(point) < threshold:
			return true
	for post in SUPPLY_POSTS:
		if spot.distance_to(post) < threshold:
			return true
	for beacon in BEACON_SPOTS:
		if spot.distance_to(beacon) < threshold:
			return true
	return false
