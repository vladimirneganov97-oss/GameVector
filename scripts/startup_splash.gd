extends Control
## Стартовая заставка при запуске игры: охристый фон и логотип.
## Показывается один раз за запуск. Любая клавиша или клик ускоряют закрытие.
## Подключение: StartupSplashScript.show_once(self) из menu.gd (см. инструкцию).

signal finished

const PixelThemeScript = preload("res://scripts/pixel_art_theme.gd")
const BACKGROUND := Color("#ffb75e")
const INK := Color("#2b2118")
const ACCENT := Color("#a63a2b")
## Если у игры есть файл логотипа (PNG/SVG) — укажи путь, и он заменит текстовый логотип.
const LOGO_TEXTURE_PATH := ""
const FADE_IN := 0.5
const HOLD := 1.8
const HOLD_REPEAT := 0.7   # если заставку уже видели в прошлых запусках
const FLAGS_PATH := "user://launch_flags.cfg"
const FADE_OUT := 0.6
const BAR_WIDTH := 280.0

## Статическая переменная живёт, пока запущена игра: возврат в меню заставку не повторяет.
static var shown_this_launch := false

var _fill: ColorRect
var _tween: Tween


static func show_once(host: Node) -> void:
	if shown_this_launch or host == null:
		return
	shown_this_launch = true
	var splash: Control = load("res://scripts/startup_splash.gd").new()
	splash.name = "StartupSplash"
	splash.z_index = 100
	host.add_child(splash)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_build()
	var hold := _hold_time()
	modulate.a = 0.0
	_tween = create_tween()
	_tween.tween_property(self, "modulate:a", 1.0, FADE_IN)
	_tween.tween_property(_fill, "size:x", BAR_WIDTH, hold)
	_tween.tween_property(self, "modulate:a", 0.0, FADE_OUT)
	_tween.tween_callback(_close)


## Первый запуск — полная заставка, дальше — короткая. Счётчик хранится в user://.
func _hold_time() -> float:
	var config := ConfigFile.new()
	config.load(FLAGS_PATH)
	var seen := int(config.get_value("splash", "seen_count", 0))
	config.set_value("splash", "seen_count", seen + 1)
	config.save(FLAGS_PATH)
	return HOLD if seen == 0 else HOLD_REPEAT


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		_speed_up()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.pressed and not key_event.echo:
			_speed_up()


func _speed_up() -> void:
	if _tween != null and _tween.is_valid():
		_tween.set_speed_scale(5.0)


func _build() -> void:
	var background := ColorRect.new()
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.color = BACKGROUND
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 34)
	center.add_child(column)

	column.add_child(_make_logo())

	# Тонкая полоса «загрузки» под логотипом.
	var track_holder := CenterContainer.new()
	column.add_child(track_holder)
	var track := ColorRect.new()
	track.color = Color(INK, 0.18)
	track.custom_minimum_size = Vector2(BAR_WIDTH, 4.0)
	track_holder.add_child(track)
	_fill = ColorRect.new()
	_fill.color = INK
	_fill.position = Vector2.ZERO
	_fill.size = Vector2(0.0, 4.0)
	_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.add_child(_fill)


func _make_logo() -> Control:
	if LOGO_TEXTURE_PATH != "" and ResourceLoader.exists(LOGO_TEXTURE_PATH):
		var picture := TextureRect.new()
		picture.texture = load(LOGO_TEXTURE_PATH)
		picture.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		picture.custom_minimum_size = Vector2(560.0, 0.0)
		return picture
	var font: FontFile = PixelThemeScript.bitmap_font("lg_gold")
	var holder := VBoxContainer.new()
	holder.alignment = BoxContainer.ALIGNMENT_CENTER
	holder.add_theme_constant_override("separation", -8)

	var line1 := HBoxContainer.new()
	line1.alignment = BoxContainer.ALIGNMENT_CENTER
	line1.add_theme_constant_override("separation", -6)
	holder.add_child(line1)

	var initial := Label.new()
	initial.text = "K"
	initial.add_theme_font_override("font", font)
	initial.add_theme_font_size_override("font_size", 150)
	initial.add_theme_color_override("font_color", ACCENT)
	initial.add_theme_constant_override("outline_size", 4)
	initial.add_theme_color_override("font_outline_color", INK)
	line1.add_child(initial)

	var rest := Label.new()
	rest.text = "YIV"
	rest.add_theme_font_override("font", font)
	rest.add_theme_font_size_override("font_size", 104)
	rest.add_theme_color_override("font_color", INK)
	line1.add_child(rest)

	var subtitle := Label.new()
	subtitle.text = "WILL OF THE PRINCE"
	subtitle.add_theme_font_override("font", font)
	subtitle.add_theme_font_size_override("font_size", 40)
	subtitle.add_theme_color_override("font_color", INK)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	holder.add_child(subtitle)
	return holder


func _close() -> void:
	finished.emit()
	queue_free()
