@tool
extends Control

const PixelThemeScript = preload("res://scripts/pixel_art_theme.gd")
const ProfileSelectScreenScript = preload("res://scripts/profile_select_screen.gd")
const AldmarkLoadingScreenScript = preload("res://scripts/aldmark_loading_screen.gd")
const StartupSplashScript = preload("res://scripts/startup_splash.gd")
const MenuBackgroundScript = preload("res://scripts/menu_background.gd")
const SaveManagerScript = preload("res://scripts/save_manager.gd")
const SettingsScreenScript = preload("res://scripts/settings_screen.gd")
const MAIN_MENU_BUTTON_PATH := "MainPanel/Margin/Layout/ButtonGroup/GroupMargin/ButtonsLayout/"
const MAIN_SCENE_PATH := "res://scenes/main.tscn"
## Если загрузка не сдвигается дольше этого времени — сообщаем об ошибке,
## а не оставляем игрока с «намертво» зависшим прогресс-баром.
const LOAD_STALL_TIMEOUT_MS := 60000
const DAY_CYCLE_SECONDS := 180.0
const MENU_SCENE_SIZE := Vector2(384.0, 216.0)
static var pending_config: Dictionary = {}

var slot_panel: PanelContainer
var setup_panel: PanelContainer
var main_panel: PanelContainer
var profile_screen: Control
var settings_screen: Control
var new_game_load_screen: Control
var modal_shade: ColorRect
var difficulty_button: OptionButton
var size_button: OptionButton
var slot_button: OptionButton
var tutorial_check: CheckButton
var fast_resources_check: CheckButton
var campaign_check: CheckButton
var waves_check: OptionButton
var day_clock_label: Label
var loading_overlay: Control
var loading_progress: ProgressBar
var loading_status_label: Label
var loading_error_label: Label
var loading_back_button: Button
var castle_layer: Node2D
var menu_background: Control
var sky_elapsed := 80.0
var sky_redraw_timer := 0.0
var pending_slot_load := 0
var scene_loading := false
var scene_load_finishing := false
var _profile_name_for_new_game := ""
var _profile_name_is_valid := false
var _return_to_profiles_from_setup := false
var _load_start_ms := 0
var _load_last_change_ms := 0
var _load_last_value := -1.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = PixelThemeScript.create_theme()
	_apply_menu_theme()
	clip_contents = true
	castle_layer = get_node("CastleLayer")
	menu_background = MenuBackgroundScript.new()
	menu_background.name = "LayeredMenuBackground"
	add_child(menu_background)
	move_child(menu_background, 0)
	castle_layer.hide()
	menu_background.call("set_cycle_phase", sky_elapsed / DAY_CYCLE_SECONDS)
	main_panel = get_node("MainPanel")
	PixelThemeScript.apply_button_skin(
			get_node(MAIN_MENU_BUTTON_PATH + "NewGameButton") as Button, "wood")
	var load_game_button := get_node(MAIN_MENU_BUTTON_PATH + "LoadGameButton") as Button
	load_game_button.hide()
	PixelThemeScript.apply_button_skin(
			get_node(MAIN_MENU_BUTTON_PATH + "ExitButton") as Button, "red")
	modal_shade = get_node("ModalShade")
	day_clock_label = get_node("MainPanel/Margin/Layout/DayClockLabel")
	# Фон теперь — картина, смены времени суток нет, поэтому часы скрыты.
	day_clock_label.hide()
	loading_overlay = get_node("LoadingOverlay")
	loading_progress = get_node("LoadingOverlay/Center/LoadingPanel/Margin/Layout/ProgressBar")
	loading_status_label = get_node("LoadingOverlay/Center/LoadingPanel/Margin/Layout/StatusLabel")
	loading_error_label = get_node("LoadingOverlay/Center/LoadingPanel/Margin/Layout/ErrorLabel")
	loading_back_button = get_node("LoadingOverlay/Center/LoadingPanel/Margin/Layout/BackButton")
	slot_panel = get_node("SlotsPanel")
	setup_panel = get_node("SetupPanel")
	difficulty_button = (
		get_node("SetupPanel/Margin/Layout/OptionsScroll/Options/DifficultyRow/Difficulty")
		as OptionButton
	)
	size_button = (
		get_node("SetupPanel/Margin/Layout/OptionsScroll/Options/MapSizeRow/MapSize")
		as OptionButton
	)
	slot_button = (
		get_node("SetupPanel/Margin/Layout/OptionsScroll/Options/SaveSlotRow/SaveSlot")
		as OptionButton
	)
	waves_check = (
		get_node("SetupPanel/Margin/Layout/OptionsScroll/Options/WavesRow/Waves") as OptionButton
	)
	tutorial_check = (
		get_node("SetupPanel/Margin/Layout/OptionsScroll/Options/Tutorial") as CheckButton
	)
	fast_resources_check = (
		get_node("SetupPanel/Margin/Layout/OptionsScroll/Options/FastResources") as CheckButton
	)
	campaign_check = (
		get_node("SetupPanel/Margin/Layout/OptionsScroll/Options/Campaign") as CheckButton
	)
	_populate_setup_options()
	profile_screen = ProfileSelectScreenScript.new()
	profile_screen.name = "ProfileSelectScreen"
	profile_screen.z_index = 10
	add_child(profile_screen)
	profile_screen.hide()
	profile_screen.connect(&"cancelled", _close_profile_select)
	profile_screen.connect(&"profile_started", _start_profile_game)
	profile_screen.connect(&"profile_continue_requested", _continue_profile_game)
	profile_screen.connect(&"settings_requested", _open_profile_settings)
	profile_screen.connect(&"feedback_requested", _show_feedback_unavailable)
	profile_screen.connect(&"exit_requested", quit_game)
	if Engine.is_editor_hint():
		_fit_castle_layer()
		_update_castle_tint()
		_update_day_clock()
		_layout_dialogs()
		return

	Sfx.music_for("menu")
	for slot in range(1, 4):
		var slot_row := get_node("SlotsPanel/Margin/Layout/Scroll/SlotRows/Slot%d" % slot)
		slot_row.get_node("LoadButton").pressed.connect(load_slot.bind(slot))
		slot_row.get_node("DeleteButton").pressed.connect(delete_slot.bind(slot))
	get_node("SlotsPanel/Margin/Layout/BackButton").pressed.connect(_close_dialogs)
	get_node("SetupPanel/Margin/Layout/Actions/StartButton").pressed.connect(confirm_new_game)
	get_node("SetupPanel/Margin/Layout/Actions/BackButton").pressed.connect(_close_dialogs)
	loading_back_button.pressed.connect(_cancel_scene_loading)
	var new_game_button := get_node(MAIN_MENU_BUTTON_PATH + "NewGameButton") as Button
	var exit_button := get_node(MAIN_MENU_BUTTON_PATH + "ExitButton") as Button
	new_game_button.pressed.connect(start_new_game)
	exit_button.pressed.connect(quit_game)
	get_viewport().size_changed.connect(_layout_dialogs)
	get_viewport().size_changed.connect(_fit_castle_layer)
	_layout_dialogs()
	_fit_castle_layer()
	_update_day_clock()
	GameLogger.info("Главное меню инициализировано", "menu")
	StartupSplashScript.show_once(self)


func _populate_setup_options() -> void:
	for value in ["Обучающая", "Стандартная", "Тяжёлая", "Экстремальная"]:
		difficulty_button.add_item(value)
	for value in ["Малая", "Средняя", "Большая"]:
		size_button.add_item(value)
	for value in ["Слот 1", "Слот 2", "Слот 3"]:
		slot_button.add_item(value)
	for value in ["5", "7", "10", "Без лимита"]:
		waves_check.add_item(value)


func _process(delta: float) -> void:
	sky_elapsed = fposmod(sky_elapsed + delta, DAY_CYCLE_SECONDS)
	sky_redraw_timer -= delta
	if sky_redraw_timer <= 0.0:
		sky_redraw_timer = 0.04
		menu_background.call("set_cycle_phase", sky_elapsed / DAY_CYCLE_SECONDS)
		queue_redraw()
		_update_day_clock()
	if scene_loading:
		_poll_scene_loading()


func _draw() -> void:
	pass


func _draw_menu_backdrop() -> void:
	var viewport_size := get_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	var scale_x := viewport_size.x / MENU_SCENE_SIZE.x
	var scale_y := viewport_size.y / MENU_SCENE_SIZE.y
	var phase := sky_elapsed / DAY_CYCLE_SECONDS
	var sky_tints: Array[Color] = [
		Color(1.0, 0.7, 0.64),
		Color(0.68, 0.84, 1.0),
		Color(1.0, 0.55, 0.36),
		Color(0.25, 0.32, 0.62),
		Color(1.0, 0.7, 0.64)
	]
	var tint_position := phase * 4.0
	var tint_segment := mini(3, floori(tint_position))
	var sky_tint := sky_tints[tint_segment].lerp(
		sky_tints[tint_segment + 1], tint_position - float(tint_segment)
	)
	var landscape_tint := _landscape_tint(phase)
	var night_strength := clampf(-sin(phase * TAU) * 1.5, 0.0, 1.0)
	var star_alpha := night_strength * 0.72

	_draw_tiled_menu_frame(
		"sky_tile", 0.0, MENU_SCENE_SIZE.y, sky_tint, scale_x, scale_y, viewport_size.x
	)
	_draw_menu_frame("stars", Vector2.ZERO, Color(1.0, 1.0, 1.0, star_alpha), scale_x, scale_y)
	_draw_menu_twinkles(phase, scale_x, scale_y, star_alpha)
	_draw_moon(phase, scale_x, scale_y, star_alpha)
	_draw_menu_cloud(
		"cloud/0", Vector2(100.0, 40.0), 2.1, sky_elapsed, scale_x, scale_y, landscape_tint
	)
	_draw_menu_cloud(
		"cloud/1", Vector2(20.0, 100.0), 1.2, sky_elapsed, scale_x, scale_y, landscape_tint
	)
	_draw_menu_cloud(
		"cloud/2", Vector2(180.0, 58.0), 1.7, sky_elapsed, scale_x, scale_y, landscape_tint
	)
	_draw_tiled_menu_frame(
		"hills/far", 118.0, 90.0, landscape_tint, scale_x, scale_y, viewport_size.x
	)
	_draw_tiled_menu_frame(
		"hills/mid", 136.0, 80.0, landscape_tint, scale_x, scale_y, viewport_size.x
	)
	_draw_menu_frame("pine/1", Vector2(150.0, 131.5), landscape_tint, scale_x, scale_y, 1.25)
	_draw_menu_frame("pine/0", Vector2(170.0, 141.5), landscape_tint, scale_x, scale_y, 1.25)
	_draw_menu_frame("pine/3", Vector2(190.0, 134.5), landscape_tint, scale_x, scale_y, 1.25)
	_draw_menu_frame("pine/1", Vector2(330.0, 137.5), landscape_tint, scale_x, scale_y, 1.25)
	_draw_menu_frame("pine/2", Vector2(350.0, 143.5), landscape_tint, scale_x, scale_y, 1.25)
	_draw_menu_frame("pine/0", Vector2(365.0, 145.5), landscape_tint, scale_x, scale_y, 1.25)
	_draw_tiled_menu_frame(
		"hills/near", 154.0, 60.0, landscape_tint, scale_x, scale_y, viewport_size.x
	)
	_draw_tiled_menu_frame("ground", 176.0, 40.0, landscape_tint, scale_x, scale_y, viewport_size.x)


func _landscape_tint(phase: float) -> Color:
	var daylight := maxf(0.0, sin(phase * TAU))
	var twilight := clampf(1.0 - absf(sin(phase * TAU)) * 3.0, 0.0, 1.0)
	return Color(0.46, 0.53, 0.73).lerp(Color(1.0, 0.98, 0.88), daylight).lerp(
		Color(1.0, 0.58, 0.43), twilight * 0.72
	)


func _fit_castle_layer() -> void:
	if castle_layer == null:
		return
	var viewport_size := get_viewport_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	castle_layer.scale = viewport_size / MENU_SCENE_SIZE


func _update_castle_tint() -> void:
	if castle_layer != null:
		castle_layer.modulate = _landscape_tint(sky_elapsed / DAY_CYCLE_SECONDS)


func _draw_tiled_menu_frame(
	frame_name: String,
	scene_y: float,
	scene_height: float,
	modulate: Color,
	scale_x: float,
	scale_y: float,
	viewport_width: float
) -> void:
	var texture := PixelThemeScript.frame_texture(&"menu_parts", frame_name)
	if texture == null:
		return
	var tile_width := texture.get_width() * scale_x
	if tile_width <= 0.0:
		return
	var tile_count := ceili(viewport_width / tile_width)
	for tile_index in tile_count:
		var rect := Rect2(
			float(tile_index) * tile_width, scene_y * scale_y, tile_width, scene_height * scale_y
		)
		draw_texture_rect(texture, rect, false, modulate)


func _draw_menu_frame(
	frame_name: String,
	scene_position: Vector2,
	modulate: Color,
	scale_x: float,
	scale_y: float,
	size_multiplier: float = 1.0,
	atlas_name: StringName = &"menu_parts"
) -> void:
	var texture := PixelThemeScript.frame_texture(atlas_name, frame_name)
	if texture == null:
		return
	var frame_size := texture.get_size() * size_multiplier
	var rect := Rect2(
		scene_position.x * scale_x,
		scene_position.y * scale_y,
		frame_size.x * scale_x,
		frame_size.y * scale_y
	)
	draw_texture_rect(texture, rect, false, modulate)


func _draw_menu_cloud(
	frame_name: String,
	origin: Vector2,
	drift: float,
	elapsed: float,
	scale_x: float,
	scale_y: float,
	modulate: Color
) -> void:
	var texture := PixelThemeScript.frame_texture(&"menu_parts", frame_name)
	if texture == null:
		return
	var scene_x := fposmod(origin.x + elapsed * drift, MENU_SCENE_SIZE.x)
	scene_x -= texture.get_width()
	for copy_index in 2:
		_draw_menu_frame(
			frame_name,
			Vector2(scene_x + float(copy_index) * MENU_SCENE_SIZE.x, origin.y),
			modulate,
			scale_x,
			scale_y
		)


func _draw_menu_twinkles(phase: float, scale_x: float, scale_y: float, star_alpha: float) -> void:
	var positions: Array[Vector2] = [
		Vector2(54.0, 29.0),
		Vector2(106.0, 72.0),
		Vector2(208.0, 32.0),
		Vector2(275.0, 66.0),
		Vector2(345.0, 42.0)
	]
	for index in positions.size():
		var frame := int(sky_elapsed * 3.0 + float(index)) % 4
		var twinkle_alpha := (
			star_alpha * (0.45 + 0.55 * absf(sin((phase * 4.0 + float(index) * 0.37) * PI)))
		)
		_draw_menu_frame(
			"twinkle/%d" % frame,
			positions[index],
			Color(1.0, 0.94, 0.72, twinkle_alpha),
			scale_x,
			scale_y,
			1.7
		)


func _draw_moon(phase: float, scale_x: float, scale_y: float, star_alpha: float) -> void:
	if phase < 0.5 or star_alpha <= 0.01:
		return
	var night_progress := (phase - 0.5) * 2.0
	var moon_position := Vector2(
		26.0 + night_progress * 318.0, 46.0 - sin(night_progress * PI) * 31.0
	)
	var moon_alpha := clampf(star_alpha * 1.7, 0.0, 1.0)
	_draw_menu_frame(
		"moon", moon_position, Color(1.0, 1.0, 0.91, moon_alpha), scale_x, scale_y, 0.42
	)


func _update_day_clock() -> void:
	if day_clock_label == null:
		return
	var phase := sky_elapsed / DAY_CYCLE_SECONDS
	var total_minutes := posmod(int(phase * 24.0 * 60.0) + 360, 1440)
	var hour := total_minutes / 60
	var minute := total_minutes % 60
	var phase_name := "РАССВЕТ"
	if phase >= 0.12 and phase < 0.4:
		phase_name = "ДЕНЬ"
	elif phase >= 0.4 and phase < 0.6:
		phase_name = "ЗАКАТ"
	elif phase >= 0.6 and phase < 0.9:
		phase_name = "НОЧЬ"
	day_clock_label.text = "%02d:%02d · %s" % [hour, minute, phase_name]


func _apply_menu_theme() -> void:
	for control_type in ["Button", "OptionButton"]:
		for state in ["normal", "hover", "pressed", "disabled"]:
			theme.set_stylebox(
				state,
				control_type,
				PixelThemeScript.button_style("wood", state)
			)
		theme.set_stylebox(
			"focus",
			control_type,
			PixelThemeScript.button_style("wood", "hover")
		)
		theme.set_color("font_color", control_type, PixelThemeScript.BUTTON_TEXT_COLOR)
		theme.set_color(
				"font_hover_color", control_type, PixelThemeScript.BUTTON_HOVER_TEXT_COLOR)
		theme.set_color(
				"font_pressed_color", control_type, PixelThemeScript.BUTTON_PRESSED_TEXT_COLOR)
		theme.set_color(
				"font_disabled_color", control_type, PixelThemeScript.BUTTON_DISABLED_TEXT_COLOR)
	theme.set_color("font_color", "Label", Color(1.0, 0.95, 0.84))
	theme.set_color("font_color", "CheckButton", Color(1.0, 0.95, 0.84))


func _layout_dialogs() -> void:
	var viewport_size := get_viewport_rect().size
	var available_width := maxf(1.0, viewport_size.x - 32.0)
	var available_height := maxf(1.0, viewport_size.y - 32.0)
	main_panel.custom_minimum_size = viewport_size
	main_panel.size = viewport_size
	main_panel.position = Vector2.ZERO
	var menu_button_width := maxf(92.0, minf(190.0, (viewport_size.x - 84.0) / 3.0))
	for button_name in ["NewGameButton", "ExitButton"]:
		var menu_button := get_node_or_null(MAIN_MENU_BUTTON_PATH + button_name) as Button
		if menu_button != null:
			menu_button.custom_minimum_size = Vector2(menu_button_width, 56.0)
	var load_game_button := get_node_or_null(
			MAIN_MENU_BUTTON_PATH + "LoadGameButton") as Button
	if load_game_button != null:
		load_game_button.hide()
	var slot_size := Vector2(minf(460.0, available_width), minf(300.0, available_height))
	slot_panel.custom_minimum_size = slot_size
	slot_panel.size = slot_size
	slot_panel.position = Vector2(
		maxf(16.0, (viewport_size.x - slot_panel.size.x) * 0.5),
		maxf(16.0, (viewport_size.y - slot_panel.size.y) * 0.5)
	)
	var side_margin := clampf(viewport_size.x * 0.025, 16.0, 32.0)
	var setup_width := minf(480.0, maxf(300.0, viewport_size.x * 0.38))
	var setup_height := minf(640.0, maxf(1.0, viewport_size.y - side_margin * 2.0))
	setup_width = minf(setup_width, maxf(1.0, viewport_size.x - side_margin * 2.0))
	var setup_size := Vector2(setup_width, setup_height)
	setup_panel.custom_minimum_size = setup_size
	setup_panel.size = setup_size
	setup_panel.position = Vector2(
		side_margin, maxf(12.0, (viewport_size.y - setup_panel.size.y) * 0.5)
	)


func add_menu_button(
	parent: Container, text: String, callback: Callable, primary: bool = false
) -> void:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 56 if primary else 50)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 18 if primary else 16)
	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	if primary:
		button.add_theme_color_override("font_color", Color(1.0, 0.84, 0.53))
		button.add_theme_color_override("font_hover_color", Color(1.0, 0.93, 0.7))
		button.add_theme_color_override("font_pressed_color", Color(1.0, 0.78, 0.42))
	button.pressed.connect(callback)
	parent.add_child(button)


func start_new_game() -> void:
	Sfx.play("ui_open_panel")
	_return_to_profiles_from_setup = false
	main_panel.visible = false
	modal_shade.visible = false
	slot_panel.visible = false
	setup_panel.visible = false
	profile_screen.call("clear_profile_error")
	profile_screen.show()


func _show_dialog(dialog: PanelContainer) -> void:
	profile_screen.hide()
	main_panel.visible = false
	modal_shade.visible = dialog != setup_panel
	slot_panel.visible = dialog == slot_panel
	setup_panel.visible = dialog == setup_panel


func _close_dialogs() -> void:
	Sfx.play("ui_close_panel")
	modal_shade.visible = false
	slot_panel.visible = false
	setup_panel.visible = false
	if _return_to_profiles_from_setup:
		_return_to_profiles_from_setup = false
		main_panel.visible = false
		profile_screen.show()
		return
	main_panel.visible = true


func _close_profile_select() -> void:
	Sfx.play("ui_close_panel")
	profile_screen.hide()
	modal_shade.visible = false
	slot_panel.visible = false
	setup_panel.visible = false
	main_panel.visible = true


func _start_profile_game(slot: int, profile_name: String) -> void:
	_profile_name_for_new_game = profile_name
	_profile_name_is_valid = true
	slot_button.select(clampi(slot - 1, 0, slot_button.item_count - 1))
	_return_to_profiles_from_setup = false
	profile_screen.hide()
	main_panel.visible = false
	modal_shade.visible = false
	slot_panel.visible = false
	setup_panel.visible = false
	_open_new_game_loading(slot, profile_name)


func _open_new_game_loading(slot: int, profile_name: String) -> void:
	var save_manager := SaveManagerScript.new()
	var has_previous_game := false
	for save_slot_index in range(1, 4):
		if save_manager.has_save(save_slot_index):
			has_previous_game = true
			break
	var settings := {
		"difficulty": difficulty_button.selected,
		"map_size": size_button.selected,
		"save_slot": slot,
		"wave_count": [5, 7, 10, 0][waves_check.selected],
		"tutorial": not has_previous_game,
		"fast_resources": fast_resources_check.button_pressed,
		"campaign_mode": campaign_check.button_pressed,
		"profile_name": profile_name,
		"seed": randi()
	}
	_show_profile_loading_screen(settings)


func _continue_profile_game(slot: int, profile_name: String) -> void:
	var save_manager := SaveManagerScript.new()
	var save_data := save_manager.load_game(slot)
	if save_data.is_empty():
		profile_screen.call("show_profile_error", "Сохранение не найдено.")
		return
	_profile_name_for_new_game = profile_name
	_profile_name_is_valid = true
	slot_button.select(clampi(slot - 1, 0, slot_button.item_count - 1))
	profile_screen.hide()
	main_panel.visible = false
	modal_shade.visible = false
	slot_panel.visible = false
	setup_panel.visible = false
	var victory_wave_target := int(save_data.get("victory_wave_target", 10))
	var settings := {
		"difficulty": int(save_data.get("difficulty", difficulty_button.selected)),
		"map_size": clampi(int(save_data.get("map_size", 0)), 0, 2),
		"save_slot": slot,
		"wave_count": 0 if victory_wave_target >= 999 else victory_wave_target,
		"tutorial": bool(save_data.get("tutorial", false)),
		"fast_resources": false,
		"campaign_mode": bool(save_data.get("campaign_mode", false)),
		"profile_name": profile_name,
		"seed": int(save_data.get("seed", 0)),
		"continue_slot": slot
	}
	_show_profile_loading_screen(settings)


func _show_profile_loading_screen(settings: Dictionary) -> void:
	if is_instance_valid(new_game_load_screen):
		new_game_load_screen.queue_free()
	new_game_load_screen = AldmarkLoadingScreenScript.new()
	new_game_load_screen.name = "AldmarkLoadingScreen"
	new_game_load_screen.z_index = 15
	new_game_load_screen.call("configure", settings)
	new_game_load_screen.connect(&"start_requested", _start_prepared_game)
	new_game_load_screen.connect(&"cancel_requested", _cancel_new_game_loading)
	add_child(new_game_load_screen)


func _start_prepared_game(world_map: WorldMap, settings: Dictionary) -> void:
	pending_config = settings.duplicate()
	pending_slot_load = int(settings.get("continue_slot", 0))
	pending_config.erase("continue_slot")
	pending_config["world_map"] = world_map
	pending_config["seed"] = world_map.seed_value
	var prepared_houses: Node2D = settings.get("procedural_houses_node") as Node2D
	if is_instance_valid(prepared_houses):
		var old_parent := prepared_houses.get_parent()
		if old_parent != get_tree().root:
			if old_parent != null:
				old_parent.remove_child(prepared_houses)
			get_tree().root.add_child(prepared_houses)
		prepared_houses.hide()
	_return_to_profiles_from_setup = false
	new_game_load_screen.call("set_scene_loading_progress", 0.0)
	_begin_scene_loading()


func _cancel_new_game_loading() -> void:
	scene_loading = false
	scene_load_finishing = false
	pending_slot_load = 0
	var prepared_houses: Node2D = pending_config.get(
			"procedural_houses_node") as Node2D
	if is_instance_valid(prepared_houses) \
			and prepared_houses.get_parent() == get_tree().root:
		prepared_houses.queue_free()
	pending_config.clear()
	loading_overlay.visible = false
	if is_instance_valid(new_game_load_screen):
		new_game_load_screen.queue_free()
	new_game_load_screen = null
	profile_screen.hide()
	modal_shade.visible = false
	main_panel.visible = true


func _open_profile_settings() -> void:
	_open_settings_screen()


func _open_settings_screen() -> void:
	if is_instance_valid(settings_screen):
		return
	settings_screen = SettingsScreenScript.new()
	settings_screen.name = "SettingsScreen"
	settings_screen.closed.connect(_on_settings_screen_closed)
	add_child(settings_screen)


func _on_settings_screen_closed() -> void:
	settings_screen = null


func _show_feedback_unavailable() -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "Отзыв"
	dialog.dialog_text = "Форма обратной связи не подключена в этой сборке."
	add_child(dialog)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.popup_centered()


func confirm_new_game() -> void:
	if not _profile_name_is_valid or _profile_name_for_new_game.strip_edges().length() < 2:
		_return_to_profiles_from_setup = false
		setup_panel.visible = false
		modal_shade.visible = false
		profile_screen.show()
		profile_screen.call("show_profile_error", "Сначала укажите корректное имя профиля.")
		return
	if _return_to_profiles_from_setup and not bool(profile_screen.call("save_active_profile")):
		_return_to_profiles_from_setup = false
		setup_panel.visible = false
		modal_shade.visible = false
		profile_screen.show()
		return
	if _return_to_profiles_from_setup:
		var profile_data: Dictionary = profile_screen.call("get_active_profile_data")
		_start_profile_game(int(profile_data.get("slot", 1)), str(profile_data.get("name", "")))
		return
	pending_config = {
		"difficulty": difficulty_button.selected,
		"map_size": size_button.selected,
		"save_slot": slot_button.selected + 1,
		"wave_count": [5, 7, 10, 0][waves_check.selected],
		"tutorial": tutorial_check.button_pressed,
		"fast_resources": fast_resources_check.button_pressed,
		"campaign_mode": campaign_check.button_pressed,
		"profile_name": _profile_name_for_new_game
	}
	pending_slot_load = 0
	_return_to_profiles_from_setup = false
	_begin_scene_loading()


func _begin_scene_loading() -> void:
	scene_loading = true
	scene_load_finishing = false
	_load_start_ms = Time.get_ticks_msec()
	_load_last_change_ms = _load_start_ms
	_load_last_value = -1.0
	loading_progress.value = 0.0
	loading_status_label.text = "Загружаем ресурсы и готовим поле боя..."
	loading_status_label.visible = true
	loading_error_label.visible = false
	loading_back_button.visible = false
	var prepared_loading_screen := is_instance_valid(new_game_load_screen)
	loading_overlay.visible = not prepared_loading_screen
	print("[ЗАГРУЗКА %5d мс] запрос сцены игры..." % _load_start_ms)
	var load_status := ResourceLoader.load_threaded_get_status(MAIN_SCENE_PATH)
	if (
		load_status != ResourceLoader.THREAD_LOAD_LOADED
		and load_status != ResourceLoader.THREAD_LOAD_IN_PROGRESS
	):
		var error := ResourceLoader.load_threaded_request(MAIN_SCENE_PATH)
		if error != OK:
			_show_scene_loading_error("Не удалось начать загрузку игры (код %d)." % error)


func _poll_scene_loading() -> void:
	var progress: Array = []
	var status := ResourceLoader.load_threaded_get_status(MAIN_SCENE_PATH, progress)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		if not progress.is_empty():
			var value := clampf(float(progress[0]) * 100.0, 0.0, 100.0)
			if absf(value - _load_last_value) >= 0.5:
				_load_last_value = value
				_load_last_change_ms = Time.get_ticks_msec()
				print(
					"[ЗАГРУЗКА +%5d мс] %d%%" % [Time.get_ticks_msec() - _load_start_ms, int(value)]
				)
			if is_instance_valid(new_game_load_screen):
				new_game_load_screen.call("set_scene_loading_progress", value / 100.0)
			else:
				loading_progress.value = value
		if Time.get_ticks_msec() - _load_last_change_ms > LOAD_STALL_TIMEOUT_MS:
			_show_scene_loading_error(
				(
					"Загрузка остановилась: процесс не двигается больше минуты. "
					+ "Нажмите «Назад» и попробуйте снова."
				)
			)
			push_error("Загрузка main.tscn зависла (нет прогресса > 60 с)")
		return
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		loading_progress.value = 100.0
		print(
			(
				"[ЗАГРУЗКА +%5d мс] сцена загружена, открываем игру..."
				% [Time.get_ticks_msec() - _load_start_ms]
			)
		)
		if not scene_load_finishing:
			scene_load_finishing = true
			call_deferred("_finish_scene_loading")
	else:
		_show_scene_loading_error("Не удалось загрузить игру (статус %d)." % status)


func _finish_scene_loading() -> void:
	await get_tree().process_frame
	if not scene_loading or not is_inside_tree():
		return
	var prepared_scene: Variant = pending_config.get("packed_game_scene")
	var game_scene: PackedScene
	if prepared_scene is PackedScene:
		game_scene = prepared_scene
	else:
		game_scene = ResourceLoader.load_threaded_get(MAIN_SCENE_PATH) as PackedScene
	if game_scene == null:
		_show_scene_loading_error("Файл игры загружен, но не является сценой.")
		return
	scene_loading = false
	if pending_slot_load > 0:
		var game := game_scene.instantiate()
		if game == null:
			_show_scene_loading_error("Не удалось создать игру из загруженной сцены.")
			return
		game.call_deferred("load_slot", pending_slot_load)
		pending_slot_load = 0
		get_tree().root.add_child(game)
		get_tree().current_scene.queue_free()
		get_tree().current_scene = game
		return
	print("[ЗАГРУЗКА +%5d мс] запуск игровой сцены..." % [Time.get_ticks_msec() - _load_start_ms])
	var error := get_tree().change_scene_to_packed(game_scene)
	print("[ЗАГРУЗКА +%5d мс] игровая сцена запущена" % [Time.get_ticks_msec() - _load_start_ms])
	if error != OK:
		_show_scene_loading_error("Не удалось открыть игру (код %d)." % error)


func _show_scene_loading_error(message: String) -> void:
	scene_loading = false
	scene_load_finishing = false
	if is_instance_valid(new_game_load_screen):
		new_game_load_screen.call("set_scene_loading_error", message)
		return
	loading_status_label.visible = false
	loading_error_label.text = message
	loading_error_label.visible = true
	loading_back_button.visible = true
	push_error(message)


func _cancel_scene_loading() -> void:
	if is_instance_valid(new_game_load_screen):
		_cancel_new_game_loading()
		return
	scene_loading = false
	scene_load_finishing = false
	pending_slot_load = 0
	loading_overlay.visible = false
	_close_dialogs()


func show_slots() -> void:
	Sfx.play("ui_open_panel")
	_show_dialog(slot_panel)


func load_slot(slot: int) -> void:
	var save_manager := SaveManagerScript.new()
	if save_manager.load_game(slot).is_empty():
		return
	pending_config.clear()
	pending_slot_load = slot
	_begin_scene_loading()


func delete_slot(slot: int) -> void:
	var save_manager := SaveManagerScript.new()
	save_manager.delete_game(slot)


func quit_game() -> void:
	get_tree().quit()
