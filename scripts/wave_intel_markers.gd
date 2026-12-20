extends Node2D
## Маркеры разведки на карте: стрелки со стороны, откуда ударит ближайшая волна,
## и значок модификатора. Видны только в фазе подготовки.

const ICON_DIR := "res://Textures/UI/Wave/"
const MODIFIER_ICONS := {
	"heavy": "mod_heavy", "double": "mod_double", "scatter": "mod_scatter", "night": "mod_night",
}
const ARROW_SIZE := 96.0
const ICON_SIZE := 52.0
const INK := Color("#2b2118")
const ACCENT := Color("#a63a2b")

var game: Node2D
var _plan: Dictionary = {}
var _textures: Dictionary = {}
var _time := 0.0


func setup(p_game: Node2D) -> void:
	game = p_game
	z_index = 60
	if game.director != null:
		game.director.wave_planned.connect(_on_wave_planned)


func _on_wave_planned(info: Dictionary) -> void:
	_plan = info.duplicate(true)
	queue_redraw()


func _process(delta: float) -> void:
	var active: bool = game != null and game.current_phase == &"build" and not _plan.is_empty()
	if active != visible:
		visible = active
	if not active:
		return
	_time += delta
	queue_redraw()


func _draw() -> void:
	if game == null or game.director == null or _plan.is_empty():
		return
	var director = game.director
	var castle: Vector2 = director.castle_world()
	var sides: Array = _plan.get("sides", [])
	var tactics: Array = _plan.get("tactics", [])
	var pulse := 0.7 + 0.3 * sin(_time * 3.0)
	for index in sides.size():
		var side := int(sides[index])
		var direction: Vector2 = director._side_direction(side)
		var wall: float = director._castle_wall_distance(direction)
		var anchor := castle + direction * (wall + 190.0)
		_draw_arrow(anchor, (-direction).angle(), pulse)
		var tactic_name := str(director.tactic_config(str(tactics[index] if index < tactics.size() else "")).get("название", ""))
		if tactic_name != "":
			_draw_caption(anchor + direction * 62.0, tactic_name, pulse)
	var modifier := str(_plan.get("modifier", ""))
	if modifier != "" and not sides.is_empty():
		var first_direction: Vector2 = director._side_direction(int(sides[0]))
		var wall_first: float = director._castle_wall_distance(first_direction)
		var icon_position := castle + first_direction * (wall_first + 190.0) + first_direction.orthogonal() * 78.0
		var icon := _texture(str(MODIFIER_ICONS.get(modifier, "")))
		if icon != null:
			draw_texture_rect(icon, Rect2(icon_position - Vector2.ONE * ICON_SIZE * 0.5, Vector2.ONE * ICON_SIZE), false, Color(1, 1, 1, pulse))
		_draw_caption(icon_position + Vector2(0.0, 44.0), director.modifier_label(modifier), pulse)


func _draw_arrow(anchor: Vector2, rotation_angle: float, alpha: float) -> void:
	var texture := _texture("intel_arrow")
	draw_set_transform(anchor, rotation_angle, Vector2.ONE)
	if texture != null:
		draw_texture_rect(texture, Rect2(Vector2(-ARROW_SIZE, -ARROW_SIZE) * 0.5, Vector2.ONE * ARROW_SIZE), false, Color(1, 1, 1, alpha))
	else:
		var shape := PackedVector2Array([
			Vector2(-36, -14), Vector2(8, -14), Vector2(8, -30), Vector2(40, 0),
			Vector2(8, 30), Vector2(8, 14), Vector2(-36, 14),
		])
		draw_colored_polygon(shape, Color(ACCENT, alpha))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_caption(anchor: Vector2, text: String, alpha: float) -> void:
	var font := ThemeDB.fallback_font
	var size := 15
	var width := 240.0
	var origin := anchor - Vector2(width * 0.5, 0.0)
	draw_string_outline(font, origin, text, HORIZONTAL_ALIGNMENT_CENTER, width, size, 4, Color(1, 1, 1, alpha * 0.9))
	draw_string(font, origin, text, HORIZONTAL_ALIGNMENT_CENTER, width, size, Color(INK, alpha))


func _texture(name: String) -> Texture2D:
	if name == "":
		return null
	if _textures.has(name):
		return _textures[name]
	var path := ICON_DIR + name + ".png"
	var texture: Texture2D = load(path) if ResourceLoader.exists(path) else null
	_textures[name] = texture
	return texture
