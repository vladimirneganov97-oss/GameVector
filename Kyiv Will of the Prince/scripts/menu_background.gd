extends Control
## Фон главного меню: картина с рыцарем и знаменем — та же, что на экране выбора профиля.
## Поверх неё: медленное «дыхание» (очень лёгкое приближение), золотая пыль и затемнение сверху и снизу,
## чтобы читались надписи. Если файла картинки нет, включается прежний слоёный фон
## (menu_background_parallax.gd), так что меню без картинки не ломается.

const IMAGE_PATH := "res://Textures/UI/MainMenu/Profile_Selection/bg_menu.png"
const FALLBACK_PATH := "res://scripts/menu_background_parallax.gd"
const DUST_COUNT := 46
const ZOOM_AMOUNT := 0.035   # на сколько картина «дышит» (3,5 %)
const ZOOM_PERIOD := 48.0    # секунд на полный вдох-выдох
const DUST_COLOR := Color(1.0, 0.82, 0.45)

var _picture: TextureRect
var _dust_layer: Control
var _fallback: Control
var _time := 0.0
var _dust: Array[Dictionary] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ResourceLoader.exists(IMAGE_PATH):
		_build_picture()
	else:
		_build_fallback()


func _build_picture() -> void:
	_picture = TextureRect.new()
	_picture.name = "MenuPicture"
	_picture.texture = load(IMAGE_PATH)
	_picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(_picture)
	resized.connect(_update_pivot)
	_update_pivot()

	# Золотая пыль в воздухе.
	_dust_layer = Control.new()
	_dust_layer.name = "Dust"
	_dust_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dust_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dust_layer.draw.connect(_draw_dust)
	add_child(_dust_layer)
	var random := RandomNumberGenerator.new()
	random.seed = 20260117
	for _i in DUST_COUNT:
		_dust.append({
			"x": random.randf(), "y": random.randf(),
			"speed": random.randf_range(0.004, 0.014),
			"sway": random.randf_range(-0.004, 0.004),
			"size": random.randf_range(1.0, 2.6),
			"phase": random.randf() * TAU,
		})

	# Затемнение сверху и снизу — под заголовок и кнопки.
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.3, 0.72, 1.0])
	gradient.colors = PackedColorArray([
		Color(0.05, 0.04, 0.09, 0.5), Color(0.0, 0.0, 0.0, 0.0),
		Color(0.0, 0.0, 0.0, 0.0), Color(0.04, 0.04, 0.09, 0.45),
	])
	var shade_texture := GradientTexture2D.new()
	shade_texture.gradient = gradient
	shade_texture.fill_from = Vector2(0.5, 0.0)
	shade_texture.fill_to = Vector2(0.5, 1.0)
	shade_texture.width = 4
	shade_texture.height = 256
	var shade := TextureRect.new()
	shade.name = "Shade"
	shade.texture = shade_texture
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)


func _build_fallback() -> void:
	var script: Script = load(FALLBACK_PATH)
	if script == null:
		return
	_fallback = script.new()
	add_child(_fallback)


func _update_pivot() -> void:
	if _picture != null:
		_picture.pivot_offset = size * 0.5


func _process(delta: float) -> void:
	if _picture == null:
		return
	_time += delta
	var breath := 0.5 - 0.5 * cos(_time * TAU / ZOOM_PERIOD)
	var zoom := 1.0 + ZOOM_AMOUNT * breath   # только увеличение: края картины не открываются
	_picture.scale = Vector2(zoom, zoom)
	for mote in _dust:
		mote["y"] = float(mote["y"]) - float(mote["speed"]) * delta
		mote["x"] = float(mote["x"]) + float(mote["sway"]) * delta
		if float(mote["y"]) < -0.02:
			mote["y"] = 1.02
		if float(mote["x"]) < -0.02:
			mote["x"] = 1.02
		elif float(mote["x"]) > 1.02:
			mote["x"] = -0.02
	if _dust_layer != null:
		_dust_layer.queue_redraw()


func _draw_dust() -> void:
	var area := _dust_layer.size
	for mote in _dust:
		var twinkle := 0.5 + 0.5 * sin(_time * 1.4 + float(mote["phase"]))
		var alpha := 0.12 + 0.38 * twinkle
		var center := Vector2(float(mote["x"]) * area.x, float(mote["y"]) * area.y)
		_dust_layer.draw_circle(center, float(mote["size"]), Color(DUST_COLOR, alpha))


## Совместимость с menu.gd: смена времени суток больше не влияет на картину.
func set_cycle_phase(phase: float) -> void:
	if _fallback != null:
		_fallback.call("set_cycle_phase", phase)
