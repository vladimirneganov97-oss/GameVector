extends CanvasLayer
## Итог отражённой волны: потери, ущерб укреплениям, добыча и награда за модификатор.
## Показывается после победы над волной, затем открывается военный совет.
## Иконки берутся из Textures/UI/Wave; если файла нет, строка рисуется без иконки.

signal closed

const PixelThemeScript = preload("res://scripts/pixel_art_theme.gd")
const ICON_DIR := "res://Textures/UI/Wave/"
const PAPER := Color("#f4e8d0")
const PAPER_DARK := Color("#e6d3a8")
const INK := Color("#2b2118")
const ACCENT := Color("#a63a2b")
const GOOD := Color("#3d6b2c")

var _root: Control
var _panel: PanelContainer
var _button: Button
var _is_closing := false


func _ready() -> void:
	layer = 70
	process_mode = Node.PROCESS_MODE_ALWAYS


func show_data(data: Dictionary) -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.theme = PixelThemeScript.create_theme()
	add_child(_root)

	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.1, 0.07, 0.03, 0.55)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(shade)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = PAPER
	style.border_color = INK
	style.set_border_width_all(3)
	style.set_corner_radius_all(4)
	style.content_margin_left = 28.0
	style.content_margin_right = 28.0
	style.content_margin_top = 20.0
	style.content_margin_bottom = 22.0
	_panel.add_theme_stylebox_override("panel", style)
	_panel.custom_minimum_size = Vector2(440.0, 0.0)
	center.add_child(_panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 7)
	_panel.add_child(column)

	var title := _label("Волна %d отражена" % int(data.get("wave", 0)), 24, INK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	column.add_child(_rule())

	var modifier_label := str(data.get("modifier_label", ""))
	if modifier_label != "":
		var banner := _label("%s — отбит. Награда: %s" % [modifier_label, str(data.get("reward_text", "—"))], 14, ACCENT)
		banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		banner.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		column.add_child(banner)

	column.add_child(_row("stat_enemy", "Побеждено врагов", str(int(data.get("enemy_killed", 0))), INK))
	var lost := int(data.get("defender_lost", 0))
	column.add_child(_row("stat_loss", "Потеряно защитников",
			"%d (в строю %d)" % [lost, int(data.get("defenders_now", 0))],
			ACCENT if lost > 0 else GOOD))
	var walls := int(data.get("walls_lost", 0))
	var towers := int(data.get("towers_lost", 0))
	var damage_text := "нет" if walls <= 0 and towers <= 0 else "стен %d, башен %d" % [walls, towers]
	column.add_child(_row("stat_wall", "Ущерб укреплениям", damage_text,
			GOOD if walls <= 0 and towers <= 0 else ACCENT))
	column.add_child(_row("stat_gold", "Золото", _signed(int(data.get("gold_delta", 0))), INK))
	column.add_child(_row("stat_food", "Еда", _signed(int(data.get("food_delta", 0))), INK))
	column.add_child(_row("stat_time", "Время боя", _clock(float(data.get("duration", 0.0))), INK))
	column.add_child(_row("stat_score", "Очки", _signed(int(data.get("score_delta", 0))), INK))

	var next_text := str(data.get("next_text", ""))
	if next_text != "":
		column.add_child(_rule())
		var next_label := _label(next_text, 13, Color(INK, 0.8))
		next_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		next_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(next_label)

	var button_row := CenterContainer.new()
	column.add_child(button_row)
	_button = Button.new()
	_button.text = "Продолжить"
	_button.custom_minimum_size = Vector2(190.0, 44.0)
	PixelThemeScript.apply_button_skin(_button, "wood")
	_button.pressed.connect(_close)
	button_row.add_child(_button)

	_root.modulate.a = 0.0
	create_tween().tween_property(_root, "modulate:a", 1.0, 0.25)
	_button.grab_focus()
	Sfx.play("ui_open_panel")


func _unhandled_input(event: InputEvent) -> void:
	if _root == null or _is_closing:
		return
	if event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.pressed and not key_event.echo and key_event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_ESCAPE]:
			get_viewport().set_input_as_handled()
			_close()


func _close() -> void:
	if _is_closing:
		return
	_is_closing = true
	Sfx.play("ui_close_panel")
	var tween := create_tween()
	tween.tween_property(_root, "modulate:a", 0.0, 0.18)
	tween.tween_callback(func() -> void:
		closed.emit()
		queue_free()
	)


func _label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label


func _rule() -> ColorRect:
	var rule := ColorRect.new()
	rule.color = Color(INK, 0.25)
	rule.custom_minimum_size = Vector2(0.0, 1.0)
	return rule


func _row(icon_name: String, caption: String, value: String, value_color: Color) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(28.0, 28.0)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var path := ICON_DIR + icon_name + ".png"
	if ResourceLoader.exists(path):
		icon.texture = load(path)
	row.add_child(icon)
	var name_label := _label(caption, 16, INK)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var value_label := _label(value, 16, value_color)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value_label)
	return row


func _signed(value: int) -> String:
	return ("+%d" % value) if value > 0 else str(value)


func _clock(seconds: float) -> String:
	var total := int(seconds)
	return "%d:%02d" % [total / 60, total % 60]
