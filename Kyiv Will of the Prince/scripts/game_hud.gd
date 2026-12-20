@tool
class_name GameHUD
extends CanvasLayer

const FortificationSystem = preload("res://scripts/worldgen/fortification_system.gd")
## HUD без кнопок на старте: ресурсы, фаза, лента событий, пауза (Esc).
## DEV: F3 — панель отладки, F1 — справка по горячим клавишам.

const PixelThemeScript = preload("res://scripts/pixel_art_theme.gd")
const CampaignAtlasScript = preload("res://scripts/campaign_atlas.gd")
const SettingsScreenScript = preload("res://scripts/settings_screen.gd")
const WarningLineScene = preload("res://scenes/ui/hud_warning_line.tscn")
const EXPANDED_NOTIFICATION_DURATION := 5.0
const WAVE_START_NOTIFICATION_DURATION := 5.0

var game
var status_label: Label
var resource_label: Label
var phase_label: Label
var save_bar: GridContainer
var pause_panel: PanelContainer
var settings_screen: Control
var pixel_theme: Theme
var warning_feed: VBoxContainer
var warning_panel: PanelContainer
var expanded_notification_panel: PanelContainer
var expanded_notification_title: Label
var expanded_notification_body: Label
var expanded_notification_timer: Timer
var debug_panel: PanelContainer
var debug_label: Label
var help_panel: PanelContainer
var help_scroll: ScrollContainer
var gold_value_label: Label
var food_value_label: Label
var population_value_label: Label
var wood_value_label: Label
var stone_value_label: Label
var arrows_value_label: Label
var armor_value_label: Label
var weapons_value_label: Label
var council_button: Button
var routes_button: Button
var course_status_panel: PanelContainer
var course_status_label: Label
var ruler_panel: PanelContainer
var ruler_portrait: TextureRect
var ruler_emblem: TextureRect
var ruler_name_label: Label
var ruler_title_label: Label
var ruler_opk_label: Label
var political_course_button: Button
var phase_panel: PanelContainer
var command_panel: PanelContainer
var squad_panel: PanelContainer
var resource_panel: PanelContainer
var top_bar: PanelContainer
var top_bar_scroll: ScrollContainer
var top_bar_row: HBoxContainer
var top_bar_center: HBoxContainer
var morale_bar: ProgressBar
var morale_label: Label
var fortification_bar: ProgressBar
var fortification_label: Label
var fortification_upgrade_button: Button
var opk_value_label: Label
var selection_summary_panel: PanelContainer
var selection_summary_icon: TextureRect
var selection_summary_label: Label
var gate_panel: PanelContainer
var gate_status_label: Label
var gate_hp_label: Label
var gate_open_button: Button
var gate_shut_button: Button
var gate_upgrade_button: Button
var gate_select_button: Button
var fire_command_label: Label
var gate_command_label: Label
var game_time_label: Label
var right_action_panel: PanelContainer
var right_action_layout: VBoxContainer
var right_action_dock: GridContainer
var diplomacy_button: Button
var help_button: Button
var units_button: Button
var speed_panel: PanelContainer
var pause_button: Button
var speed_buttons: Array[Button] = []
var speed_values: Array[float] = []
var wave_status_panel: PanelContainer
var wave_number_label: Label
var wave_timer_label: Label
var wave_start_alert: PanelContainer
var wave_start_alert_label: Label
var wave_alert_timer: Timer
var wave_alert_tween: Tween
var message_inbox_button: Button
var message_center_panel: PanelContainer
var message_list: VBoxContainer
var message_detail_title: Label
var message_detail_body: Label
var saved_messages_panel: PanelContainer
var saved_messages_list: VBoxContainer
var unit_roster_panel: PanelContainer
var unit_roster_list: VBoxContainer
var unit_roster_total: Label
var unit_count_labels: Dictionary = {}
var _warning_labels: Array[Button] = []
var message_history: Array[Dictionary] = []
var _next_message_id := 1
var _selected_message_id := -1
var _modal_pause_snapshot_valid := false
var _modal_previous_tree_paused := false
var _modal_previous_game_paused := false
var _modal_previous_pause_panel_visible := false
enum ContextMode { FREE, UNITS, GATE }

var context_mode := ContextMode.FREE
var _selected_squad_active_override := false
var _has_selected_squad_active_override := false
var _deployment_visibility_snapshot: Dictionary = {}

const UNIT_KIND_LABELS := {
	"shield": "Пехота со щитом",
	"archer": "Лучники",
	"pikeman": "Копейщики",
	"light_sword": "Мечники",
	"crossbow": "Арбалетчики",
	"light_cavalry": "Лёгкая конница",
	"heavy_cavalry": "Тяжёлая конница",
	"varangian": "Варяжские гридни",
	"horse_archer": "Конные лучники",
	"bogatyr": "Добрыня Никитич",
	"enemy": "Вражеский отряд",
	"enemy_infantry": "Вражеская пехота",
	"enemy_heavy": "Тяжёлая вражеская пехота",
	"enemy_archer": "Вражеские лучники",
	"enemy_spear": "Вражеские копейщики",
	"enemy_cav": "Вражеская конница",
	"enemy_champion": "Вражеский чемпион",
	"enemy_catapult": "Катапульта",
	"enemy_trebuchet": "Требушет",
	"enemy_general": "Вражеский генерал"
}


func _ready() -> void:
	if Engine.is_editor_hint():
		_apply_editor_preview()


func _apply_editor_preview() -> void:
	pixel_theme = PixelThemeScript.create_theme()
	var hud_root := get_node("HUDRoot") as Control
	hud_root.theme = pixel_theme
	for entry in [
		["GoldStat", "icon/gold"], ["FoodStat", "icon/food"],
		["PopulationStat", "icon/population"], ["ArrowsStat", "icon/arrows"],
		["ArmorStat", "icon/helmet"], ["WeaponsStat", "icon/sword"]
	]:
		var icon := get_node("HUDRoot/MainMargin/MainLayout/ResourcePanel/ResourceRow/%s/Icon" % entry[0]) as TextureRect
		if icon.texture == null:
			icon.texture = PixelThemeScript.frame_texture(&"icons", entry[1])
	var phase_icon := get_node("HUDRoot/PhasePanel/PhaseLayout/PhaseRow/PhaseIcon") as TextureRect
	if phase_icon.texture == null:
		phase_icon.texture = PixelThemeScript.frame_texture(&"icons", "icon/castle")
	var unit_icons := {
		"ShieldButton": "militia", "ArcherButton": "archer",
		"PikemanButton": "spearman", "LightSwordButton": "swordsman",
		"CrossbowButton": "crossbowman", "LightCavalryButton": "light_cavalry",
		"HeavyCavalryButton": "heavy_cavalry", "VarangianButton": "swordsman",
		"HorseArcherButton": "light_cavalry", "BogatyrButton": "heavy_cavalry"
	}
	for button_name in unit_icons:
		var button := get_node("HUDRoot/SquadPanel/UnitBar/" + button_name) as Button
		if button.icon == null:
			button.icon = PixelThemeScript.frame_texture(
					&"icons", "portrait/%s" % unit_icons[button_name])
	var gate_button := get_node(
			"HUDRoot/SquadPanel/UnitBar/GateSelectButton") as Button
	if gate_button.icon == null:
		gate_button.icon = PixelThemeScript.frame_texture(&"icons", "icon/castle")
	var command_frames := [
		["HoldCommand", "defend"], ["AttackCommand", "attack"],
		["RangeCommand", "defend"], ["TightCommand", "gather"],
		["LineCommand", "scatter"], ["WallCommand", "defend"],
		["DismountCommand", "scatter"], ["GateCommand", "defend"]
	]
	for entry in command_frames:
		var button := get_node("HUDRoot/CommandPanel/CommandBar/%s/Button" % entry[0]) as TextureButton
		var frame_prefix := "cmd/%s/rect/brown/" % entry[1]
		if button.texture_normal == null:
			button.texture_normal = PixelThemeScript.frame_texture(
					&"game_buttons", frame_prefix + "normal")
		if button.texture_hover == null:
			button.texture_hover = PixelThemeScript.frame_texture(
					&"game_buttons", frame_prefix + "hover")
		if button.texture_pressed == null:
			button.texture_pressed = PixelThemeScript.frame_texture(
					&"game_buttons", frame_prefix + "pressed")
		if button.texture_disabled == null:
			button.texture_disabled = PixelThemeScript.frame_texture(
					&"game_buttons", frame_prefix + "disabled")
		PixelThemeScript.apply_texture_button_skin(button,
				PixelThemeScript.frame_texture(
						&"game_buttons", "icon/%s/dark" % entry[1]))
	var icon_buttons := {
		"RoutesButton": "icon/map",
		"HelpButton": "icon/help",
		"UnitsButton": "icon/population",
		"CouncilButton": "icon/castle",
		"MessageInboxButton": "icon/scroll",
		"PauseButton": "icon/pause",
		"SaveSlot1": "icon/save", "SaveSlot2": "icon/save", "SaveSlot3": "icon/save",
		"LoadSlot1": "icon/load", "LoadSlot2": "icon/load", "LoadSlot3": "icon/load"
	}
	for button_path in icon_buttons:
		var button: Button
		if button_path in [
			"RoutesButton", "HelpButton", "UnitsButton", "CouncilButton",
			"MessageInboxButton"
		]:
			button = get_node("HUDRoot/RightActionPanel/RightActionDock/" + button_path) as Button
		elif button_path.begins_with("Save") or button_path.begins_with("Load"):
			button = get_node("HUDRoot/SaveBar/" + button_path) as Button
		elif button_path == "PauseButton":
			button = get_node("HUDRoot/SpeedPanel/SpeedLayout/SpeedRow/PauseButton") as Button
		if button.icon == null:
			button.icon = PixelThemeScript.frame_texture(&"icons", icon_buttons[button_path])
		PixelThemeScript.apply_square_button_skin(button)
	for entry in [
		["ContinueButton", "icon/play"], ["RoutesButton", "icon/trade"],
		["SaveButton", "icon/save"], ["RestartButton", "icon/battle"]
	]:
		var button := get_node("HUDRoot/PausePanel/Layout/" + entry[0]) as Button
		if button.icon == null:
			button.icon = PixelThemeScript.frame_texture(&"icons", entry[1])


func setup(game_node: Node, _commands) -> void:
	game = game_node
	process_mode = Node.PROCESS_MODE_ALWAYS
	pixel_theme = PixelThemeScript.create_theme()
	_build()


func set_initial_deployment_mode(enabled: bool) -> void:
	if enabled:
		if _deployment_visibility_snapshot.is_empty():
			_deployment_visibility_snapshot = {
				"command_panel": command_panel.visible,
				"squad_panel": squad_panel.visible,
				"right_action_panel": right_action_panel.visible,
				"save_bar": save_bar.visible,
				"speed_panel": speed_panel.visible,
				"top_bar": top_bar.visible,
			}
		command_panel.hide()
		squad_panel.hide()
		right_action_panel.hide()
		save_bar.hide()
		speed_panel.hide()
		top_bar.hide()
		for panel in [
			pause_panel, warning_panel, expanded_notification_panel,
			message_center_panel, saved_messages_panel, unit_roster_panel,
			help_panel, debug_panel
		]:
			if panel != null:
				panel.hide()
		_hide_wave_start_notification()
	else:
		if _deployment_visibility_snapshot.is_empty():
			return
		command_panel.visible = bool(_deployment_visibility_snapshot["command_panel"])
		squad_panel.visible = bool(_deployment_visibility_snapshot["squad_panel"])
		right_action_panel.visible = bool(
				_deployment_visibility_snapshot["right_action_panel"])
		save_bar.visible = bool(_deployment_visibility_snapshot["save_bar"])
		speed_panel.visible = bool(_deployment_visibility_snapshot["speed_panel"])
		top_bar.visible = bool(_deployment_visibility_snapshot["top_bar"])
		_deployment_visibility_snapshot.clear()
	_layout_overlays()


func set_selected_squad_active(active: bool) -> void:
	_selected_squad_active_override = active
	_has_selected_squad_active_override = true
	_refresh_context_panel()


func update_gate_context() -> void:
	_refresh_context_panel()


func _build() -> void:
	var hud_root := get_node("HUDRoot") as Control
	hud_root.theme = pixel_theme
	hud_root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	resource_label = get_node("HUDRoot/MainMargin/MainLayout/ResourceSummary") as Label
	_build_ruler_panel(hud_root)
	_build_resource_panel(get_node("HUDRoot/MainMargin/MainLayout/ResourcePanel") as Container)
	var course_status_path := (
			"HUDRoot/MainMargin/MainLayout/ResourcePanel/ResourceRow/CourseStatusPanel")
	course_status_panel = get_node(course_status_path) as PanelContainer
	course_status_label = get_node(course_status_path + "/CourseStatusLabel") as Label
	course_status_panel.theme = pixel_theme
	_apply_hud_panel_style(course_status_panel)
	course_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	course_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	phase_label = get_node("HUDRoot/PhasePanel/PhaseLayout/PhaseRow/PhaseLabel") as Label
	phase_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	phase_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	phase_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	phase_label.clip_text = true
	phase_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	phase_panel = get_node("HUDRoot/PhasePanel") as PanelContainer
	phase_panel.theme = pixel_theme
	_apply_hud_panel_style(phase_panel)
	phase_panel.hide()
	var phase_icon := get_node("HUDRoot/PhasePanel/PhaseLayout/PhaseRow/PhaseIcon") as TextureRect
	if phase_icon.texture == null:
		phase_icon.texture = PixelThemeScript.frame_texture(&"icons", "icon/castle")
	game_time_label = get_node(
			"HUDRoot/SpeedPanel/SpeedLayout/GameTimeLabel") as Label
	game_time_label.hide()
	status_label = get_node("HUDRoot/MainMargin/MainLayout/StatusLabel") as Label

	_build_action_dock()
	_build_unit_bar(get_node("HUDRoot/SquadPanel/UnitBar") as Container)
	_build_command_bar()
	_build_routes_button()
	_build_warning_feed()
	_build_debug_panel()
	_build_help_panel()
	_build_save_panel()
	_build_pause_panel()
	_build_message_center()
	_build_unit_roster()
	_build_speed_controls()
	_build_wave_display()
	_build_top_bar(hud_root)
	_build_context_panels(hud_root)
	if game.unit_commands != null:
		game.unit_commands.selection_changed.connect(_on_selection_changed)
		game.unit_commands.gate_selection_changed.connect(_refresh_context_panel)
		game.unit_commands.command_state_changed.connect(_refresh_context_panel)
	get_viewport().size_changed.connect(_layout_overlays)
	_refresh_context_panel()
	_layout_overlays()


func _build_ruler_panel(hud_root: Control) -> void:
	ruler_panel = PanelContainer.new()
	ruler_panel.name = "RulerPanel"
	ruler_panel.theme = pixel_theme
	_apply_hud_panel_style(ruler_panel)
	ruler_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	ruler_panel.position = Vector2(12, 12)
	ruler_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	hud_root.add_child(ruler_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	ruler_panel.add_child(margin)

	var layout := HBoxContainer.new()
	layout.add_theme_constant_override("separation", 8)
	margin.add_child(layout)

	var portrait_container := Control.new()
	portrait_container.custom_minimum_size = Vector2(64, 64)
	layout.add_child(portrait_container)
	ruler_portrait = TextureRect.new()
	ruler_portrait.texture = CampaignAtlasScript.frame_texture(
			"portraits", "portrait/vladimir")
	ruler_portrait.position = Vector2.ZERO
	ruler_portrait.size = Vector2(64, 64)
	ruler_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ruler_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ruler_portrait.mouse_filter = Control.MOUSE_FILTER_STOP
	ruler_portrait.gui_input.connect(_on_ruler_portrait_input)
	portrait_container.add_child(ruler_portrait)
	ruler_emblem = TextureRect.new()
	ruler_emblem.texture = CampaignAtlasScript.frame_texture(
			"emblems", "banner/rus/0")
	ruler_emblem.position = Vector2(46, 46)
	ruler_emblem.size = Vector2(18, 18)
	ruler_emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ruler_emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ruler_emblem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait_container.add_child(ruler_emblem)

	var text_layout := VBoxContainer.new()
	text_layout.add_theme_constant_override("separation", 2)
	layout.add_child(text_layout)
	ruler_name_label = Label.new()
	ruler_name_label.text = "Владимир Святой"
	ruler_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	text_layout.add_child(ruler_name_label)
	ruler_title_label = Label.new()
	ruler_title_label.text = "Великий князь Киевский"
	text_layout.add_child(ruler_title_label)
	ruler_opk_label = Label.new()
	ruler_opk_label.text = "0.0 ОПК"
	ruler_opk_label.tooltip_text = "+0.1 ОПК / день"
	text_layout.add_child(ruler_opk_label)
	political_course_button = Button.new()
	political_course_button.text = "Политические курсы"
	political_course_button.tooltip_text = "Открыть дерево политических курсов"
	political_course_button.pressed.connect(_open_political_course_window)
	text_layout.add_child(political_course_button)


func _open_political_course_window() -> void:
	if game == null:
		return
	if game.get("campaign_ui") != null:
		game.campaign_ui.open_political()
	elif game.get("course_window") != null:
		game.course_window.open()
	elif game.course_manager != null:
		game.course_manager.game.hud.add_warning("Окно политических курсов ещё не готово")


func _on_ruler_portrait_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.button_index == MOUSE_BUTTON_LEFT and mouse_event.pressed:
			_open_diplomacy_window()


func _open_diplomacy_window() -> void:
	if game == null or game.get("diplomatic_window") == null:
		return
	if game.get("campaign_ui") != null:
		game.campaign_ui.open_diplomatic()
	else:
		game.diplomatic_window.open()


func _build_resource_panel(parent: Container) -> void:
	resource_panel = parent as PanelContainer
	var panel := resource_panel
	panel.theme = pixel_theme
	_apply_hud_panel_style(panel)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	panel.custom_minimum_size.x = 0.0
	gold_value_label = _configure_resource_stat(panel, "GoldStat", "icon/gold", "Золото")
	food_value_label = _configure_resource_stat(panel, "FoodStat", "icon/food", "Еда")
	wood_value_label = _configure_resource_stat(panel, "WoodStat", "icon/wood", "Дерево")
	stone_value_label = _configure_resource_stat(panel, "StoneStat", "icon/stone", "Камень")
	population_value_label = _configure_resource_stat(
			panel, "PopulationStat", "icon/population", "Население")
	arrows_value_label = _configure_resource_stat(panel, "ArrowsStat", "icon/arrows", "Стрелы")
	armor_value_label = _configure_resource_stat(panel, "ArmorStat", "icon/helmet", "Броня")
	weapons_value_label = _configure_resource_stat(panel, "WeaponsStat", "icon/sword", "Оружие")
	var row := panel.get_node("ResourceRow") as HBoxContainer
	opk_value_label = _add_resource_stat(row, "ОПК", "icon/scroll",
			"Очки политического курса")
	row.move_child(opk_value_label.get_parent(), 5)


func _configure_resource_stat(parent: Node, stat_name: String,
		icon_name: String, label_text: String) -> Label:
	var stat := parent.get_node("ResourceRow/" + stat_name) as HBoxContainer
	stat.custom_minimum_size.x = 58.0
	stat.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	stat.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stat.tooltip_text = label_text
	var icon := stat.get_node("Icon") as TextureRect
	if icon.texture == null:
		icon.texture = PixelThemeScript.frame_texture(&"icons", icon_name)
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.tooltip_text = label_text
	var value := stat.get_node("Value") as Label
	value.autowrap_mode = TextServer.AUTOWRAP_OFF
	value.clip_text = true
	value.custom_minimum_size.x = 30.0
	value.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return value


func _add_resource_stat(row: HBoxContainer, label_text: String,
		icon_name: String, tooltip_text: String) -> Label:
	var stat := HBoxContainer.new()
	stat.name = "PoliticalPointsStat"
	stat.custom_minimum_size.x = 58.0
	stat.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	stat.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stat.add_theme_constant_override("separation", 4)
	stat.tooltip_text = tooltip_text
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(18.0, 18.0)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.texture = PixelThemeScript.frame_texture(&"icons", icon_name)
	icon.tooltip_text = tooltip_text
	stat.add_child(icon)
	var value := Label.new()
	value.name = "Value"
	value.text = "0.0"
	value.custom_minimum_size.x = 30.0
	value.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	value.autowrap_mode = TextServer.AUTOWRAP_OFF
	value.clip_text = true
	value.tooltip_text = tooltip_text
	stat.add_child(value)
	row.add_child(stat)
	return value


func update_resource_display() -> void:
	_set_label_value(gold_value_label, str(int(game.resources["gold"])))
	_set_label_value(food_value_label, str(int(game.resources["food"])))
	_set_label_value(wood_value_label, str(int(game.resources.get("wood", 0))))
	_set_label_value(stone_value_label, str(int(game.resources.get("stone", 0))))
	_set_label_value(population_value_label, str(int(game.resources["population"])))
	_set_label_value(arrows_value_label, str(int(game.supply_stocks["arrows"])))
	_set_label_value(armor_value_label, str(int(game.supply_stocks["armor"])))
	_set_label_value(weapons_value_label, str(int(game.supply_stocks["weapons"])))


func _set_label_value(label: Label, value: String) -> void:
	if label != null and label.text != value:
		label.text = value


func _build_wave_display() -> void:
	var hud_root := get_node("HUDRoot") as Control
	wave_status_panel = get_node("HUDRoot/WaveStatusPanel") as PanelContainer
	wave_status_panel.theme = pixel_theme
	_apply_hud_panel_style(wave_status_panel)
	wave_number_label = get_node(
			"HUDRoot/WaveStatusPanel/WaveStatusLayout/WaveNumberLabel") as Label
	wave_timer_label = get_node(
			"HUDRoot/WaveStatusPanel/WaveStatusLayout/WaveTimerLabel") as Label
	wave_start_alert = get_node(
			"HUDRoot/WaveStatusPanel/WaveStatusLayout/WaveStartAlert") as PanelContainer
	wave_start_alert_label = get_node(
			"HUDRoot/WaveStatusPanel/WaveStatusLayout/WaveStartAlert/WaveStartAlertLabel") as Label

	var alert_parent := wave_start_alert.get_parent()
	if alert_parent != null:
		alert_parent.remove_child(wave_start_alert)
	hud_root.add_child(wave_start_alert)
	wave_start_alert.custom_minimum_size.x = 220.0
	var alert_style := StyleBoxFlat.new()
	alert_style.bg_color = Color(0.76, 0.025, 0.015, 1.0)
	alert_style.border_color = Color(1.0, 0.42, 0.12, 1.0)
	alert_style.set_border_width_all(3)
	alert_style.set_content_margin_all(5.0)
	wave_start_alert.add_theme_stylebox_override("panel", alert_style)
	wave_start_alert.z_index = 20
	wave_start_alert_label.add_theme_color_override("font_color", Color.WHITE)

	wave_alert_timer = Timer.new()
	wave_alert_timer.one_shot = true
	wave_alert_timer.ignore_time_scale = true
	wave_alert_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	hud_root.add_child(wave_alert_timer)
	wave_alert_timer.timeout.connect(_hide_wave_start_notification)


func update_wave_display(display_wave: int, seconds_to_wave: int,
		show_countdown: bool) -> void:
	_set_label_value(wave_number_label, "ВОЛНА %d" % maxi(1, display_wave))
	if wave_timer_label.visible != show_countdown:
		wave_timer_label.visible = show_countdown
	if show_countdown:
		_set_label_value(wave_timer_label, "ДО ВОЛНЫ: %dс" % maxi(0, seconds_to_wave))


func update_game_status(elapsed_seconds: float) -> void:
	var total_seconds := maxi(0, floori(elapsed_seconds))
	var hours := floori(float(total_seconds) / 3600.0)
	var minutes := floori(float(total_seconds % 3600) / 60.0)
	var seconds := total_seconds % 60
	_set_label_value(game_time_label,
			"ВРЕМЯ ИГРЫ: %02d:%02d:%02d" % [hours, minutes, seconds])


func update_status_indicators() -> void:
	_update_top_bar_gauges()
	if context_mode == ContextMode.GATE:
		_refresh_gate_panel()


func show_wave_start_notification(wave: int) -> void:
	wave_start_alert_label.text = "НАЧАЛАСЬ ВОЛНА %d!" % wave
	wave_start_alert.visible = true
	wave_start_alert.modulate.a = 1.0
	if wave_alert_tween != null and wave_alert_tween.is_running():
		wave_alert_tween.kill()
	wave_alert_tween = create_tween()
	wave_alert_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	wave_alert_tween.set_loops(10)
	wave_alert_tween.tween_property(wave_start_alert, "modulate:a", 0.2, 0.25)
	wave_alert_tween.tween_property(wave_start_alert, "modulate:a", 1.0, 0.25)
	wave_alert_timer.start(WAVE_START_NOTIFICATION_DURATION)


func _hide_wave_start_notification() -> void:
	if wave_alert_tween != null and wave_alert_tween.is_running():
		wave_alert_tween.kill()
	wave_start_alert.visible = false
	wave_start_alert.modulate.a = 1.0


func update_course_display() -> void:
	if course_status_label == null:
		return
	var campaign_enabled: bool = game.course_manager != null \
			and game.course_manager.enabled
	course_status_panel.visible = false
	if ruler_panel != null:
		ruler_panel.visible = false
	if political_course_button != null:
		political_course_button.visible = campaign_enabled
	if not campaign_enabled:
		_set_label_value(opk_value_label, "0.0")
		if opk_value_label != null:
			opk_value_label.tooltip_text = "Очки политического курса"
		return
	var course: PoliticalCourseManager = game.course_manager
	_set_label_value(ruler_opk_label, course.get_opk_text())
	_set_label_value(opk_value_label, course.get_opk_text().replace(" ОПК", ""))
	var opk_per_day := course.political_points_per_day \
			+ float(course.get_modifier("opk_per_day_add"))
	ruler_opk_label.tooltip_text = "+%.2f ОПК / день" % opk_per_day
	opk_value_label.tooltip_text = "ОПК · +%.2f в день" % opk_per_day
	_set_label_value(course_status_label,
			"Воля: %d   ·   Дружина: %d\nЗемля: %d   ·   Церковь: %d" % [
		course.will, int(course.axes.get("d", 0)), int(course.axes.get("z", 0)),
		int(course.axes.get("c", 0))])


func _build_top_bar(hud_root: Control) -> void:
	top_bar = PanelContainer.new()
	top_bar.name = "TopBar"
	top_bar.theme = pixel_theme
	top_bar.z_index = 5
	top_bar.clip_contents = true
	top_bar.custom_minimum_size = Vector2(0.0, 48.0)
	_apply_hud_panel_style(top_bar)
	hud_root.add_child(top_bar)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 6)
	margin.add_theme_constant_override("margin_top", 0)
	margin.add_theme_constant_override("margin_right", 6)
	margin.add_theme_constant_override("margin_bottom", 0)
	top_bar.add_child(margin)
	top_bar_scroll = ScrollContainer.new()
	top_bar_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	top_bar_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	top_bar_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar_scroll.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	margin.add_child(top_bar_scroll)
	top_bar_row = HBoxContainer.new()
	top_bar_row.add_theme_constant_override("separation", 6)
	top_bar_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_bar_scroll.add_child(top_bar_row)

	var main_margin := get_node("HUDRoot/MainMargin") as MarginContainer
	main_margin.hide()
	ruler_panel.hide()
	phase_panel.hide()
	course_status_panel.hide()
	_reparent_to(resource_panel, top_bar_row)
	var left_spacer := Control.new()
	left_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar_row.add_child(left_spacer)
	top_bar_center = HBoxContainer.new()
	top_bar_center.name = "TopBarCenter"
	top_bar_center.add_theme_constant_override("separation", 6)
	top_bar_center.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	top_bar_center.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_bar_row.add_child(top_bar_center)
	_reparent_to(wave_status_panel, top_bar_center)
	_build_top_bar_gauges()
	var right_spacer := Control.new()
	right_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar_row.add_child(right_spacer)
	_reparent_to(speed_panel, top_bar_row)
	speed_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	speed_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _reparent_to(control: Control, new_parent: Container) -> void:
	var old_parent := control.get_parent()
	if old_parent != null:
		old_parent.remove_child(control)
	new_parent.add_child(control)


func _build_top_bar_gauges() -> void:
	var morale_panel := _create_top_bar_gauge("Боевой дух")
	morale_label = morale_panel.get_node("Layout/Header/Value") as Label
	morale_bar = morale_panel.get_node("Layout/Bar") as ProgressBar
	top_bar_center.add_child(morale_panel)
	var fortification_panel := _create_top_bar_gauge("Укрепления")
	fortification_label = fortification_panel.get_node("Layout/Header/Value") as Label
	fortification_bar = fortification_panel.get_node("Layout/Bar") as ProgressBar
	fortification_upgrade_button = Button.new()
	fortification_upgrade_button.text = "▲ Камень"
	fortification_upgrade_button.custom_minimum_size = Vector2(118.0, 16.0)
	fortification_upgrade_button.add_theme_font_size_override("font_size", 10)
	fortification_upgrade_button.tooltip_text = (
			"Улучшить все стены, башни и ворота до камня.\nЦена: %d дерева, %d камня, %d золота" % [
			FortificationSystem.UPGRADE_COST["wood"],
			FortificationSystem.UPGRADE_COST["stone"],
			FortificationSystem.UPGRADE_COST["gold"],
	])
	PixelThemeScript.apply_button_skin(fortification_upgrade_button, "gold")
	fortification_upgrade_button.pressed.connect(_upgrade_fortifications_to_stone)
	fortification_panel.get_node("Layout").add_child(fortification_upgrade_button)
	top_bar_center.add_child(fortification_panel)


func _create_top_bar_gauge(title_text: String) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.theme = pixel_theme
	panel.custom_minimum_size.x = 132.0
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_apply_hud_panel_style(panel)
	var layout := VBoxContainer.new()
	layout.name = "Layout"
	layout.add_theme_constant_override("separation", 1)
	layout.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	panel.add_child(layout)
	var header := HBoxContainer.new()
	header.name = "Header"
	header.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	layout.add_child(header)
	var title := Label.new()
	title.text = title_text
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.clip_text = true
	title.add_theme_font_size_override("font_size", 11)
	header.add_child(title)
	var value := Label.new()
	value.name = "Value"
	value.add_theme_font_size_override("font_size", 11)
	header.add_child(value)
	var bar := ProgressBar.new()
	bar.name = "Bar"
	bar.max_value = 1.25 if title_text == "Боевой дух" else 1.0
	bar.custom_minimum_size = Vector2(118.0, 10.0)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.show_percentage = false
	layout.add_child(bar)
	return panel


func _build_context_panels(hud_root: Control) -> void:
	selection_summary_panel = PanelContainer.new()
	selection_summary_panel.name = "SelectionSummaryPanel"
	selection_summary_panel.visible = false
	selection_summary_panel.theme = pixel_theme
	_apply_hud_panel_style(selection_summary_panel)
	hud_root.add_child(selection_summary_panel)
	var selection_row := HBoxContainer.new()
	selection_row.add_theme_constant_override("separation", 8)
	selection_summary_panel.add_child(selection_row)
	selection_summary_icon = TextureRect.new()
	selection_summary_icon.custom_minimum_size = Vector2(32.0, 32.0)
	selection_summary_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	selection_summary_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	selection_summary_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	selection_row.add_child(selection_summary_icon)
	selection_summary_label = Label.new()
	selection_summary_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	selection_row.add_child(selection_summary_label)

	gate_panel = PanelContainer.new()
	gate_panel.name = "GatePanel"
	gate_panel.visible = false
	gate_panel.theme = pixel_theme
	_apply_hud_panel_style(gate_panel)
	hud_root.add_child(gate_panel)
	var gate_row := HBoxContainer.new()
	gate_row.add_theme_constant_override("separation", 8)
	gate_panel.add_child(gate_row)
	gate_status_label = Label.new()
	gate_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gate_row.add_child(gate_status_label)
	gate_hp_label = Label.new()
	gate_row.add_child(gate_hp_label)
	gate_open_button = Button.new()
	gate_open_button.text = "Открыть"
	gate_open_button.toggle_mode = true
	PixelThemeScript.apply_button_skin(gate_open_button, "green")
	gate_open_button.pressed.connect(_set_gate_open.bind(true))
	gate_row.add_child(gate_open_button)
	gate_shut_button = Button.new()
	gate_shut_button.text = "Закрыть"
	gate_shut_button.toggle_mode = true
	PixelThemeScript.apply_button_skin(gate_shut_button, "red")
	gate_shut_button.pressed.connect(_set_gate_open.bind(false))
	gate_row.add_child(gate_shut_button)
	gate_upgrade_button = Button.new()
	gate_upgrade_button.text = "Улучшить до камня"
	gate_upgrade_button.tooltip_text = "Цена: %d дерева, %d камня, %d золота" % [
		FortificationSystem.UPGRADE_COST["wood"],
		FortificationSystem.UPGRADE_COST["stone"],
		FortificationSystem.UPGRADE_COST["gold"],
	]
	PixelThemeScript.apply_button_skin(gate_upgrade_button, "gold")
	gate_upgrade_button.pressed.connect(_upgrade_gatehouse_to_stone)
	gate_row.add_child(gate_upgrade_button)


func _select_main_gate() -> void:
	var gatehouses: Array = game.world_map.fortification_gatehouses
	if gatehouses.is_empty():
		return
	for index in gatehouses.size():
		if bool(gatehouses[index].get("generated", false)):
			game.unit_commands.select_gatehouse(index)
			return
	game.unit_commands.select_gatehouse(0)


func _set_gate_open(open: bool) -> void:
	if bool(game.get("gate_open")) != open:
		game.toggle_gate()
	_refresh_gate_panel()


func _upgrade_gatehouse_to_stone() -> void:
	if game == null or game.world_map == null or game.unit_commands == null:
		return
	var index: int = game.unit_commands.selected_gate_index
	if index < 0 or index >= game.world_map.fortification_gatehouses.size():
		return
	if not FortificationSystem.upgrade_to_stone(
			game.world_map, game.resources):
		return
	game.update_ui()
	_refresh_gate_panel()


func _refresh_context_panel() -> void:
	if game == null or game.unit_commands == null:
		return
	var commands: UnitCommandController = game.unit_commands
	var mode := ContextMode.FREE
	var squad_active := not commands.selected_units.is_empty()
	if _has_selected_squad_active_override:
		squad_active = _selected_squad_active_override
	if squad_active:
		mode = ContextMode.UNITS
	elif commands.selected_gate_index >= 0:
		mode = ContextMode.GATE
	var mode_changed := context_mode != mode
	if context_mode != mode:
		context_mode = mode
	squad_panel.visible = context_mode == ContextMode.FREE
	command_panel.visible = context_mode == ContextMode.UNITS
	selection_summary_panel.visible = context_mode == ContextMode.UNITS
	gate_panel.visible = context_mode == ContextMode.GATE
	if context_mode == ContextMode.UNITS and not commands.selected_units.is_empty():
		_update_selection_summary(commands)
	elif context_mode == ContextMode.GATE:
		_refresh_gate_panel()
	if mode_changed:
		_layout_overlays()


func _on_selection_changed() -> void:
	_has_selected_squad_active_override = false
	_refresh_context_panel()


func _update_selection_summary(commands: UnitCommandController) -> void:
	var first_unit := commands.selected_units[0]
	selection_summary_icon.texture = PixelThemeScript.frame_texture(&"icons",
			"portrait/%s" % _portrait_for_kind(first_unit.unit_kind))
	var order_names := {
		"hold": "Удерживать",
		"search": "Атаковать по усмотрению",
		"stand_range": "Держать дистанцию",
		"garrison": "Гарнизон на стенах",
		"stop": "Остановлены",
	}
	var formation_names := {
		"rectangle": "обычный строй",
		"square": "плотный строй",
		"line": "свободная линия",
		"circle": "круг",
		"shields": "стена щитов",
	}
	var first_order := first_unit.order_mode
	var mixed_orders := false
	var formation_text: String = formation_names.get(
			str(commands.selected_formation), "строй")
	var all_fire := true
	for unit in commands.selected_units:
		if not is_instance_valid(unit):
			continue
		if unit.order_mode != first_order:
			mixed_orders = true
		if not unit.fire_at_will:
			all_fire = false
	var order_text: String = "Смешанные приказы" if mixed_orders \
			else str(order_names.get(str(first_order), "Приказ"))
	var fire_text := "огонь по усмотрению" if all_fire else "не стрелять"
	var summary := "%s ×%d · %s · %s · %s" % [
		UNIT_KIND_LABELS.get(str(first_unit.unit_kind), "Отряд"),
		commands.selected_units.size(), order_text, formation_text, fire_text
	]
	_set_label_value(selection_summary_label, summary)
	_set_label_value(fire_command_label,
			"Огонь: да" if all_fire else "Огонь: нет")
	var gate_is_open := bool(game.get("gate_open"))
	_set_label_value(gate_command_label,
			"Ворота: откр." if gate_is_open else "Ворота: закр.")


func _refresh_gate_panel() -> void:
	if game == null or game.world_map == null or game.unit_commands == null:
		return
	var index: int = game.unit_commands.selected_gate_index
	if index < 0 or index >= game.world_map.fortification_gatehouses.size():
		return
	var gatehouse: Dictionary = game.world_map.fortification_gatehouses[index]
	var gate_name := "Главные ворота" if bool(gatehouse.get("generated", false)) \
			else "Ворота · участок %d" % (int(gatehouse.get("edge_index", 0)) + 1)
	var hp := int(round(float(gatehouse.get("hp", 0.0))))
	var max_hp := int(round(float(gatehouse.get("max_hp", hp))))
	_set_label_value(gate_status_label, gate_name)
	_set_label_value(gate_hp_label, "HP %d / %d" % [hp, max_hp])
	var is_open := bool(game.get("gate_open"))
	var should_shut_be_pressed := not is_open
	if gate_open_button.button_pressed != is_open:
		gate_open_button.button_pressed = is_open
	if gate_shut_button.button_pressed != should_shut_be_pressed:
		gate_shut_button.button_pressed = should_shut_be_pressed
	if gate_upgrade_button != null:
		gate_upgrade_button.disabled = not FortificationSystem.can_upgrade_to_stone(
				game.world_map, game.resources)


## Кнопка в панели «Укрепления»: улучшает сразу все деревянные стены, башни и ворота до камня.
func _upgrade_fortifications_to_stone() -> void:
	if game == null or game.world_map == null:
		return
	if not FortificationSystem.upgrade_to_stone(game.world_map, game.resources):
		add_warning("Для каменных укреплений нужно: %d дерева, %d камня, %d золота." % [
				FortificationSystem.UPGRADE_COST["wood"],
				FortificationSystem.UPGRADE_COST["stone"],
				FortificationSystem.UPGRADE_COST["gold"],
		])
		return
	game.update_ui()
	if game.unit_commands != null and game.unit_commands.selected_gate_index >= 0:
		_refresh_gate_panel()
	_update_fortification_upgrade_button()


func _update_fortification_upgrade_button() -> void:
	if fortification_upgrade_button == null or game == null or game.world_map == null:
		return
	var is_stone: bool = game.world_map.fortification_level >= FortificationSystem.MaterialTier.STONE
	fortification_upgrade_button.visible = not is_stone
	fortification_upgrade_button.disabled = not FortificationSystem.can_upgrade_to_stone(
			game.world_map, game.resources)


func _update_top_bar_gauges() -> void:
	if game == null or game.world_map == null \
			or morale_bar == null or fortification_bar == null:
		return
	var morale := float(game._current_morale_multiplier())
	_set_progress_value(morale_bar, clampf(morale, 0.0, morale_bar.max_value))
	_set_label_value(morale_label, "Мораль %d%%" % roundi(morale * 100.0))
	var current_hp := 0.0
	var maximum_hp := 0.0
	for structure_group in [
		game.world_map.wall_segments,
		game.world_map.towers,
		game.world_map.fortification_gatehouses
	]:
		for structure in structure_group:
			current_hp += maxf(0.0, float(structure.get("hp", 0.0)))
			maximum_hp += maxf(0.0, float(structure.get("max_hp", 0.0)))
	var health_ratio := current_hp / maximum_hp if maximum_hp > 0.0 else 0.0
	_set_progress_value(fortification_bar, clampf(health_ratio, 0.0, 1.0))
	_set_label_value(fortification_label, "Стены %d%%" % roundi(health_ratio * 100.0))
	_update_fortification_upgrade_button()


func _set_progress_value(bar: ProgressBar, value: float) -> void:
	if not is_equal_approx(bar.value, value):
		bar.value = value


## ---------- Щиты отрядов: кнопки с живым количеством солдат ----------

var unit_bar: HBoxContainer
var unit_buttons: Dictionary = {}  # kind -> Button
const DEFENDER_KINDS := [
	[&"shield", "Пехота со щитом"],
	[&"archer", "Лучники"],
	[&"pikeman", "Копейщики"],
	[&"light_sword", "Мечники"],
	[&"crossbow", "Арбалетчики"],
	[&"light_cavalry", "Лёгкая конница"],
	[&"heavy_cavalry", "Тяжёлая конница"],
	[&"varangian", "Варяги"],
	[&"horse_archer", "Конные лучники"],
	[&"bogatyr", "Добрыня Никитич"],
]


func _build_unit_bar(parent: Container) -> void:
	unit_bar = parent as HBoxContainer
	unit_bar.add_theme_constant_override("separation", 6)
	squad_panel = get_node("HUDRoot/SquadPanel") as PanelContainer
	squad_panel.theme = pixel_theme
	_apply_hud_panel_style(squad_panel)
	var button_nodes := {
		&"shield": "ShieldButton",
		&"archer": "ArcherButton",
		&"pikeman": "PikemanButton",
		&"light_sword": "LightSwordButton",
		&"crossbow": "CrossbowButton",
		&"light_cavalry": "LightCavalryButton",
		&"heavy_cavalry": "HeavyCavalryButton",
		&"varangian": "VarangianButton",
		&"horse_archer": "HorseArcherButton",
		&"bogatyr": "BogatyrButton",
	}
	for entry in DEFENDER_KINDS:
		var kind: StringName = entry[0]
		var button := unit_bar.get_node(button_nodes[kind]) as Button
		PixelThemeScript.apply_square_button_skin(button)
		button.custom_minimum_size = Vector2(48.0, 48.0)
		button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		button.text = ""
		button.alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
		if button.icon == null:
			button.icon = PixelThemeScript.frame_texture(&"icons",
					"portrait/%s" % _portrait_for_kind(kind))
		button.tooltip_text = "Клик — выделить всех: %s (двойной клик по юниту тоже работает)" % entry[1]
		button.pressed.connect(_on_unit_shield_pressed.bind(kind))
		unit_buttons[kind] = button
		var count_label := Label.new()
		count_label.name = "CountBadge"
		count_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		count_label.anchor_top = 0.62
		count_label.offset_left = 0.0
		count_label.offset_top = 0.0
		count_label.offset_right = 0.0
		count_label.offset_bottom = -1.0
		count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		count_label.add_theme_font_size_override("font_size", 11)
		count_label.add_theme_color_override("font_color", Color.WHITE)
		count_label.add_theme_color_override("font_outline_color",
				Color(0.16, 0.1, 0.06, 1.0))
		count_label.add_theme_constant_override("outline_size", 2)
		count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		count_label.z_index = 1
		button.add_child(count_label)
		unit_count_labels[kind] = count_label
	gate_select_button = unit_bar.get_node("GateSelectButton") as Button
	PixelThemeScript.apply_square_button_skin(gate_select_button)
	gate_select_button.custom_minimum_size = Vector2(48.0, 48.0)
	gate_select_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	gate_select_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gate_select_button.text = ""
	gate_select_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	gate_select_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gate_select_button.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
	if gate_select_button.icon == null:
		gate_select_button.icon = PixelThemeScript.frame_texture(&"icons", "icon/castle")
	gate_select_button.tooltip_text = "Выбрать и показать главные ворота"
	gate_select_button.pressed.connect(_select_main_gate)
	var counts_hint := unit_bar.get_node("CountsHint") as Label
	counts_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	counts_hint.hide()
func _portrait_for_kind(kind: StringName) -> String:
	match kind:
		&"light_sword":
			return "swordsman"
		&"pikeman":
			return "spearman"
		&"crossbow":
			return "crossbowman"
		&"shield":
			return "militia"
		&"varangian":
			return "swordsman"
		&"horse_archer":
			return "light_cavalry"
		&"bogatyr":
			return "heavy_cavalry"
	return str(kind)


func _on_unit_shield_pressed(kind: StringName) -> void:
	game.unit_commands._select_all_of_kind(kind)


## Живое количество солдат каждого типа (вызывается из game.update_ui).
func update_unit_counts() -> void:
	var counts: Dictionary = game.get_defender_unit_counts()
	var layout_changed := false
	for entry in DEFENDER_KINDS:
		var kind: StringName = entry[0]
		var button: Button = unit_buttons.get(kind)
		if button == null:
			continue
		var count: int = int(counts.get(kind, 0))
		var is_unlocked: bool = game.course_manager == null \
				or game.course_manager.is_unit_unlocked(str(kind))
		var should_be_visible: bool = count > 0 and is_unlocked
		if button.visible != should_be_visible:
			button.visible = should_be_visible
			layout_changed = true
		var count_label := unit_count_labels.get(kind) as Label
		var count_text := str(count)
		if count_label != null and count_label.text != count_text:
			count_label.text = count_text
			layout_changed = true
	var gate_disabled: bool = game.world_map.fortification_gatehouses.is_empty()
	if gate_select_button.disabled != gate_disabled:
		gate_select_button.disabled = gate_disabled
	if layout_changed:
		_layout_overlays()


## ---------- Панель команд войск ----------

var command_bar: HBoxContainer


func _build_command_bar() -> void:
	command_panel = get_node("HUDRoot/CommandPanel") as PanelContainer
	command_panel.theme = pixel_theme
	_apply_hud_panel_style(command_panel)
	command_bar = get_node("HUDRoot/CommandPanel/CommandBar") as HBoxContainer
	command_bar.theme = pixel_theme
	command_bar.add_theme_constant_override("separation", 6)
	var commands := [
		["Позиция — удерживать строй", "Позиция", "defend",
				func(): game.unit_commands.command_hold_position()],
		["Атака — искать и уничтожать", "Атака", "attack",
				func(): game.unit_commands.command_search_destroy()],
		["Дистанция — держать рубеж", "Дистанция", "defend",
				func(): game.unit_commands.command_stand_range()],
		["Плотный строй", "Плотный", "gather",
				func(): game.unit_commands.command_form_tight()],
		["Свободный строй — растянуть отряд", "Свободный", "scatter",
				func(): game.unit_commands.command_spread_line()],
		["На стены — занять башни", "На стены", "defend",
				func(): game.unit_commands.command_garrison_walls()],
		["Сойти со стен", "Сойти", "scatter",
				func(): game.unit_commands.command_dismount_walls()],
		["Ворота — открыть или закрыть", "Ворота", "defend",
				func(): game.unit_commands.command_toggle_gate()],
	]
	var command_nodes := [
		"HoldCommand", "AttackCommand", "RangeCommand", "TightCommand",
		"LineCommand", "WallCommand", "DismountCommand", "GateCommand"
	]
	var command_colors := [
		"black", "brown", "white", "black",
		"white", "brown", "black", "white"
	]
	for index in commands.size():
		var command: Array = commands[index]
		var item := command_bar.get_node(command_nodes[index]) as VBoxContainer
		var button := item.get_node("Button") as TextureButton
		var sprite_prefix := "cmd/%s/rect/%s/" % [command[2], command_colors[index]]
		if button.texture_normal == null:
			button.texture_normal = PixelThemeScript.frame_texture(&"game_buttons",
					sprite_prefix + "normal")
		if button.texture_hover == null:
			button.texture_hover = PixelThemeScript.frame_texture(&"game_buttons",
					sprite_prefix + "hover")
		if button.texture_pressed == null:
			button.texture_pressed = PixelThemeScript.frame_texture(&"game_buttons",
					sprite_prefix + "pressed")
		if button.texture_disabled == null:
			button.texture_disabled = PixelThemeScript.frame_texture(&"game_buttons",
					sprite_prefix + "disabled")
		PixelThemeScript.apply_texture_button_skin(button,
				PixelThemeScript.frame_texture(
						&"game_buttons", "icon/%s/dark" % command[2]))
		button.tooltip_text = "%s\nРаботает с выделенными отрядами" % command[0]
		button.pressed.connect(command[3])
		var label := item.get_node("Label") as Label
		label.text = command[1]
		if command_nodes[index] == "GateCommand":
			gate_command_label = label
	_add_command_button("Копья", "defend",
			func(): game.unit_commands.command_pike_wall(), false,
			"Стена копий", "white")
	_add_command_button("Ряды", "scatter",
			func(): game.unit_commands.command_break_ranks(), false,
			"Рассыпаться", "black")
	_add_command_button("Огонь", "attack",
			func(): game.unit_commands.command_toggle_fire(), true,
			"Огонь по усмотрению / не стрелять", "brown")
	_add_command_button("Стоп", "defend",
			func(): game.unit_commands.command_halt(), false, "", "white")
	_add_command_button("Разделить", "scatter",
			func(): game.unit_commands.command_split_selection(),
			false, "", "black")


func _add_command_button(label_text: String, icon_group: String,
		action: Callable, is_fire_toggle: bool = false,
		tooltip_text: String = "", button_color: String = "brown") -> void:
	var item := VBoxContainer.new()
	item.add_theme_constant_override("separation", 1)
	item.custom_minimum_size.x = 48.0
	item.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var button := TextureButton.new()
	button.custom_minimum_size = Vector2(48.0, 48.0)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.ignore_texture_size = true
	button.stretch_mode = TextureButton.STRETCH_SCALE
	var frame_prefix := "cmd/%s/rect/%s/" % [icon_group, button_color]
	button.texture_normal = PixelThemeScript.frame_texture(
			&"game_buttons", frame_prefix + "normal")
	button.texture_hover = PixelThemeScript.frame_texture(
			&"game_buttons", frame_prefix + "hover")
	button.texture_pressed = PixelThemeScript.frame_texture(
			&"game_buttons", frame_prefix + "pressed")
	button.texture_disabled = PixelThemeScript.frame_texture(
			&"game_buttons", frame_prefix + "disabled")
	PixelThemeScript.apply_texture_button_skin(button,
			PixelThemeScript.frame_texture(
					&"game_buttons", "icon/%s/dark" % icon_group))
	button.tooltip_text = tooltip_text if not tooltip_text.is_empty() else label_text
	button.pressed.connect(action)
	item.add_child(button)
	var label := Label.new()
	label.text = label_text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.clip_text = true
	label.custom_minimum_size.x = 48.0
	label.add_theme_font_size_override("font_size", 10)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	item.add_child(label)
	command_bar.add_child(item)
	if is_fire_toggle:
		fire_command_label = label


func _build_routes_button() -> void:
	routes_button = right_action_dock.get_node("RoutesButton") as Button
	routes_button.theme = pixel_theme
	PixelThemeScript.apply_square_button_skin(routes_button)
	if routes_button.icon == null:
		routes_button.icon = PixelThemeScript.frame_texture(&"icons", "icon/map")
	routes_button.custom_minimum_size = Vector2(44.0, 44.0)
	routes_button.text = ""
	routes_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	routes_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	routes_button.tooltip_text = "Карта поставок между городами (M)"
	routes_button.pressed.connect(game.toggle_supply_routes)


func _build_action_dock() -> void:
	right_action_panel = get_node("HUDRoot/RightActionPanel") as PanelContainer
	right_action_panel.theme = pixel_theme
	_apply_hud_panel_style(right_action_panel)
	right_action_dock = get_node(
			"HUDRoot/RightActionPanel/RightActionDock") as GridContainer
	council_button = right_action_dock.get_node("CouncilButton") as Button
	PixelThemeScript.apply_square_button_skin(council_button)
	if council_button.icon == null:
		council_button.icon = PixelThemeScript.frame_texture(&"icons", "icon/castle")
	council_button.tooltip_text = "Военный совет: прокачка замка, наём отрядов и припасов"
	council_button.pressed.connect(func(): game.toggle_council())
	council_button.visible = false
	council_button.visibility_changed.connect(_layout_overlays)
	right_action_dock.columns = 3
	right_action_dock.add_theme_constant_override("h_separation", 5)
	right_action_dock.add_theme_constant_override("v_separation", 5)
	var old_dock_parent := right_action_dock.get_parent()
	old_dock_parent.remove_child(right_action_dock)
	right_action_layout = VBoxContainer.new()
	right_action_layout.name = "RightActionLayout"
	right_action_layout.add_theme_constant_override("separation", 5)
	right_action_panel.add_child(right_action_layout)
	right_action_layout.add_child(right_action_dock)
	help_button = right_action_dock.get_node("HelpButton") as Button
	help_button.theme = pixel_theme
	PixelThemeScript.apply_square_button_skin(help_button)
	if help_button.icon == null:
		help_button.icon = PixelThemeScript.frame_texture(&"icons", "icon/help")
	help_button.custom_minimum_size = Vector2(44.0, 44.0)
	help_button.text = ""
	help_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	help_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help_button.tooltip_text = "Открыть справку по игре (F1)"
	help_button.pressed.connect(toggle_help)

	units_button = right_action_dock.get_node("UnitsButton") as Button
	units_button.theme = pixel_theme
	PixelThemeScript.apply_square_button_skin(units_button)
	if units_button.icon == null:
		units_button.icon = PixelThemeScript.frame_texture(&"icons", "icon/population")
	units_button.custom_minimum_size = Vector2(44.0, 44.0)
	units_button.text = ""
	units_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	units_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	units_button.tooltip_text = "Показать все типы юнитов на карте"
	units_button.pressed.connect(open_unit_roster)

	political_course_button.get_parent().remove_child(political_course_button)
	PixelThemeScript.apply_square_button_skin(political_course_button)
	political_course_button.icon = PixelThemeScript.frame_texture(&"icons", "icon/scroll")
	political_course_button.text = ""
	political_course_button.custom_minimum_size = Vector2(44.0, 44.0)
	political_course_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	political_course_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	political_course_button.tooltip_text = "Политические курсы"
	political_course_button.visibility_changed.connect(_layout_overlays)
	right_action_dock.add_child(political_course_button)
	council_button.custom_minimum_size = Vector2(44.0, 44.0)
	council_button.text = ""
	council_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	council_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER

	diplomacy_button = Button.new()
	diplomacy_button.name = "DiplomacyButton"
	diplomacy_button.theme = pixel_theme
	PixelThemeScript.apply_square_button_skin(diplomacy_button)
	diplomacy_button.icon = CampaignAtlasScript.frame_texture(
			"portraits", "portrait/vladimir")
	diplomacy_button.custom_minimum_size = Vector2(44.0, 44.0)
	diplomacy_button.text = ""
	diplomacy_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	diplomacy_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	diplomacy_button.tooltip_text = "Дипломатия и посольства"
	diplomacy_button.pressed.connect(_open_diplomacy_window)
	right_action_dock.add_child(diplomacy_button)


func _build_warning_feed() -> void:
	warning_panel = get_node("HUDRoot/WarningPanel") as PanelContainer
	warning_panel.theme = pixel_theme
	_apply_hud_panel_style(warning_panel)
	warning_feed = get_node("HUDRoot/WarningPanel/WarningFeed") as VBoxContainer
	warning_feed.add_theme_constant_override("separation", 3)
	warning_feed.mouse_filter = Control.MOUSE_FILTER_PASS
	_build_expanded_notification()


func _build_expanded_notification() -> void:
	var hud_root := get_node("HUDRoot") as Control
	expanded_notification_panel = PanelContainer.new()
	expanded_notification_panel.name = "ExpandedNotificationPanel"
	expanded_notification_panel.visible = false
	expanded_notification_panel.z_index = 25
	expanded_notification_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	expanded_notification_panel.theme = pixel_theme
	expanded_notification_panel.custom_minimum_size = Vector2(310.0, 150.0)
	_apply_hud_panel_style(expanded_notification_panel)
	hud_root.add_child(expanded_notification_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_bottom", 10)
	expanded_notification_panel.add_child(margin)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 6)
	margin.add_child(layout)
	expanded_notification_title = Label.new()
	expanded_notification_title.add_theme_font_size_override("font_size", 14)
	layout.add_child(expanded_notification_title)
	var body_scroll := ScrollContainer.new()
	body_scroll.custom_minimum_size.y = 96.0
	body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	layout.add_child(body_scroll)
	expanded_notification_body = Label.new()
	expanded_notification_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	expanded_notification_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_scroll.add_child(expanded_notification_body)
	expanded_notification_title.add_theme_color_override("font_color",
			Color(1.0, 0.95, 0.84, 1.0))
	expanded_notification_body.add_theme_color_override("font_color",
			Color(1.0, 0.95, 0.84, 1.0))

	expanded_notification_timer = Timer.new()
	expanded_notification_timer.name = "ExpandedNotificationTimer"
	expanded_notification_timer.one_shot = true
	expanded_notification_timer.wait_time = EXPANDED_NOTIFICATION_DURATION
	expanded_notification_timer.ignore_time_scale = true
	expanded_notification_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	expanded_notification_timer.timeout.connect(_hide_expanded_notification)
	hud_root.add_child(expanded_notification_timer)


func _apply_hud_panel_style(panel: PanelContainer) -> void:
	panel.add_theme_stylebox_override("panel",
			PixelThemeScript.panel_style(&"ui", "panel/dark"))


func add_warning(text: String) -> void:
	if warning_feed == null:
		return
	var message_id := _next_message_id
	_next_message_id += 1
	message_history.append({
		"id": message_id,
		"text": text,
		"archived": false,
		"read": false
	})
	var history_trimmed := false
	while message_history.size() > 100:
		message_history.pop_front()
		history_trimmed = true
	if history_trimmed:
		_update_message_inbox()
		_refresh_saved_messages()
		if message_center_panel != null and message_center_panel.visible:
			_refresh_message_list()

	warning_panel.visible = true
	var toast := Button.new()
	toast.theme = pixel_theme
	PixelThemeScript.apply_button_skin(toast, "red")
	toast.set_meta("message_id", message_id)
	toast.custom_minimum_size = Vector2(0.0, 34.0)
	toast.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toast.tooltip_text = text
	toast.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	toast.pressed.connect(_open_message_from_toast.bind(toast, message_id))
	var label := WarningLineScene.instantiate() as Label
	label.text = _notification_summary(text)
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.modulate = Color.WHITE
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.clip_text = true
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.offset_left = 10.0
	label.offset_top = 3.0
	label.offset_right = -10.0
	label.offset_bottom = -3.0
	warning_feed.add_child(toast)
	_warning_labels.append(toast)

	var fade_timer := get_tree().create_timer(7.0, true, false, true)
	fade_timer.timeout.connect(_expire_notification.bind(toast, message_id))
	while _warning_labels.size() > 4:
		_remove_notification(_warning_labels[0], int(_warning_labels[0].get_meta("message_id", -1)))
	_layout_overlays()


func _expire_notification(toast: Button, message_id: int) -> void:
	if not is_instance_valid(toast):
		return
	if toast.is_hovered():
		var retry_timer := get_tree().create_timer(1.0, true, false, true)
		retry_timer.timeout.connect(_expire_notification.bind(toast, message_id))
		return
	var tween := create_tween()
	tween.tween_property(toast, "modulate:a", 0.0, 0.6)
	tween.tween_callback(_remove_notification.bind(toast, message_id))


func _remove_notification(toast: Button, message_id: int) -> void:
	if is_instance_valid(toast):
		_warning_labels.erase(toast)
		toast.queue_free()
	_archive_message(message_id)
	if is_instance_valid(warning_panel):
		warning_panel.visible = not _warning_labels.is_empty()


func _open_message_from_toast(toast: Button, message_id: int) -> void:
	_remove_notification(toast, message_id)
	var index := _message_index(message_id)
	if index < 0:
		return
	message_history[index]["read"] = true
	_archive_message(message_id)
	expanded_notification_title.text = "СООБЩЕНИЕ №%d" % message_id
	expanded_notification_body.text = str(message_history[index]["text"])
	expanded_notification_panel.visible = true
	expanded_notification_timer.start(EXPANDED_NOTIFICATION_DURATION)
	_layout_overlays()


func _notification_summary(text: String) -> String:
	var summary := text.strip_edges().replace("\n", " ")
	if summary.length() > 42:
		summary = summary.left(42) + "…"
	return summary


func _hide_expanded_notification() -> void:
	if expanded_notification_panel != null:
		expanded_notification_panel.visible = false
	if expanded_notification_timer != null and not expanded_notification_timer.is_stopped():
		expanded_notification_timer.stop()


func _archive_message(message_id: int) -> void:
	var index := _message_index(message_id)
	if index < 0:
		return
	message_history[index]["archived"] = true
	_update_message_inbox()
	_refresh_saved_messages()
	if message_center_panel != null and message_center_panel.visible:
		_refresh_message_list()


func _message_index(message_id: int) -> int:
	for index in range(message_history.size()):
		if int(message_history[index].get("id", -1)) == message_id:
			return index
	return -1


func _update_message_inbox() -> void:
	if message_inbox_button == null:
		return
	var archived_count := 0
	var unread_count := 0
	for message in message_history:
		if not bool(message.get("archived", false)):
			continue
		archived_count += 1
		if not bool(message.get("read", false)):
			unread_count += 1
	message_inbox_button.visible = true
	message_inbox_button.text = ""
	message_inbox_button.tooltip_text = \
			"Сохранённых сообщений: %d · непрочитанных: %d" % [archived_count, unread_count]


func _build_message_center() -> void:
	var hud_root := get_node("HUDRoot") as Control
	message_inbox_button = right_action_dock.get_node("MessageInboxButton") as Button
	message_inbox_button.theme = pixel_theme
	PixelThemeScript.apply_square_button_skin(message_inbox_button)
	if message_inbox_button.icon == null:
		message_inbox_button.icon = PixelThemeScript.frame_texture(&"icons", "icon/scroll")
	message_inbox_button.custom_minimum_size = Vector2(44.0, 44.0)
	message_inbox_button.text = ""
	message_inbox_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_inbox_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_inbox_button.pressed.connect(_toggle_saved_messages_panel)
	_build_saved_messages_panel(hud_root)
	_update_message_inbox()
	message_center_panel = PanelContainer.new()
	message_center_panel.name = "MessageCenterPanel"
	message_center_panel.visible = false
	message_center_panel.z_index = 30
	message_center_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	message_center_panel.theme = pixel_theme
	_apply_hud_panel_style(message_center_panel)
	hud_root.add_child(message_center_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_bottom", 12)
	message_center_panel.add_child(margin)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 8)
	margin.add_child(layout)

	var header := HBoxContainer.new()
	layout.add_child(header)
	var title := Label.new()
	title.text = "ЦЕНТР СООБЩЕНИЙ"
	title.add_theme_font_size_override("font_size", 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close_button := Button.new()
	close_button.name = "MessageCenterCloseButton"
	close_button.text = "×"
	PixelThemeScript.apply_button_skin(close_button, "red")
	close_button.custom_minimum_size = Vector2(38.0, 38.0)
	close_button.tooltip_text = "Закрыть центр сообщений"
	close_button.pressed.connect(_close_message_center)
	header.add_child(close_button)

	var content := HBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(content)
	var list_scroll := ScrollContainer.new()
	list_scroll.custom_minimum_size = Vector2(270.0, 320.0)
	list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(list_scroll)
	message_list = VBoxContainer.new()
	message_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	message_list.add_theme_constant_override("separation", 5)
	list_scroll.add_child(message_list)

	var detail_panel := PanelContainer.new()
	detail_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_apply_hud_panel_style(detail_panel)
	content.add_child(detail_panel)
	var detail_layout := VBoxContainer.new()
	detail_layout.add_theme_constant_override("separation", 6)
	detail_panel.add_child(detail_layout)
	message_detail_title = Label.new()
	message_detail_title.add_theme_font_size_override("font_size", 16)
	message_detail_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_layout.add_child(message_detail_title)
	var detail_scroll := ScrollContainer.new()
	detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail_layout.add_child(detail_scroll)
	message_detail_body = Label.new()
	message_detail_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message_detail_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_scroll.add_child(message_detail_body)

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	layout.add_child(footer)
	var continue_button := Button.new()
	continue_button.text = "ПРОДОЛЖИТЬ ИГРУ"
	PixelThemeScript.apply_button_skin(continue_button, "green")
	continue_button.pressed.connect(_close_message_center)
	footer.add_child(continue_button)


func _build_saved_messages_panel(hud_root: Control) -> void:
	saved_messages_panel = PanelContainer.new()
	saved_messages_panel.name = "SavedMessagesPanel"
	saved_messages_panel.visible = false
	saved_messages_panel.z_index = 28
	saved_messages_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	saved_messages_panel.theme = pixel_theme
	_apply_hud_panel_style(saved_messages_panel)
	hud_root.add_child(saved_messages_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_bottom", 10)
	saved_messages_panel.add_child(margin)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 6)
	margin.add_child(layout)

	var header := HBoxContainer.new()
	layout.add_child(header)
	var title := Label.new()
	title.text = "СОХРАНЁННЫЕ СООБЩЕНИЯ"
	title.add_theme_font_size_override("font_size", 15)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close_button := Button.new()
	close_button.name = "SavedMessagesCloseButton"
	close_button.text = "×"
	PixelThemeScript.apply_button_skin(close_button, "red")
	close_button.custom_minimum_size = Vector2(34.0, 34.0)
	close_button.tooltip_text = "Закрыть список сообщений"
	close_button.pressed.connect(_close_saved_messages_panel)
	header.add_child(close_button)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0.0, 250.0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	layout.add_child(scroll)
	saved_messages_list = VBoxContainer.new()
	saved_messages_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	saved_messages_list.add_theme_constant_override("separation", 3)
	scroll.add_child(saved_messages_list)
	_refresh_saved_messages()


func _toggle_saved_messages_panel() -> void:
	saved_messages_panel.visible = not saved_messages_panel.visible
	if saved_messages_panel.visible:
		_refresh_saved_messages()
	_layout_overlays()


func _close_saved_messages_panel() -> void:
	saved_messages_panel.visible = false


func open_message_center(message_id: int = -1) -> void:
	if unit_roster_panel != null:
		unit_roster_panel.visible = false
	if saved_messages_panel != null:
		saved_messages_panel.visible = false
	_hide_expanded_notification()
	_pause_for_modal()
	message_center_panel.visible = true
	if message_id >= 0:
		_archive_message(message_id)
		_select_message(message_id)
	else:
		_refresh_message_list()
		if _selected_message_id >= 0:
			_select_message(_selected_message_id)
	_layout_overlays()


func _refresh_message_list() -> void:
	if message_list == null:
		return
	for child in message_list.get_children():
		child.queue_free()
	var visible_count := 0
	for index in range(message_history.size() - 1, -1, -1):
		var message: Dictionary = message_history[index]
		if not bool(message.get("archived", false)):
			continue
		visible_count += 1
		var message_id := int(message["id"])
		var full_text := str(message["text"])
		var summary := full_text.left(52)
		if full_text.length() > 52:
			summary += "…"
		var item := Button.new()
		PixelThemeScript.apply_button_skin(item, "wood")
		item.custom_minimum_size = Vector2(0.0, 54.0)
		item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		item.text = "%s Сообщение %d\n%s" % [
			"●" if not bool(message.get("read", false)) else " ",
			message_id, summary]
		item.tooltip_text = full_text
		item.pressed.connect(_select_message.bind(message_id))
		message_list.add_child(item)
	if visible_count == 0:
		var empty_label := Label.new()
		empty_label.text = "Сообщений пока нет."
		message_list.add_child(empty_label)


func _refresh_saved_messages() -> void:
	if saved_messages_list == null:
		return
	for child in saved_messages_list.get_children():
		child.queue_free()

	var saved_count := 0
	for index in range(message_history.size() - 1, -1, -1):
		var message: Dictionary = message_history[index]
		if not bool(message.get("archived", false)):
			continue
		saved_count += 1
		var message_id := int(message["id"])
		var full_text := str(message["text"])
		var summary := full_text.left(36)
		if full_text.length() > 36:
			summary += "…"
		var item := Button.new()
		item.theme = pixel_theme
		PixelThemeScript.apply_button_skin(item, "wood")
		item.custom_minimum_size = Vector2(0.0, 30.0)
		item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		item.text = "%s%s" % [
			"● " if not bool(message.get("read", false)) else "",
			summary]
		item.tooltip_text = full_text
		item.pressed.connect(open_message_center.bind(message_id))
		saved_messages_list.add_child(item)
	if saved_count == 0:
		var empty_label := Label.new()
		empty_label.text = "Нет сохранённых сообщений."
		empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		saved_messages_list.add_child(empty_label)


func _select_message(message_id: int) -> void:
	var index := _message_index(message_id)
	if index < 0:
		return
	_archive_message(message_id)
	message_history[index]["read"] = true
	_selected_message_id = message_id
	message_detail_title.text = "СООБЩЕНИЕ №%d" % message_id
	message_detail_body.text = str(message_history[index]["text"])
	_update_message_inbox()
	_refresh_message_list()
	_refresh_saved_messages()


func _close_message_center() -> void:
	if message_center_panel != null:
		message_center_panel.visible = false
	_restore_pause_after_modal()


func _build_unit_roster() -> void:
	var hud_root := get_node("HUDRoot") as Control
	unit_roster_panel = PanelContainer.new()
	unit_roster_panel.name = "UnitRosterPanel"
	unit_roster_panel.visible = false
	unit_roster_panel.z_index = 30
	unit_roster_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	unit_roster_panel.theme = pixel_theme
	_apply_hud_panel_style(unit_roster_panel)
	hud_root.add_child(unit_roster_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_bottom", 12)
	unit_roster_panel.add_child(margin)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 8)
	margin.add_child(layout)
	var header := HBoxContainer.new()
	layout.add_child(header)
	var title := Label.new()
	title.text = "ЮНИТЫ НА КАРТЕ"
	title.add_theme_font_size_override("font_size", 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close_button := Button.new()
	close_button.text = "ЗАКРЫТЬ"
	PixelThemeScript.apply_button_skin(close_button, "red")
	close_button.pressed.connect(_close_unit_roster)
	header.add_child(close_button)
	unit_roster_total = Label.new()
	layout.add_child(unit_roster_total)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	layout.add_child(scroll)
	unit_roster_list = VBoxContainer.new()
	unit_roster_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	unit_roster_list.add_theme_constant_override("separation", 5)
	scroll.add_child(unit_roster_list)


func open_unit_roster() -> void:
	if message_center_panel != null:
		message_center_panel.visible = false
	if saved_messages_panel != null:
		saved_messages_panel.visible = false
	_pause_for_modal()
	unit_roster_panel.visible = true
	_refresh_unit_roster()
	_layout_overlays()


func _refresh_unit_roster() -> void:
	if unit_roster_list == null:
		return
	for child in unit_roster_list.get_children():
		child.queue_free()
	var counts: Dictionary = {}
	var total := 0
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if not is_instance_valid(unit):
			continue
		if float(unit.get("v2_dying")) >= 0.0:
			continue
		var kind := str(unit.get("unit_kind"))
		var faction := str(unit.get("faction"))
		var entry: Dictionary = counts.get(kind, {"defender": 0, "enemy": 0})
		if faction == "defender":
			entry["defender"] = int(entry["defender"]) + 1
		elif faction == "enemy":
			entry["enemy"] = int(entry["enemy"]) + 1
		else:
			continue
		counts[kind] = entry
		total += 1
	unit_roster_total.text = "Всего на карте: %d" % total
	var kinds: Array[String] = []
	for kind in counts.keys():
		kinds.append(str(kind))
	kinds.sort()
	if kinds.is_empty():
		var empty_label := Label.new()
		empty_label.text = "На карте пока нет боевых юнитов."
		unit_roster_list.add_child(empty_label)
		return
	for kind in kinds:
		var row := HBoxContainer.new()
		var name_label := Label.new()
		name_label.text = str(UNIT_KIND_LABELS.get(kind, kind.replace("_", " ").capitalize()))
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		var counts_label := Label.new()
		var entry: Dictionary = counts[kind]
		counts_label.text = "Свои %d  ·  Враги %d" % [
			int(entry["defender"]), int(entry["enemy"])]
		row.add_child(counts_label)
		unit_roster_list.add_child(row)


func _close_unit_roster() -> void:
	if unit_roster_panel != null:
		unit_roster_panel.visible = false
	_restore_pause_after_modal()


func _build_speed_controls() -> void:
	speed_panel = get_node("HUDRoot/SpeedPanel") as PanelContainer
	speed_panel.theme = pixel_theme
	_apply_hud_panel_style(speed_panel)
	var speed_layout := get_node("HUDRoot/SpeedPanel/SpeedLayout") as VBoxContainer
	speed_layout.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var speed_label := get_node(
			"HUDRoot/SpeedPanel/SpeedLayout/SpeedRow/SpeedLabel") as Label
	speed_label.hide()
	game_time_label.hide()
	for entry in [
		["SpeedHalfButton", 0.5],
		["Speed1Button", 1.0],
		["Speed2Button", 2.0],
		["Speed3Button", 3.0]
	]:
		var button := get_node(
				"HUDRoot/SpeedPanel/SpeedLayout/SpeedRow/" + str(entry[0])) as Button
		button.theme = pixel_theme
		PixelThemeScript.apply_button_skin(button, "wood")
		button.custom_minimum_size = Vector2(40.0, 34.0)
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		button.pressed.connect(_set_game_speed.bind(float(entry[1])))
		speed_buttons.append(button)
		speed_values.append(float(entry[1]))
	var speed_row := get_node(
			"HUDRoot/SpeedPanel/SpeedLayout/SpeedRow") as HBoxContainer
	pause_button = get_node(
			"HUDRoot/SpeedPanel/SpeedLayout/SpeedRow/PauseButton") as Button
	pause_button.theme = pixel_theme
	PixelThemeScript.apply_button_skin(pause_button, "red")
	pause_button.text = "ПАУЗА"
	pause_button.icon = PixelThemeScript.frame_texture(&"icons", "icon/pause")
	pause_button.custom_minimum_size = Vector2(72.0, 34.0)
	pause_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pause_button.pressed.connect(_toggle_game_pause)
	speed_row.move_child(pause_button, 1)
	update_pause_button()
	update_speed_buttons()


func _set_game_speed(speed: float) -> void:
	Engine.time_scale = speed
	update_speed_buttons()


func update_speed_buttons() -> void:
	for index in range(speed_buttons.size()):
		var is_active := is_equal_approx(Engine.time_scale, speed_values[index])
		if speed_buttons[index].button_pressed != is_active:
			speed_buttons[index].button_pressed = is_active


func _toggle_game_pause() -> void:
	var tree_is_paused := get_tree().paused
	if bool(game.get("paused")) != tree_is_paused:
		game.set("paused", tree_is_paused)
	game.toggle_pause()
	update_pause_button()


func update_pause_button() -> void:
	if pause_button != null:
		pause_button.button_pressed = get_tree().paused


func _pause_for_modal() -> void:
	if not _modal_pause_snapshot_valid:
		_modal_previous_tree_paused = get_tree().paused
		_modal_previous_game_paused = bool(game.get("paused"))
		_modal_previous_pause_panel_visible = pause_panel.visible
		_modal_pause_snapshot_valid = true
	game.set("paused", true)
	get_tree().paused = true
	pause_panel.visible = false
	update_pause_button()


func _restore_pause_after_modal() -> void:
	if (message_center_panel != null and message_center_panel.visible) \
			or (unit_roster_panel != null and unit_roster_panel.visible) \
			or not _modal_pause_snapshot_valid:
		return
	game.set("paused", _modal_previous_game_paused)
	get_tree().paused = _modal_previous_tree_paused
	pause_panel.visible = _modal_previous_pause_panel_visible
	_modal_pause_snapshot_valid = false
	update_pause_button()


func _build_debug_panel() -> void:
	debug_panel = get_node("HUDRoot/DebugPanel") as PanelContainer
	debug_panel.theme = pixel_theme
	_apply_hud_panel_style(debug_panel)
	debug_panel.custom_minimum_size = Vector2(340, 10)
	debug_label = get_node("HUDRoot/DebugPanel/Layout/DebugLabel") as Label


func set_debug_visible(value: bool) -> void:
	if debug_panel != null:
		debug_panel.visible = value


func update_debug(text: String) -> void:
	if debug_label != null:
		debug_label.text = text


func _build_help_panel() -> void:
	help_panel = get_node("HUDRoot/HelpPanel") as PanelContainer
	help_panel.theme = pixel_theme
	_apply_hud_panel_style(help_panel)
	help_scroll = get_node("HUDRoot/HelpPanel/Layout/HelpScroll") as ScrollContainer
	help_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	help_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var help_content := get_node("HUDRoot/HelpPanel/Layout/HelpScroll/HelpContent") as VBoxContainer
	help_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	help_content.add_theme_constant_override("separation", 2)


func _layout_overlays() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var main_margin := get_node("HUDRoot/MainMargin") as MarginContainer
	main_margin.hide()
	if top_bar != null:
		top_bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
		top_bar.offset_left = 12.0
		top_bar.offset_top = 8.0
		top_bar.offset_right = -12.0
		top_bar.offset_bottom = 56.0
		top_bar.custom_minimum_size = Vector2(0.0, 48.0)
	if wave_start_alert != null:
		wave_start_alert.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		var alert_size := wave_start_alert.get_combined_minimum_size()
		wave_start_alert.position = Vector2(
				(viewport_size.x - alert_size.x) * 0.5,
				top_bar.position.y + top_bar.size.y + 8.0 if top_bar != null else 12.0)
	if right_action_panel != null and right_action_dock != null:
		right_action_dock.custom_minimum_size.x = minf(142.0,
				maxf(0.0, viewport_size.x - 24.0))
		right_action_panel.size = right_action_panel.get_combined_minimum_size()
		right_action_panel.position = Vector2(
				maxf(12.0, viewport_size.x - right_action_panel.size.x - 12.0),
				maxf(12.0, viewport_size.y - right_action_panel.size.y - 12.0))
	var center_area_right := right_action_panel.position.x - 12.0 \
			if right_action_panel != null else viewport_size.x - 12.0
	var context_center_x := viewport_size.x * 0.5
	if squad_panel != null:
		squad_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		var squad_size := squad_panel.get_combined_minimum_size()
		squad_panel.size = squad_size
		squad_panel.position = Vector2(
				maxf(8.0, context_center_x - squad_size.x * 0.5),
				maxf(8.0, viewport_size.y - squad_size.y - 10.0))
	if command_panel != null:
		command_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		var command_size := command_panel.get_combined_minimum_size()
		command_panel.size = command_size
		var command_bottom := squad_panel.position.y - 10.0 if squad_panel != null \
				else viewport_size.y - 78.0
		command_panel.position = Vector2(
				maxf(8.0, context_center_x - command_size.x * 0.5),
				maxf(8.0, command_bottom - command_size.y))
	if selection_summary_panel != null:
		selection_summary_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		selection_summary_panel.custom_minimum_size.x = minf(
				940.0, maxf(280.0, center_area_right - 24.0))
		var summary_size := selection_summary_panel.get_combined_minimum_size()
		selection_summary_panel.size = summary_size
		var summary_bottom := command_panel.position.y - 8.0 \
				if command_panel != null else viewport_size.y - 76.0
		selection_summary_panel.position = Vector2(
				context_center_x - summary_size.x * 0.5,
				maxf(8.0, summary_bottom - summary_size.y))
	if gate_panel != null:
		gate_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		var gate_size := gate_panel.get_combined_minimum_size()
		gate_size.x = minf(gate_size.x, center_area_right - 24.0)
		gate_panel.size = gate_size
		gate_panel.position = Vector2(
				context_center_x - gate_size.x * 0.5,
				maxf(8.0, viewport_size.y - gate_size.y - 12.0))
	if message_inbox_button != null:
		message_inbox_button.custom_minimum_size = Vector2(44.0, 44.0)
	if saved_messages_panel != null:
		var drawer_size := Vector2(
				minf(340.0, maxf(260.0, viewport_size.x - 24.0)),
				minf(420.0, maxf(280.0, viewport_size.y - 24.0)))
		saved_messages_panel.custom_minimum_size = drawer_size
		saved_messages_panel.size = drawer_size
		saved_messages_panel.position = Vector2(
				maxf(12.0, viewport_size.x - drawer_size.x - 12.0), 12.0)
	if help_panel != null:
		var help_size := Vector2(
				minf(700.0, maxf(320.0, viewport_size.x - 32.0)),
				minf(460.0, maxf(260.0, viewport_size.y - 64.0)))
		help_panel.custom_minimum_size = help_size
		help_panel.size = help_size
		help_panel.position = Vector2((viewport_size.x - help_size.x) * 0.5, 32.0)
		help_scroll.custom_minimum_size.y = maxf(180.0, help_size.y - 48.0)
	if warning_panel != null:
		var warning_width := minf(318.0, maxf(250.0, viewport_size.x * 0.34))
		warning_panel.custom_minimum_size.x = warning_width
		warning_feed.custom_minimum_size.x = warning_width - 24.0
		for child in warning_feed.get_children():
			if child is Button:
				child.custom_minimum_size.x = warning_width - 24.0
				if child.get_child_count() > 0 and child.get_child(0) is Label:
					(child.get_child(0) as Label).custom_minimum_size.x = \
							warning_width - 44.0
		warning_panel.size = warning_panel.get_combined_minimum_size()
		var warning_anchor_y := top_bar.position.y + top_bar.size.y + 8.0 \
				if top_bar != null else 12.0
		var right_edge := viewport_size.x - 12.0
		warning_panel.position = Vector2(
				right_edge - warning_width,
				maxf(12.0, warning_anchor_y))
	if expanded_notification_panel != null:
		var popup_size := expanded_notification_panel.get_combined_minimum_size()
		expanded_notification_panel.size = popup_size
		var popup_right := right_action_panel.get_global_rect().position.x - 8.0 \
				if right_action_panel != null else viewport_size.x - 12.0
		expanded_notification_panel.position = Vector2(
				maxf(12.0, popup_right - popup_size.x),
				maxf(12.0, (viewport_size.y - popup_size.y) * 0.5))
	if pause_panel != null:
		var pause_size := Vector2(
				minf(380.0, maxf(240.0, viewport_size.x - 32.0)),
				minf(380.0, maxf(220.0, viewport_size.y - 32.0)))
		pause_panel.custom_minimum_size = pause_size
		pause_panel.size = pause_size
		pause_panel.position = (viewport_size - pause_size) * 0.5
	if message_center_panel != null:
		var message_size := Vector2(
				minf(900.0, maxf(320.0, viewport_size.x - 32.0)),
				minf(560.0, maxf(280.0, viewport_size.y - 40.0)))
		message_center_panel.custom_minimum_size = message_size
		message_center_panel.size = message_size
		message_center_panel.position = (viewport_size - message_size) * 0.5
	if unit_roster_panel != null:
		var roster_size := Vector2(
				minf(560.0, maxf(320.0, viewport_size.x - 32.0)),
				minf(560.0, maxf(280.0, viewport_size.y - 40.0)))
		unit_roster_panel.custom_minimum_size = roster_size
		unit_roster_panel.size = roster_size
		unit_roster_panel.position = (viewport_size - roster_size) * 0.5


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo \
			or not event.is_action_pressed("game_cancel"):
		return
	if message_center_panel != null and message_center_panel.visible:
		_close_message_center()
	elif unit_roster_panel != null and unit_roster_panel.visible:
		_close_unit_roster()
	elif saved_messages_panel != null and saved_messages_panel.visible:
		_close_saved_messages_panel()
	elif help_panel != null and help_panel.visible:
		help_panel.visible = false
	elif bool(game.get("paused")):
		game.toggle_pause()
	else:
		return
	get_viewport().set_input_as_handled()


func toggle_help() -> void:
	if help_panel != null:
		help_panel.visible = not help_panel.visible


func _build_save_panel() -> void:
	save_bar = get_node("HUDRoot/SaveBar") as GridContainer
	save_bar.theme = pixel_theme
	save_bar.columns = 3
	save_bar.add_theme_constant_override("h_separation", 4)
	save_bar.add_theme_constant_override("v_separation", 4)
	save_bar.custom_minimum_size = Vector2(0.0, 0.0)
	for slot in range(1, 4):
		var save_button := save_bar.get_node("SaveSlot%d" % slot) as Button
		PixelThemeScript.apply_square_button_skin(save_button)
		save_button.custom_minimum_size = Vector2(44.0, 44.0)
		save_button.text = ""
		save_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
		save_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		save_button.tooltip_text = "Сохранить игру в слот %d" % slot
		if save_button.icon == null:
			save_button.icon = PixelThemeScript.frame_texture(&"icons", "icon/save")
		save_button.pressed.connect(game.save_slot.bind(slot))
		var load_button := save_bar.get_node("LoadSlot%d" % slot) as Button
		PixelThemeScript.apply_square_button_skin(load_button)
		load_button.custom_minimum_size = Vector2(44.0, 44.0)
		load_button.text = ""
		load_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
		load_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		load_button.tooltip_text = "Загрузить игру из слота %d" % slot
		if load_button.icon == null:
			load_button.icon = PixelThemeScript.frame_texture(&"icons", "icon/load")
		load_button.pressed.connect(game.load_slot.bind(slot))
	var parent := save_bar.get_parent()
	if parent != null:
		parent.remove_child(save_bar)
	right_action_layout.add_child(save_bar)
	save_bar.visibility_changed.connect(_layout_overlays)


func _build_pause_panel() -> void:
	pause_panel = get_node("HUDRoot/PausePanel") as PanelContainer
	pause_panel.theme = pixel_theme
	_apply_hud_panel_style(pause_panel)
	pause_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	pause_panel.custom_minimum_size = Vector2(380, 380)
	var layout := get_node("HUDRoot/PausePanel/Layout") as VBoxContainer
	var settings_button := layout.get_node_or_null("SettingsButton") as Button
	if settings_button == null:
		settings_button = Button.new()
		settings_button.name = "SettingsButton"
		settings_button.text = "Настройки"
		settings_button.custom_minimum_size = Vector2(0, 44)
		layout.add_child(settings_button)
		layout.move_child(settings_button, maxi(0, layout.get_child_count() - 2))
	var buttons := [
		["ContinueButton", "icon/play", game.toggle_pause],
		["RoutesButton", "icon/trade", game.toggle_supply_routes],
		["SaveButton", "icon/save", game.toggle_save_menu],
		["SettingsButton", "icon/settings", _open_settings_screen],
		["RestartButton", "icon/battle", game.restart_current_game],
	]
	for entry in buttons:
		var button := layout.get_node(entry[0]) as Button
		var skin := "wood"
		if entry[0] == "ContinueButton":
			skin = "green"
		elif entry[0] == "RestartButton":
			skin = "red"
		PixelThemeScript.apply_button_skin(button, skin)
		if button.icon == null:
			button.icon = PixelThemeScript.frame_texture(&"icons", entry[1])
		button.pressed.connect(entry[2])


func _open_settings_screen() -> void:
	if is_instance_valid(settings_screen):
		return
	settings_screen = SettingsScreenScript.new()
	settings_screen.name = "SettingsScreen"
	settings_screen.closed.connect(_on_settings_screen_closed)
	add_child(settings_screen)


func _on_settings_screen_closed() -> void:
	settings_screen = null
