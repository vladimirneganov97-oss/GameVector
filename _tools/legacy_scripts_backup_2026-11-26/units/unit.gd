class_name BattleUnitLite
extends Sprite2D
## Лёгкий юнит: только данные и внешний вид. Вся логика (движение, поиск
## целей, бой) крутится в unit_manager.gd одним тиком — так слабый ПК
## не считает O(n^2) в каждом юните.

enum State { IDLE, MOVING, GARRISONED, DEAD }

var faction: StringName = &"defender"
var kind: StringName = &"militia"
var stats: Dictionary = {}
var hp: float = 60.0
var max_hp: float = 60.0
var state: int = State.IDLE
var selected := false
var alive := true

# Приказы
var move_target := Vector2.ZERO
var has_move_order := false
var hold_position := false
var forced_target: BattleUnitLite = null
var formation_slot := Vector2.ZERO

# Модель приказов и целей (Idle / Move / Chase / Attack из заметок по ИИ).
# order_mode: &"move" (игнор врагов), &"attack_move" (идти и бить по пути),
# &"attack_target" (одна цель), &"hold" (стоять и отвечать).
var order_mode: StringName = &"move"
var target: BattleUnitLite = null
var target_section_id := -1
var leash_anchor := Vector2.ZERO
var attack_slot := Vector2.ZERO
var scan_cooldown := 0.0

# Гарнизон
var garrison_section_id := -1
var garrison_slot := Vector2.ZERO
var garrison_index := -1

# Бой
var attack_cooldown := 0.0
var charge_used := false
var hit_flash := 0.0
var flash_seed := 0.0

var _team := "blue"


func configure(p_faction: StringName, p_kind: StringName, p_stats: Dictionary) -> void:
	faction = p_faction
	kind = p_kind
	stats = p_stats
	max_hp = float(stats.get("hp", 60.0))
	hp = max_hp
	attack_cooldown = 0.0
	_team = "blue" if faction == &"defender" else "red"
	_apply_visual()
	flash_seed = randf() * TAU


func _apply_visual() -> void:
	# В режиме фигур юнит рисуется как цветной маркер (настройка читаемости).
	if GameSettings.unit_render == "shapes":
		texture = null
		modulate = _shape_color()
		return
	var texture_name := str(kind)
	match kind:
		&"enemy_infantry": texture_name = "militia"
		&"enemy_spear": texture_name = "spearman"
		&"enemy_archer": texture_name = "archer"
		&"enemy_cav": texture_name = "light_cavalry"
		&"enemy_swordsman": texture_name = "swordsman"
	texture = load(Balance.unit_texture(StringName(texture_name), _team))


func _shape_color() -> Color:
	if faction == &"defender":
		return Color(0.25, 0.55, 1.0)
	match kind:
		&"enemy_infantry": return Color(0.9, 0.3, 0.25)
		&"enemy_spear": return Color(0.95, 0.5, 0.2)
		&"enemy_archer": return Color(0.8, 0.25, 0.6)
		&"enemy_cav": return Color(0.7, 0.2, 0.15)
		_: return Color(0.9, 0.25, 0.2)


func is_ranged() -> bool:
	return float(stats.get("range", 0.0)) > 200.0


func is_cavalry() -> bool:
	return kind in [&"light_cavalry", &"heavy_cavalry", &"enemy_cav"]


func damage_block(damage_kind: StringName) -> float:
	var block := float(stats.get("block_melee", 0.0)) if damage_kind == &"melee" \
			else float(stats.get("block_ranged", 0.0))
	if garrison_section_id >= 0 and damage_kind == &"ranged":
		# За стеной укрываются от стрел.
		block = maxf(block, 0.45)
	return block


func apply_damage(amount: float, damage_kind: StringName, pierce: float) -> void:
	if not alive:
		return
	var effective := amount * (1.0 - damage_block(damage_kind) * (1.0 - pierce))
	hp -= effective
	hit_flash = 0.22
	if hp <= 0.0:
		alive = false
		state = State.DEAD
		Events.unit_died.emit(faction, kind)


func refresh_visual() -> void:
	# Вызывается менеджером при смене настроек читаемости.
	_apply_visual()
	if GameSettings.unit_render == "shapes":
		scale = Vector2(2.2, 2.2)
	else:
		scale = Vector2(1.0, 1.0)
