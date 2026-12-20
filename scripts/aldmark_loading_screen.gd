extends Control
## Экран подготовки новой партии.
## Слева — лист пергамента (aldmark_kingdom_map.gd): по мере генерации на нём проступают
## холмы, река, территория замка с короной, леса и тропа.
## Справа — заголовок партии, чек-лист из 7 этапов, совет и кнопка «Продолжить».

signal start_requested(world_map: WorldMap, settings: Dictionary)
signal cancel_requested

const PixelThemeScript = preload("res://scripts/pixel_art_theme.gd")
const WorldMapScript = preload("res://scripts/world_map.gd")
const ProceduralHouseGeneratorScript = preload("res://scripts/worldgen/procedural_house_generator.gd")
const KingdomMapScript = preload("res://scripts/aldmark_kingdom_map.gd")
const StageIndicatorScript = preload("res://scripts/aldmark_stage_indicator.gd")
const MAIN_SCENE_PATH := "res://scenes/main.tscn"
## Сколько раз экран сам пробует другую карту, если генерация не удалась на этом сиде.
const MAX_AUTO_RETRIES := 6

const COLOR_BG_SCREEN := Color("#ffb75e")   # охристый фон экрана
const COLOR_INK := Color("#2b2118")         # чернила: текст, линии
const COLOR_ACCENT := Color("#a63a2b")      # бордовый: буквица, активный этап
const COLOR_SHADOW := Color(0.25, 0.14, 0.04, 0.28)

const STAGE_NAMES := [
	"Рисуем королевство",
	"Возводим стены",
	"Пускаем воду, прокладываем дороги",
	"Готовим землю, сажаем леса",
	"Собираем гарнизон",
	"Готовим поле боя",
	"Компиляция шейдеров",
]

## Какие этапы WorldMap.generate_stage() выполняются на каждом пункте чек-листа.
## Порядок обязателен: 0 рельеф, 1 река, 2 замок, 3 леса, 4 дороги, 5 декор, 6 валидация.
const STAGE_PLAN := [[0], [1, 2], [3, 4], [5], [], [6], []]

const MAP_SIZE_NAMES := ["I", "II", "III"]
const DIFFICULTY_NAMES := ["Обучающая", "Обычная", "Тяжёлая", "Экстремальная"]
const MAP_SIZES := [Vector2i(128, 92), Vector2i(144, 102), Vector2i(192, 132)]

## Советы для новичка (при включённых подсказках обучения).
const TIPS_BASIC := [
	"Когда начинается раунд, ворота остаются такими, какими вы их оставили.",
	"Проведите по своим людям, чтобы выделить их в отдельный отряд.",
	"Выберите отряд и щёлкните правой кнопкой, чтобы отдать приказ.",
	"Откройте ворота для своих и закройте их перед атакой.",
	"Используйте паузу, чтобы спокойно отдать приказы.",
]
## Советы для тех, кто уже играл.
const TIPS_ADVANCED := [
	"Поставьте осадную лестницу у стены, чтобы забраться на укрепление.",
	"Подведите лучников к стенам, чтобы защитники получили высоту.",
	"Политические курсы дают постоянные преимущества королевству.",
	"Проверьте начальную расстановку отрядов до первой волны.",
	"Загляните в окна дипломатии и снабжения между волнами.",
]

var world_map: WorldMap
var settings: Dictionary = {}

var _map_view: Control
var _build_progress := 0.0   # 0..1: лист -> замок -> природа -> тропы -> вода
var _done_stages := 0
var _load_finished := false
var _stage_indicators: Array[Control] = []
var _stage_labels: Array[Label] = []
var _stage_states: Array[int] = []
var _procedural_houses: Node2D
var _tip_label: Label
var _tip_timer := 0.0
var _last_tip_index := -1
var _start_button: Button
var _tutorial_toggle: CheckBox
var _error_label: Label
var _copy_button: Button
var _last_report := ""
var _status_label: Label
var _shader_note: Label
var _loading_bar: ProgressBar
var _is_generating := false
var _ready_to_start := false
var _retry_kind := ""  # "" | "generate" | "start"
var _seed := 1
var _current_stage := -1
var _generation_start_time := 0
var _auto_retries := 0


func configure(p_settings: Dictionary) -> void:
	settings = p_settings.duplicate(true)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_build_interface()
	call_deferred("_run_generation")


func _process(delta: float) -> void:
	_advance_map_build(delta)
	_tip_timer += delta
	if _tip_timer >= 8.0:
		_tip_timer = 0.0
		_set_random_tip()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_ESCAPE:
		cancel_requested.emit()
	elif event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
		if _ready_to_start:
			_on_start_pressed()


## Вызывается меню во время фоновой загрузки main.tscn.
func set_scene_loading_progress(progress: float) -> void:
	if not is_instance_valid(_loading_bar):
		return
	_loading_bar.visible = true
	_loading_bar.value = clampf(progress * 100.0, 0.0, 100.0)
	_status_label.text = "Открываем поле боя… %d%%" % int(_loading_bar.value)


## Вызывается меню, если main.tscn не удалось загрузить.
func set_scene_loading_error(message: String) -> void:
	if not is_instance_valid(_error_label):
		return
	_error_label.text = message
	_error_label.visible = true
	_last_report = _build_report(message)
	_copy_button.text = "Скопировать отчёт"
	_copy_button.visible = true
	_set_retry("start")


# ========================= ИНТЕРФЕЙС =========================

func _build_interface() -> void:
	var backdrop := ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = COLOR_BG_SCREEN
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_right", 36)
	margin.add_theme_constant_override("margin_bottom", 20)
	add_child(margin)

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 28)
	margin.add_child(columns)

	# ---- Левая колонка: карта строится постепенно (см. aldmark_kingdom_map.gd) ----
	_map_view = KingdomMapScript.new()
	_map_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_view.size_flags_stretch_ratio = 1.4
	_map_view.custom_minimum_size = Vector2(340.0, 380.0)
	columns.add_child(_map_view)

	# ---- Правая колонка ----
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(400.0, 0.0)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 0.8
	right.add_theme_constant_override("separation", 8)
	columns.add_child(right)

	var top_spacer := Control.new()
	top_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top_spacer.size_flags_stretch_ratio = 0.6
	right.add_child(top_spacer)

	_add_logo(right)
	right.add_child(_gap(10.0))

	var map_size_index := clampi(int(settings.get("map_size", 0)), 0, MAP_SIZE_NAMES.size() - 1)
	right.add_child(_make_label("НОВАЯ ПАРТИЯ", 12, Color(COLOR_INK, 0.65)))
	right.add_child(_make_label("Киевская земля, размер %s" % MAP_SIZE_NAMES[map_size_index], 26, COLOR_INK))
	var difficulty_index := clampi(int(settings.get("difficulty", 1)), 0, DIFFICULTY_NAMES.size() - 1)
	right.add_child(_make_label(DIFFICULTY_NAMES[difficulty_index], 12, Color(COLOR_INK, 0.6)))

	_status_label = _make_label("Подготавливаем карту королевства…", 13, Color(COLOR_INK, 0.75))
	right.add_child(_status_label)
	right.add_child(_gap(14.0))

	# Чек-лист этапов
	var list_center := CenterContainer.new()
	right.add_child(list_center)
	var stages := VBoxContainer.new()
	stages.add_theme_constant_override("separation", 7)
	list_center.add_child(stages)
	for index in STAGE_NAMES.size():
		_add_stage_row(stages, index)

	_shader_note = _make_label("только при первом запуске — это может занять минуту", 10, Color(COLOR_INK, 0.5))
	_shader_note.visible = false
	right.add_child(_shader_note)

	_error_label = Label.new()
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_error_label.add_theme_font_size_override("font_size", 12)
	_error_label.add_theme_color_override("font_color", Color(0.62, 0.1, 0.06))
	_error_label.visible = false
	right.add_child(_error_label)

	_copy_button = _make_parchment_button("Скопировать отчёт")
	_copy_button.custom_minimum_size = Vector2(200.0, 34.0)
	_copy_button.add_theme_font_size_override("font_size", 12)
	_copy_button.visible = false
	_copy_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_copy_button.pressed.connect(_copy_report)
	right.add_child(_copy_button)

	right.add_child(_gap(12.0))

	# Подсказки обучения + кнопка
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 20)
	right.add_child(actions)

	_tutorial_toggle = CheckBox.new()
	_tutorial_toggle.text = "Подсказки обучения"
	_tutorial_toggle.button_pressed = bool(settings.get("tutorial", true))
	_tutorial_toggle.add_theme_font_size_override("font_size", 13)
	for color_name in ["font_color", "font_hover_color", "font_pressed_color",
			"font_hover_pressed_color", "font_focus_color", "font_disabled_color"]:
		_tutorial_toggle.add_theme_color_override(color_name, COLOR_INK)
	for style_name in ["normal", "pressed", "hover", "hover_pressed", "disabled", "focus"]:
		_tutorial_toggle.add_theme_stylebox_override(style_name, StyleBoxEmpty.new())
	var box_on := _checkbox_texture(true)
	var box_off := _checkbox_texture(false)
	_tutorial_toggle.add_theme_icon_override("checked", box_on)
	_tutorial_toggle.add_theme_icon_override("checked_disabled", box_on)
	_tutorial_toggle.add_theme_icon_override("unchecked", box_off)
	_tutorial_toggle.add_theme_icon_override("unchecked_disabled", box_off)
	_tutorial_toggle.add_theme_constant_override("h_separation", 10)
	_tutorial_toggle.toggled.connect(func(enabled: bool) -> void:
		settings["tutorial"] = enabled
	)
	actions.add_child(_tutorial_toggle)

	_start_button = _make_parchment_button("Продолжить")
	_start_button.custom_minimum_size = Vector2(170.0, 44.0)
	_start_button.disabled = true
	_start_button.pressed.connect(_on_start_pressed)
	actions.add_child(_start_button)

	_loading_bar = ProgressBar.new()
	_loading_bar.visible = false
	_loading_bar.show_percentage = false
	_loading_bar.custom_minimum_size = Vector2(0.0, 10.0)
	right.add_child(_loading_bar)

	var bottom_spacer := Control.new()
	bottom_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(bottom_spacer)

	# Совет
	var rule := ColorRect.new()
	rule.color = Color(COLOR_INK, 0.22)
	rule.custom_minimum_size = Vector2(0.0, 1.0)
	right.add_child(rule)

	var advice_row := HBoxContainer.new()
	advice_row.alignment = BoxContainer.ALIGNMENT_CENTER
	advice_row.add_theme_constant_override("separation", 12)
	right.add_child(advice_row)
	var advice_title := Label.new()
	advice_title.text = "СОВЕТ"
	advice_title.add_theme_font_size_override("font_size", 10)
	advice_title.add_theme_color_override("font_color", Color(COLOR_INK, 0.6))
	advice_row.add_child(advice_title)
	_tip_label = Label.new()
	_tip_label.custom_minimum_size = Vector2(300.0, 40.0)
	_tip_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_tip_label.add_theme_font_size_override("font_size", 12)
	_tip_label.add_theme_color_override("font_color", Color(COLOR_INK, 0.85))
	advice_row.add_child(_tip_label)
	_set_random_tip()

	# Версия сборки
	var version := Label.new()
	version.text = "v%s" % str(ProjectSettings.get_setting("application/config/version", "0"))
	version.add_theme_font_size_override("font_size", 10)
	version.add_theme_color_override("font_color", Color(COLOR_INK, 0.4))
	version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	version.offset_left = -90.0
	version.offset_top = -24.0
	version.offset_right = -16.0
	version.offset_bottom = -8.0
	version.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(version)


func _checkbox_texture(checked: bool) -> ImageTexture:
	var side := 18
	var image := Image.create(side, side, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	for y in range(1, side - 1):
		for x in range(1, side - 1):
			var on_border := x < 3 or y < 3 or x >= side - 3 or y >= side - 3
			if checked or on_border:
				image.set_pixel(x, y, COLOR_INK)
	if checked:
		var points := [Vector2(4.5, 9.0), Vector2(7.5, 12.5), Vector2(13.5, 5.0)]
		for segment in 2:
			var from_point: Vector2 = points[segment]
			var to_point: Vector2 = points[segment + 1]
			var steps := int(from_point.distance_to(to_point) * 3.0)
			for step in steps + 1:
				var point := from_point.lerp(to_point, float(step) / float(maxi(steps, 1)))
				for dx in 2:
					for dy in 2:
						image.set_pixel(int(point.x) + dx, int(point.y) + dy, Color("#f4e8d0"))
	return ImageTexture.create_from_image(image)


func _gap(height: float) -> Control:
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0.0, height)
	return gap


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func _add_logo(parent: Control) -> void:
	var font: FontFile = PixelThemeScript.bitmap_font("lg_gold")
	var holder := VBoxContainer.new()
	holder.alignment = BoxContainer.ALIGNMENT_CENTER
	holder.add_theme_constant_override("separation", -6)
	parent.add_child(holder)

	var line1 := HBoxContainer.new()
	line1.alignment = BoxContainer.ALIGNMENT_CENTER
	line1.add_theme_constant_override("separation", -4)
	holder.add_child(line1)

	var initial := Label.new()
	initial.text = "K"
	initial.add_theme_font_override("font", font)
	initial.add_theme_font_size_override("font_size", 84)
	initial.add_theme_color_override("font_color", COLOR_ACCENT)
	initial.add_theme_constant_override("outline_size", 3)
	initial.add_theme_color_override("font_outline_color", COLOR_INK)
	line1.add_child(initial)

	var rest := Label.new()
	rest.text = "YIV"
	rest.add_theme_font_override("font", font)
	rest.add_theme_font_size_override("font_size", 58)
	rest.add_theme_color_override("font_color", COLOR_INK)
	line1.add_child(rest)

	var line2 := Label.new()
	line2.text = "WILL OF THE PRINCE"
	line2.add_theme_font_override("font", font)
	line2.add_theme_font_size_override("font_size", 22)
	line2.add_theme_color_override("font_color", COLOR_INK)
	line2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	holder.add_child(line2)


func _add_stage_row(parent: VBoxContainer, index: int) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)

	var indicator: Control = StageIndicatorScript.new()
	row.add_child(indicator)

	var label := Label.new()
	label.text = STAGE_NAMES[index]
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", Color(COLOR_INK, 0.5))
	row.add_child(label)

	_stage_indicators.append(indicator)
	_stage_labels.append(label)
	_stage_states.append(0)


## state: 0 — ожидает, 1 — идёт, 2 — готово.
func _set_stage_state(index: int, state: int) -> void:
	if index < 0 or index >= _stage_states.size():
		return
	_stage_states[index] = state
	if state == 2:
		_done_stages = maxi(_done_stages, index + 1)
	var indicator := _stage_indicators[index]
	indicator.set("state", state)
	indicator.queue_redraw()
	var label := _stage_labels[index]
	match state:
		2:
			label.add_theme_color_override("font_color", COLOR_INK)
		1:
			label.add_theme_color_override("font_color", COLOR_ACCENT)
		_:
			label.add_theme_color_override("font_color", Color(COLOR_INK, 0.5))


func _reset_stage_rows() -> void:
	for index in _stage_states.size():
		_set_stage_state(index, 0)
	_shader_note.visible = false
	_loading_bar.visible = false


func _make_parchment_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", 16)
	PixelThemeScript.apply_button_skin(button, "cream")
	# apply_button_skin красит текст в светлый — на кремовой кнопке нужен тёмный.
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(color_name, COLOR_INK)
	button.add_theme_color_override("font_disabled_color", Color(COLOR_INK, 0.45))
	button.add_theme_color_override("font_outline_color", Color(1.0, 1.0, 1.0, 0.0))
	return button


func _set_random_tip() -> void:
	if _tip_label == null:
		return
	var pool: Array = TIPS_BASIC if bool(settings.get("tutorial", true)) else TIPS_ADVANCED
	if randf() < 0.3:
		pool = TIPS_ADVANCED if pool == TIPS_BASIC else TIPS_BASIC  # иногда — из другой копилки
	var index := randi() % pool.size()
	if pool.size() > 1 and index == _last_tip_index:
		index = (index + 1) % pool.size()
	_last_tip_index = index
	_tip_label.text = "«%s»" % pool[index]


# ========================= СХЕМА =========================

## Карта строится по времени, но не обгоняет данные генерации и догоняет реальную загрузку:
## медленный ход ~9 с, ускорение, если реальный прогресс впереди, и быстрое завершение после готовности.
func _advance_map_build(delta: float) -> void:
	if not is_instance_valid(_map_view) or _build_progress >= 1.0:
		return
	var limit: float = _map_view.call("max_progress")
	var real := float(_done_stages) / float(STAGE_NAMES.size())
	var target := 1.0 if _load_finished else minf(1.0, real * 1.15)
	var speed := 0.11 + maxf(0.0, target - _build_progress) * 1.4
	if _load_finished:
		speed += 1.2
	var next := minf(minf(_build_progress + speed * delta, 1.0), limit)
	if next > _build_progress:
		_build_progress = next
		_map_view.call("set_build_progress", next)


func _refresh_map(completed_stage: int) -> void:
	if is_instance_valid(_map_view) and world_map != null:
		_map_view.call("refresh", world_map, completed_stage)
		if completed_stage < 0:
			_map_view.call("set_build_progress", 0.0)


# ========================= ГЕНЕРАЦИЯ =========================

func _run_generation() -> void:
	if _is_generating:
		return
	_is_generating = true
	_ready_to_start = false
	_generation_start_time = Time.get_ticks_msec()
	_reset_stage_rows()
	_done_stages = 0
	_build_progress = 0.0
	_load_finished = false

	var map_size_index := clampi(int(settings.get("map_size", 0)), 0, MAP_SIZES.size() - 1)
	var dimensions: Vector2i = MAP_SIZES[map_size_index]
	_seed = int(settings.get("seed", 0))
	if _seed == 0:
		_seed = randi_range(1, 2147483646)
	settings["seed"] = _seed

	world_map = WorldMapScript.new()
	world_map.begin_generation(dimensions.x, dimensions.y, _seed)
	_refresh_map(-1)
	GameLogger.info("Запуск генерации карты", "ui/loading",
			{"seed": _seed, "size": "%dx%d" % [dimensions.x, dimensions.y]})

	for ui_stage in STAGE_NAMES.size():
		_set_current_stage(ui_stage)
		if not await _next_frame():
			return
		var ok := true
		match ui_stage:
			4:
				ok = _check_garrison()
			5:
				ok = await _prepare_battlefield()
			6:
				ok = await _compile_shaders()
			_:
				ok = await _run_world_stages(ui_stage)
		if not ok:
			_is_generating = false
			return
		_set_stage_state(ui_stage, 2)

	_finish_loading()


func _run_world_stages(ui_stage: int) -> bool:
	for generation_stage in STAGE_PLAN[ui_stage]:
		if not world_map.generate_stage(generation_stage):
			_show_generation_error(
					"Генерация карты остановилась на этапе %d. Подробности — в логе." % generation_stage)
			return false
		_refresh_map(generation_stage)
		if not await _next_frame():
			return false
	return true


func _check_garrison() -> bool:
	if world_map.castle_wall_vertices().is_empty():
		_show_generation_error("Крепость не имеет вершин стен.")
		return false
	if world_map.towers.is_empty():
		_show_generation_error("Крепость не содержит башен.")
		return false
	if world_map.gate_cells.size() < 2:
		_show_generation_error("Ворота не сгенерированы.")
		return false
	if world_map.buildings.is_empty():
		_show_generation_error("Внутри замка нет зданий.")
		return false
	return true


func _prepare_battlefield() -> bool:
	if not world_map.generate_stage(6):
		_show_generation_error("Валидатор карты не завершил проверку.")
		return false
	_refresh_map(6)
	if not await _next_frame():
		return false
	_generate_procedural_houses()
	return await _preload_game_scene()


func _compile_shaders() -> bool:
	_shader_note.visible = true
	# У Godot нет сигнала прогресса компиляции шейдеров — ждём пару отрисованных кадров.
	await RenderingServer.frame_post_draw
	if not is_inside_tree():
		return false
	await RenderingServer.frame_post_draw
	_shader_note.visible = false
	return is_inside_tree()


func _next_frame() -> bool:
	if not is_inside_tree():
		return false
	await get_tree().process_frame
	return is_inside_tree()


func _set_current_stage(index: int) -> void:
	_current_stage = index
	_set_stage_state(index, 1)
	var percent := int(round(float(_done_stages) / float(STAGE_NAMES.size()) * 100.0))
	_status_label.text = "%s · %d%%" % [STAGE_NAMES[index], percent]


func _finish_loading() -> void:
	_status_label.text = "поле боя готово"
	_load_finished = true
	Sfx.play("ui_open_panel")
	_ready_to_start = true
	_retry_kind = ""
	_start_button.text = "Продолжить"
	_start_button.disabled = false
	_is_generating = false
	GameLogger.perf("Экран загрузки готов к старту", "ui/loading", {
		"total_ms": Time.get_ticks_msec() - _generation_start_time,
		"seed": _seed,
	})


func _show_generation_error(message: String) -> void:
	_is_generating = false
	GameLogger.error(message, "ui/loading", {"stage": _current_stage, "seed": _seed})
	push_error("Загрузка: %s (этап %d, сид %d)" % [message, _current_stage, _seed])
	# Некоторые сиды дают замок без места для ворот — тогда пробуем новую карту сами.
	# Для продолжения сохранения сид менять нельзя.
	if int(settings.get("continue_slot", 0)) == 0 and _auto_retries < MAX_AUTO_RETRIES:
		_auto_retries += 1
		settings["seed"] = 0
		_status_label.text = "Пробуем другую карту… (%d)" % _auto_retries
		call_deferred("_run_generation")
		return
	_error_label.text = message
	_error_label.visible = true
	_status_label.text = "Не удалось подготовить новую партию"
	for index in _stage_states.size():
		if _stage_states[index] == 1:
			_set_stage_state(index, 0)
	_error_label.text = "%s\n(этап %d, сид %d)" % [message, _current_stage, _seed]
	_last_report = _build_report(message)
	_copy_button.text = "Скопировать отчёт"
	_copy_button.visible = true
	_set_retry("generate")


## Текст для сообщения об ошибке: версия, этап, сид, настройки, система.
func _build_report(message: String) -> String:
	var lines := PackedStringArray([
		"Kyiv: Will of the Prince — отчёт о загрузке",
		"Версия сборки: %s" % str(ProjectSettings.get_setting("application/config/version", "?")),
		"Ошибка: %s" % message,
		"Этап: %d (%s)" % [_current_stage, STAGE_NAMES[clampi(_current_stage, 0, STAGE_NAMES.size() - 1)]],
		"Сид: %d, автоповторов: %d" % [_seed, _auto_retries],
		"Размер карты: %d, сложность: %d" % [int(settings.get("map_size", 0)), int(settings.get("difficulty", 1))],
		"Система: %s, Godot %s" % [OS.get_name(), str(Engine.get_version_info().get("string", "?"))],
		"Лог: user://logs/latest.log",
	])
	return "\n".join(lines)


func _copy_report() -> void:
	DisplayServer.clipboard_set(_last_report)
	_copy_button.text = "Скопировано"


func _set_retry(kind: String) -> void:
	_retry_kind = kind
	_ready_to_start = true
	_start_button.disabled = false
	_start_button.text = "Повторить"
	_tutorial_toggle.disabled = false


# ========================= ДОМА И ПРЕДЗАГРУЗКА =========================

func _generate_procedural_houses() -> void:
	if is_instance_valid(_procedural_houses):
		_procedural_houses.queue_free()
	_procedural_houses = Node2D.new()
	_procedural_houses.name = "PreparedProceduralHouses"
	_procedural_houses.set_script(ProceduralHouseGeneratorScript)
	_procedural_houses.visible = false
	add_child(_procedural_houses)
	var layout: Dictionary = ProceduralHouseGeneratorScript.sectors_for_map(world_map)
	_procedural_houses.call("generate", world_map, layout["sectors"], 30,
			world_map.seed_value, layout["sector_ids"])


func take_procedural_houses() -> Node2D:
	if not is_instance_valid(_procedural_houses):
		return null
	if _procedural_houses.get_parent() == self:
		remove_child(_procedural_houses)
	return _procedural_houses


func _preload_game_scene() -> bool:
	var request_error := ResourceLoader.load_threaded_request(MAIN_SCENE_PATH)
	if request_error != OK:
		var current_status := ResourceLoader.load_threaded_get_status(MAIN_SCENE_PATH)
		if current_status != ResourceLoader.THREAD_LOAD_IN_PROGRESS \
				and current_status != ResourceLoader.THREAD_LOAD_LOADED:
			_show_generation_error(
					"Не удалось начать предварительную загрузку поля боя (%d)." % request_error)
			return false

	_loading_bar.visible = true
	_loading_bar.value = 0.0
	while true:
		var progress: Array = []
		var status := ResourceLoader.load_threaded_get_status(MAIN_SCENE_PATH, progress)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			var packed_scene := ResourceLoader.load_threaded_get(MAIN_SCENE_PATH)
			if not packed_scene is PackedScene:
				_show_generation_error("Загруженные ресурсы игры повреждены.")
				return false
			settings["packed_game_scene"] = packed_scene
			_loading_bar.value = 100.0
			_loading_bar.visible = false
			return true
		if status != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_show_generation_error("Предварительная загрузка поля боя завершилась ошибкой.")
			return false
		if not progress.is_empty():
			_loading_bar.value = clampf(float(progress[0]) * 100.0, 0.0, 100.0)
		if not await _next_frame():
			return false
	return false


# ========================= СТАРТ / ПОВТОР =========================

func _on_start_pressed() -> void:
	match _retry_kind:
		"generate":
			_copy_button.visible = false
			_auto_retries = 0
			if int(settings.get("continue_slot", 0)) == 0:
				settings["seed"] = 0
			_error_label.visible = false
			_retry_kind = ""
			_start_button.disabled = true
			_start_button.text = "Продолжить"
			_run_generation()
		"start":
			_copy_button.visible = false
			_error_label.visible = false
			_retry_kind = ""
			_start_game()
		_:
			_start_game()


func _start_game() -> void:
	if not _ready_to_start:
		return
	_ready_to_start = false
	_start_button.disabled = true
	_tutorial_toggle.disabled = true
	_status_label.text = "Открываем поле боя…"
	var start_settings := settings.duplicate()
	start_settings["procedural_houses_node"] = take_procedural_houses()
	start_requested.emit(world_map, start_settings)
	GameLogger.info("Запуск игры из экрана загрузки", "ui/loading", {"seed": _seed})
