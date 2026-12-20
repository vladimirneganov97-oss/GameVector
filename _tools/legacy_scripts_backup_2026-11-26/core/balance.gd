extends Node
## Balance — все игровые данные в одном месте, грузится один раз.
## Базовые статы юнитов берутся из data/unit_balance.json,
## модификаторы Muster применяются поверх них.

const ASSETS := "res://assets_improved/pixel_native"
const BALANCE_PATH := "res://data/unit_balance.json"

## Дальность стрельбы в "клетках" из JSON пересчитывается в мировые пиксели.
const RANGE_UNIT := 60.0
const SPEED_UNIT := 40.0

var _raw: Dictionary = {}
var _units: Dictionary = {}
var _armor: Dictionary = {}
var muster: Dictionary = {}  # заполняется systems/muster.gd при старте боя


func _ready() -> void:
	var file := FileAccess.open(BALANCE_PATH, FileAccess.READ)
	if file != null:
		var parsed: Variant = JSON.parse_string(file.get_as_text())
		file.close()
		if typeof(parsed) == TYPE_DICTIONARY:
			_raw = parsed
	_units = _raw.get("units", {})
	_armor = _raw.get("armor_classes", {})


## Ключи отрядов игрока. Каждому соответствует спрайт units/<key>_<team>.png
const PLAYER_UNITS: Array[StringName] = [
	&"militia", &"swordsman", &"spearman", &"archer",
	&"crossbowman", &"light_cavalry", &"heavy_cavalry"
]

## Русские названия отрядов.
const UNIT_NAMES := {
	&"militia": "Ополчение",
	&"swordsman": "Мечники",
	&"spearman": "Копейщики",
	&"archer": "Лучники",
	&"crossbowman": "Арбалетчики",
	&"light_cavalry": "Лёгкая конница",
	&"heavy_cavalry": "Тяжёлая конница",
	&"ram": "Таран",
	&"catapult": "Катапульта",
	&"trebuchet": "Требушет",
	&"siege_tower": "Осадная башня",
	&"ladder_man": "Лестничники",
	&"enemy_infantry": "Пехота врага",
	&"enemy_archer": "Лучники врага",
	&"enemy_spear": "Копейщики врага",
	&"enemy_cav": "Конница врага"
}


func unit_stats(kind: StringName) -> Dictionary:
	var stats: Dictionary = _units.get(str(kind), {})
	var result := {}
	result["armor_class"] = StringName(stats.get("armor_class", "none"))
	result["hp"] = float(stats.get("hp", 60.0))
	result["damage"] = float(stats.get("damage", 7.0))
	result["attack_interval"] = float(stats.get("attack_interval", 1.2))
	result["range"] = float(stats.get("range", 1.2)) * RANGE_UNIT
	result["speed"] = float(stats.get("base_speed", 3.5)) * SPEED_UNIT
	result["pierce_ratio"] = float(stats.get("pierce_ratio", 0.0))
	result["charge_bonus"] = float(stats.get("charge_bonus", 1.0))
	result["vs_cavalry_mult"] = float(stats.get("vs_cavalry_mult", 1.0))
	var armor: Dictionary = _armor.get(str(result["armor_class"]), {})
	result["block_melee"] = float(armor.get("block_melee", 0.0))
	result["block_ranged"] = float(armor.get("block_ranged", 0.0))
	result["speed"] *= float(armor.get("speed_mult", 1.0))
	_apply_muster(kind, result)
	return result


func _apply_muster(kind: StringName, stats: Dictionary) -> void:
	# Модификаторы Muster применяются к отрядам игрока.
	if not _is_player_unit(kind):
		return
	var melee := int(muster.get("infantry_drill", 0))
	var ranged := int(muster.get("marksmanship", 0))
	var forge := int(muster.get("forge", 0))
	if kind in [&"archer", &"crossbowman"]:
		stats["damage"] *= 1.0 + 0.1 * ranged
		stats["hp"] *= 1.0 + 0.06 * ranged
	else:
		stats["damage"] *= 1.0 + 0.1 * melee
		stats["hp"] *= 1.0 + 0.1 * melee
	var block := 0.05 * forge
	stats["block_melee"] = minf(stats["block_melee"] + block, 0.75)
	stats["block_ranged"] = minf(stats["block_ranged"] + block, 0.75)


func _is_player_unit(kind: StringName) -> bool:
	return kind in PLAYER_UNITS


func armor_block(armor_class: StringName, damage_kind: StringName) -> float:
	var armor: Dictionary = _armor.get(str(armor_class), {})
	var key := "block_melee" if damage_kind == &"melee" else "block_ranged"
	return float(armor.get(key, 0.0))


func unit_texture(kind: StringName, team: StringName) -> String:
	return "%s/units/%s_%s.png" % [ASSETS, kind, team]


func structure_texture(name: String) -> String:
	return "%s/structures/%s.png" % [ASSETS, name]


func siege_texture(name: String) -> String:
	return "%s/siege/%s.png" % [ASSETS, name]


func menu_texture(name: String) -> String:
	return "%s/menu/%s.png" % [ASSETS, name]


## ---------- Союзники маяков ----------
## km условно; travel_time = km * 6.0 секунд до прибытия.
const ALLIES := [
	{"id": &"village", "name": "Деревенское ополчение", "km": 2.0, "squad": {&"militia": 8}},
	{"id": &"monastery", "name": "Стрельцы монастыря", "km": 4.0, "squad": {&"archer": 6, &"crossbowman": 2}},
	{"id": &"rangers", "name": "Горные егеря", "km": 7.0, "squad": {&"spearman": 6, &"archer": 3}},
	{"id": &"knights", "name": "Орден рыцарей", "km": 11.0, "squad": {&"heavy_cavalry": 3, &"light_cavalry": 3}},
	{"id": &"mercs", "name": "Наёмники (Muster)", "km": 6.0, "squad": {&"swordsman": 6}, "needs_muster": true}
]


func ally_data(id: StringName) -> Dictionary:
	for ally in ALLIES:
		if ally["id"] == id:
			return ally
	return {}


func ally_travel_time(ally: Dictionary) -> float:
	return float(ally.get("km", 4.0)) * 6.0


## ---------- Прочность сооружений ----------
const WALL_MAX_HP := 400.0
const TOWER_MAX_HP := 700.0
const GATE_MAX_HP := 900.0
const KEEP_MAX_HP := 1200.0
const SUPPLY_POST_MAX_HP := 500.0
