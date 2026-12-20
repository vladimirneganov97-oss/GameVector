extends Node2D
## Основной контроллер. Строительство зданий УДАЛЕНО: экономия держится на еде —
## обозы идут к замку во время осады, рейдеры врага их перехватывают.
## Кнопок на старте нет: мышь (выделение/приказы) + горячие клавиши.
## DEV-режим: F1 справка, F3 отладка, F4 волна, F5 зачистка, F6 ресурсы,
## F9 скорость времени, F10 обоз, F12 рестарт.
## U — галерея меню (все сразу), I — меню по одному, P — код позиций.

const WorldMapScript = preload("res://scripts/world_map.gd")
const SaveManagerScript = preload("res://scripts/save_manager.gd")
const HistoricalEventManagerScript = preload("res://scripts/historical_event_manager.gd")
const DiplomaticManagerScript = preload("res://scripts/diplomatic_manager.gd")
const ComicCutsceneManagerScript = preload("res://scripts/comic_cutscene_manager.gd")
const FortificationSystem = preload("res://scripts/worldgen/fortification_system.gd")
const PoliticalCourseWindowScene = preload("res://scenes/ui/political_course_window.tscn")
const DiplomaticWindowScene = preload("res://scenes/ui/diplomatic_window.tscn")
const BattleUnitScene = preload("res://scenes/units/battle_unit.tscn")
const TownResidentScene = preload("res://scenes/units/town_resident.tscn")
const ArrowProjectileScene = preload("res://scenes/units/arrow_projectile.tscn")
const DevMenuGalleryScript = preload("res://scripts/dev_menu_gallery.gd")
const WaveReportScript = preload("res://scripts/wave_report.gd")
const WaveIntelMarkersScript = preload("res://scripts/wave_intel_markers.gd")
const STARTING_FOOD := 1200.0
const MAP_SIZES := [
	Vector2i(128, 92),
	Vector2i(144, 102),
	Vector2i(192, 132),
]
const UNIT_SPATIAL_CELL_SIZE := 128.0
const UNIT_SPATIAL_REFRESH_INTERVAL := 0.16
const MAX_UNIT_PATH_REQUESTS_PER_FRAME := 4
const UI_REFRESH_INTERVAL := 0.2
## Лимит пула переиспользуемых BattleUnit на пару «faction|kind»: погибшие
## юниты скрываются и переиспользуются spawn_unit вместо queue_free.
const BATTLE_UNIT_POOL_LIMIT_PER_KIND := 24

var world_map: WorldMap
var prepared_procedural_houses: Node2D
var save_manager: SaveManager
var director: AIDirector
## Счётчики текущей волны для окна итога: убитые, потери, ресурсы и укрепления на старте.
var _wave_stats: Dictionary = {}
var _night_tint: CanvasModulate
var council: ReinforcementCouncil
var supply_routes_menu: SupplyRoutesMenu
var deployment_menu: InitialDeploymentMenu
var course_manager: PoliticalCourseManager
var historical_event_manager: HistoricalEventManager
var diplomatic_manager: DiplomaticManager
var comic_cutscene_manager: ComicCutsceneManager
var political_course_window: CanvasLayer
var diplomatic_window: CanvasLayer
var _hud_gate_context_warning_emitted := false
## Припасы из совета: стрелы/броня/оружие — стековые бонусы гарнизону.
var supply_stocks := {"arrows": 0, "armor": 0, "weapons": 0}
## Прокачка из Военного совета: уровни улучшений на всю партию.
var upgrade_levels := {
	"walls": 0, "garrison": 0, "marksmen": 0, "smithy": 0, "spirit": 0, "granary": 0
}
## Каталог улучшений: id, метка, описание, макс. уровень, цена за уровень.
const UPGRADE_CATALOG := [
	{
		"id": "walls",
		"branch": "defense",
		"label": "Защита от лестниц",
		"desc": "Вражеским отрядам нужно на 15% больше времени для подъёма за уровень",
		"levels": 3,
		"cost": [60, 100, 160]
	},
	{
		"id": "garrison",
		"branch": "defense",
		"label": "Щиты гарнизона",
		"desc": "Защитники +3% блока за уровень",
		"requires": {"walls": 1},
		"levels": 3,
		"cost": [50, 90, 140]
	},
	{
		"id": "smithy",
		"branch": "army",
		"label": "Кузница",
		"desc": "Всё войско +5% урона за уровень",
		"levels": 2,
		"cost": [80, 140]
	},
	{
		"id": "marksmen",
		"branch": "army",
		"label": "Стрельба",
		"desc": "Лучники и арбалетчики +10% урона за уровень",
		"requires": {"smithy": 1},
		"levels": 3,
		"cost": [55, 95, 150]
	},
	{
		"id": "spirit",
		"branch": "army",
		"label": "Боевой дух",
		"desc": "Скорость атаки +8% за уровень",
		"requires": {"marksmen": 1},
		"levels": 2,
		"cost": [70, 120]
	},
	{
		"id": "granary",
		"branch": "economy",
		"label": "Амбар",
		"desc": "+30 еды после каждой волны за уровень",
		"levels": 2,
		"cost": [40, 70]
	},
]
var rng := RandomNumberGenerator.new()

var resources := {
	"gold": 120, "food": STARTING_FOOD, "population": 30, "wood": 120, "stone": 80
}

var wave := 0
var build_time := 45.0
var current_phase := &"build"
var active_save_slot := 1
var paused := false
var paused_by_menu := false
var score := 0
var victory_wave_target := 10
var elapsed_time := 0.0
var difficulty_level := 1
var game_map_size := 1
var configured_save_slot := 1
var profile_name := ""
var tutorial_enabled := true
var fast_resources_enabled := false
var campaign_mode := false
var map_ambience: Array[String] = []
var starving := false
var course_aura_timer := 0.0
var unit_spatial_timer := 0.0
var ui_refresh_timer := 0.0
var unit_spatial_hash: Dictionary = {}
var _spatial_active_cells: Array[Vector2i] = []
var active_units: Array[BattleUnit] = []
var camera_visible_rect := Rect2()
var _battle_unit_pool: Dictionary = {}  # «faction|kind» → Array[BattleUnit] (вне группы battle_units)
var unit_path_requests: Array[int] = []
var unit_path_request_head := 0
var queued_unit_path_units: Dictionary = {}
var ranged_projectile_pool: Array[ArrowProjectile] = []
var camera: Camera2D
var ui: CanvasLayer
var status_label: Label
var resource_label: Label
var phase_label: Label
var save_bar: GridContainer
var pause_panel: PanelContainer
var map_renderer: MapRenderer
var unit_commands: UnitCommandController
var hud: GameHUD
var menu_gallery: DevMenuGallery
var debug_visible := false
## Ворота замка: открыты по умолчанию; закрытые блокируют проход юнитов.
var gate_open := true
## Точка отсчёта этапов запуска: логи помогают найти зависание при загрузке.
var _boot_ms := 0


func _boot_log(message: String) -> void:
	GameLogger.info(message, "game/boot", {"ms": Time.get_ticks_msec() - _boot_ms})
	print("[ЗАГРУЗКА +%5d мс] %s" % [Time.get_ticks_msec() - _boot_ms, message])


func _ready() -> void:
	_boot_ms = Time.get_ticks_msec()
	_boot_log("старт _ready")
	rng.randomize()
	save_manager = SaveManagerScript.new()
	apply_pending_setup()
	var selected_size: Vector2i = MAP_SIZES[game_map_size]
	if world_map == null:
		world_map = WorldMapScript.new()
		var menu_script := load("res://scripts/menu.gd")
		var map_seed := int(menu_script.pending_config.get("seed", 0))
		_boot_log(
			"генерация мира %dx%d (seed %d)..." % [selected_size.x, selected_size.y, map_seed]
		)
		world_map.generate(selected_size.x, selected_size.y, map_seed)
		_boot_log("мир сгенерирован")
	else:
		_boot_log("используется подготовленная карта, seed %d" % world_map.seed_value)
	map_ambience = _get_map_ambience()
	camera = get_node("Camera2D") as Camera2D
	camera.position = world_map.to_world(world_map.castle_position)
	camera.zoom = Vector2(0.55, 0.55)
	map_renderer = get_node("MapRenderer") as MapRenderer
	if is_instance_valid(prepared_procedural_houses):
		var old_parent := prepared_procedural_houses.get_parent()
		if old_parent != null:
			old_parent.remove_child(prepared_procedural_houses)
		prepared_procedural_houses.name = "ProceduralHouses"
		prepared_procedural_houses.visible = true
		map_renderer.add_child(prepared_procedural_houses)
		map_renderer.procedural_houses = prepared_procedural_houses
	_boot_log("настройка рендерера карты...")
	map_renderer.setup(world_map)
	_boot_log("рендерер готов")
	unit_commands = get_node("UnitCommandController") as UnitCommandController
	unit_commands.setup(self)
	_boot_log("создание интерфейса...")
	create_ui()
	_boot_log("интерфейс готов")
	director = get_node("AIDirector") as AIDirector
	director.setup(self)
	director.warning.connect(hud.add_warning)
	director.modifier_changed.connect(_on_wave_modifier_changed)
	course_manager = get_node("PoliticalCourseManager") as PoliticalCourseManager
	course_manager.setup(self)
	historical_event_manager = HistoricalEventManagerScript.new() as HistoricalEventManager
	historical_event_manager.name = "HistoricalEventManager"
	add_child(historical_event_manager)
	if not historical_event_manager.setup(self, course_manager):
		GameLogger.error("Не удалось инициализировать события кампании", "game",
				{"scene": "game"})
		push_error("Game: historical campaign events could not be initialized")
	diplomatic_manager = DiplomaticManagerScript.new() as DiplomaticManager
	diplomatic_manager.setup(self, course_manager)
	comic_cutscene_manager = ComicCutsceneManagerScript.new() as ComicCutsceneManager
	comic_cutscene_manager.name = "ComicCutsceneManager"
	add_child(comic_cutscene_manager)
	comic_cutscene_manager.setup(course_manager)
	course_manager.comic_cutscene_manager = comic_cutscene_manager
	political_course_window = PoliticalCourseWindowScene.instantiate() as CanvasLayer
	add_child(political_course_window)
	political_course_window.setup(course_manager)
	diplomatic_window = DiplomaticWindowScene.instantiate() as CanvasLayer
	add_child(diplomatic_window)
	diplomatic_window.setup(diplomatic_manager, course_manager)
	council = get_node("UI/ReinforcementCouncil") as ReinforcementCouncil
	council.setup(self)
	supply_routes_menu = get_node("UI/SupplyRoutesMenu") as SupplyRoutesMenu
	supply_routes_menu.setup(self)
	deployment_menu = get_node("UI/DeploymentMenu") as InitialDeploymentMenu
	deployment_menu.setup(self, unit_commands)
	unit_commands.reset_deployment_reserve()
	_boot_log("расселение жителей города...")
	_spawn_town_residents()
	_boot_log("жители расселены")
	apply_supply_buffs()
	if campaign_mode and course_manager.enabled:
		course_manager.begin_campaign()
		course_manager.events_held = true
		historical_event_manager.begin_campaign()
	current_phase = &"build"
	queue_redraw()
	add_to_group("game_world")
	Sfx.music_for("build", "", false, 1, map_ambience)
	_setup_menu_gallery()
	deployment_menu.begin_deployment()
	var intel_markers := WaveIntelMarkersScript.new()
	intel_markers.name = "WaveIntelMarkers"
	add_child(intel_markers)
	intel_markers.setup(self)
	director.plan_next_wave(wave + 1)
	_boot_log("игровой мир полностью готов")


## DEV-галерея меню (U/I/P): показывает все меню поверх 2D-сцены для просмотра
## и правки. Совет — полноэкранный, поэтому только в режиме «по одному» (I).
func _setup_menu_gallery() -> void:
	menu_gallery = DevMenuGalleryScript.new()
	add_child(menu_gallery)
	menu_gallery.setup(
		[
			{
				"name": "Пауза (Esc)",
				"node": hud.pause_panel,
				"draggable": true,
				"code": "pause_panel"
			},
			{
				"name": "Справка (F1)",
				"node": hud.help_panel,
				"draggable": true,
				"code": "help_panel"
			},
			{
				"name": "Сохранение (F2)",
				"node": hud.save_bar,
				"draggable": true,
				"code": "save_bar"
			},
			{
				"name": "DEV-панель (F3)",
				"node": hud.debug_panel,
				"draggable": true,
				"code": "debug_panel"
			},
			{
				"name": "Лента событий",
				"node": hud.warning_feed,
				"draggable": true,
				"code": "warning_feed"
			},
			{
				"name": "Команды войск",
				"node": hud.command_bar,
				"draggable": false,
				"code": "command_bar"
			},
			{"name": "Щиты отрядов", "node": hud.unit_bar, "draggable": false, "code": ""},
			{
				"name": "Военный совет (C)",
				"node": council,
				"draggable": false,
				"code": "",
				"solo_only": true,
				"show": func(): council.open("⚑ Военный совет — просмотр"),
				"hide": func(): council.close()
			},
			{
				"name": "Карта поставок (M)",
				"node": supply_routes_menu,
				"draggable": false,
				"code": "",
				"solo_only": true,
				"show": func(): supply_routes_menu.open(),
				"hide": func(): supply_routes_menu.close()
			},
		],
		true
	)


func apply_pending_setup() -> void:
	var menu_script := load("res://scripts/menu.gd")
	var config: Dictionary = menu_script.pending_config
	if config.is_empty():
		return
	var prepared_map: Variant = config.get("world_map")
	if prepared_map is WorldMap:
		world_map = prepared_map
	var prepared_houses: Variant = config.get("procedural_houses_node")
	if prepared_houses is Node2D:
		prepared_procedural_houses = prepared_houses
	difficulty_level = int(config["difficulty"])
	game_map_size = int(config["map_size"])
	configured_save_slot = int(config["save_slot"])
	active_save_slot = configured_save_slot
	profile_name = str(config.get("profile_name", ""))
	victory_wave_target = int(config["wave_count"]) if int(config["wave_count"]) > 0 else 999
	tutorial_enabled = bool(config["tutorial"])
	fast_resources_enabled = bool(config["fast_resources"])
	campaign_mode = bool(config.get("campaign_mode", false))


func create_ui() -> void:
	hud = get_node("UI/GameHUD") as GameHUD
	hud.setup(self, unit_commands)
	ui = hud
	status_label = hud.status_label
	resource_label = hud.resource_label
	phase_label = hud.phase_label
	save_bar = hud.save_bar
	pause_panel = hud.pause_panel
	update_ui()


func castle_center() -> Vector2:
	return world_map.to_world(world_map.castle_position)


func _get_map_ambience() -> Array[String]:
	var result: Array[String] = []
	if not world_map.river_cells.is_empty():
		result.append("amb_river")
	var forest_cells := 0
	for y in range(world_map.rows):
		for x in range(world_map.columns):
			if world_map.get_tile(x, y) == WorldMap.Tile.FOREST:
				forest_cells += 1
				if forest_cells >= 16:
					result.append("amb_forest")
					break
		if forest_cells >= 16:
			break
	for building: Dictionary in world_map.buildings:
		if str(building.get("kind", "")) == "market":
			result.append("amb_market")
			break
	return result


func deploy_siege_ladder(cell: Vector2i, approach_cell: Vector2i = Vector2i.ZERO) -> void:
	if map_renderer == null:
		return
	var ladder_exists := map_renderer.siege_ladders.has(cell)
	map_renderer.add_siege_ladder(cell, approach_cell)
	if not ladder_exists and map_renderer.siege_ladders.has(cell):
		Sfx.siege_engine("ladder", "attach", world_map.to_world(cell))


func enemy_ladder_climb_multiplier() -> float:
	return 1.0 + 0.15 * float(upgrade_levels.get("walls", 0))


func get_wagons() -> Array:
	return director.get_wagons() if director != null else []


func get_units_near(position: Vector2, radius: float, faction: StringName = &"") -> Array:
	var nearby: Array = []
	get_units_near_into(position, radius, nearby, faction)
	return nearby


## Заполняет переданный results без выделения нового массива. Вызывается из
## горячих циклов BattleUnit (сепарация, поиск целей, навигация) — используется
## при наличии (unit.gd проверяет has_method и падает обратно на get_units_near).
func get_units_near_into(position: Vector2, radius: float, results: Array,
		faction: StringName = &"") -> void:
	results.clear()
	if unit_spatial_hash.is_empty():
		_refresh_unit_spatial_hash()
	var min_cell := Vector2i(
		floori((position.x - radius) / UNIT_SPATIAL_CELL_SIZE),
		floori((position.y - radius) / UNIT_SPATIAL_CELL_SIZE)
	)
	var max_cell := Vector2i(
		floori((position.x + radius) / UNIT_SPATIAL_CELL_SIZE),
		floori((position.y + radius) / UNIT_SPATIAL_CELL_SIZE)
	)
	var radius_squared := radius * radius
	for cell_y in range(min_cell.y, max_cell.y + 1):
		for cell_x in range(min_cell.x, max_cell.x + 1):
			var key := Vector2i(cell_x, cell_y)
			if not unit_spatial_hash.has(key):
				continue
			var cell_units: Array = unit_spatial_hash[key]
			for unit in cell_units:
				if not is_instance_valid(unit) or unit.v2_dying >= 0.0:
					continue
				if faction != &"" and unit.faction != faction:
					continue
				if position.distance_squared_to(unit.global_position) <= radius_squared:
					results.append(unit)


func _update_camera_visible_rect() -> void:
	if camera == null:
		camera_visible_rect = Rect2()
		return
	var vp_size := get_viewport_rect().size
	var inv_zoom := Vector2(1.0 / maxf(camera.zoom.x, 0.01), 1.0 / maxf(camera.zoom.y, 0.01))
	var half_size := vp_size * inv_zoom * 0.5 + Vector2(160.0, 160.0)
	var center := camera.get_screen_center_position()
	camera_visible_rect = Rect2(center - half_size, half_size * 2.0)


func _refresh_unit_spatial_hash() -> void:
	for cell_key in _spatial_active_cells:
		var bucket: Array = unit_spatial_hash[cell_key]
		bucket.clear()
	_spatial_active_cells.clear()
	if active_units.is_empty():
		for node in get_tree().get_nodes_in_group("battle_units"):
			if node is BattleUnit and is_instance_valid(node) and node.v2_dying < 0.0:
				active_units.append(node)
	for i in range(active_units.size() - 1, -1, -1):
		var unit: BattleUnit = active_units[i]
		if not is_instance_valid(unit) or unit.in_object_pool or unit.v2_dying >= 0.0:
			active_units.remove_at(i)
			continue
		var cell := Vector2i(
			floori(unit.global_position.x / UNIT_SPATIAL_CELL_SIZE),
			floori(unit.global_position.y / UNIT_SPATIAL_CELL_SIZE)
		)
		var bucket: Array
		if unit_spatial_hash.has(cell):
			bucket = unit_spatial_hash[cell]
		else:
			bucket = []
			unit_spatial_hash[cell] = bucket
		if bucket.is_empty():
			_spatial_active_cells.append(cell)
		bucket.append(unit)


func on_wagon_arrived(food: float) -> void:
	if course_manager != null and course_manager.enabled:
		food *= course_manager.get_modifier("wagon_food_mult")
	resources["food"] = float(resources["food"]) + food
	hud.add_warning("🛒 Обоз дошёл до замка: +%d еды" % int(food))


func on_general_slain() -> void:
	score += 150
	if course_manager != null and course_manager.enabled:
		course_manager.add_will(1)


func _unhandled_input(event: InputEvent) -> void:
	if course_manager != null and course_manager.is_event_open():
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			unit_commands.handle_input(event)
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			camera.zoom = Vector2(
				clampf(camera.zoom.x * 1.1, 0.25, 2.2), clampf(camera.zoom.y * 1.1, 0.25, 2.2)
			)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			camera.zoom = Vector2(
				clampf(camera.zoom.x / 1.1, 0.25, 2.2), clampf(camera.zoom.y / 1.1, 0.25, 2.2)
			)
	elif event is InputEventMouseButton and not event.pressed:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			unit_commands.handle_input(event)
	elif event is InputEventMouseMotion:
		unit_commands.handle_input(event)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.is_action_pressed("game_cancel"):
			if supply_routes_menu != null and supply_routes_menu.visible:
				supply_routes_menu.close()
			elif council != null and council.visible:
				council.close()
			else:
				toggle_pause()
		elif event.is_action_pressed("game_help"):
			hud.toggle_help()
		elif event.is_action_pressed("game_save"):
			save_slot(active_save_slot)
		elif event.is_action_pressed("game_debug"):
			toggle_debug()
		elif event.is_action_pressed("game_next_wave"):
			dev_next_wave()
		elif event.is_action_pressed("game_clear_enemies"):
			dev_clear_enemies()
		elif event.is_action_pressed("game_add_resources"):
			dev_resources()
		elif event.is_action_pressed("game_timescale"):
			dev_timescale()
		elif event.is_action_pressed("game_spawn_wagon"):
			dev_spawn_wagon()
		elif event.is_action_pressed("game_fullscreen"):
			toggle_fullscreen()
		elif event.is_action_pressed("game_restart"):
			restart_current_game()
		elif event.is_action_pressed("game_council"):
			toggle_council()
		elif event.is_action_pressed("game_supply_routes"):
			toggle_supply_routes()
		elif event.is_action_pressed("game_toggle_gate"):
			toggle_gate()
		else:
			var direction := Vector2.ZERO
			if event.is_action_pressed("camera_move_up"):
				direction.y -= 1
			elif event.is_action_pressed("camera_move_down"):
				direction.y += 1
			elif event.is_action_pressed("camera_move_left"):
				direction.x -= 1
			elif event.is_action_pressed("camera_move_right"):
				direction.x += 1
			if direction != Vector2.ZERO:
				camera.position += direction * 55.0 \
						* SettingsManager.get_camera_speed_multiplier()


## ---------- DEV-режим (проверка нововведений без ожидания) ----------


func toggle_debug() -> void:
	debug_visible = not debug_visible
	hud.set_debug_visible(debug_visible)


func dev_next_wave() -> void:
	if current_phase == &"build":
		start_siege()
	else:
		status_label.text = "DEV: осада уже идёт"


func dev_clear_enemies() -> void:
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if unit is BattleUnit and unit.faction == &"enemy" and is_instance_valid(unit):
			unit.queue_free()
	status_label.text = "DEV: враги зачищены"


func dev_resources() -> void:
	resources["food"] = float(resources["food"]) + 1000.0
	resources["gold"] = int(resources["gold"]) + 500
	status_label.text = "DEV: +1000 еды, +500 золота"


func dev_timescale() -> void:
	var scale := 3.0 if Engine.time_scale < 2.0 else 1.0
	Engine.time_scale = scale
	if hud != null:
		hud.update_speed_buttons()
	status_label.text = "DEV: скорость времени ×%d" % int(scale)


func dev_spawn_wagon() -> void:
	if director != null:
		director._spawn_wagon()
		status_label.text = "DEV: обоз отправлен"


func toggle_fullscreen() -> void:
	if (
		DisplayServer.window_get_mode()
		in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func start_siege() -> void:
	if current_phase == &"siege":
		status_label.text = "Осада уже идёт"
		return
	if bool(SettingsManager.get_setting("autosave", false)) and active_save_slot > 0:
		if not save_slot(active_save_slot) and hud != null:
			hud.add_warning("Автосохранение перед волной не удалось.")
	current_phase = &"siege"
	wave += 1
	build_time = 0.0
	if course_manager != null:
		course_manager.on_wave_started(wave)
	var steppe_wave := (
		campaign_mode
		and course_manager != null
		and course_manager.current_year >= 995
		and course_manager.current_year <= 1008
	)
	Sfx.music_for("siege", "", steppe_wave, wave, map_ambience)
	Sfx.wave_start("pecheneg" if steppe_wave else "rus", wave >= victory_wave_target)
	status_label.text = "Волна %d началась!" % wave
	if director != null:
		director.launch_wave(wave)
	_begin_wave_stats()
	apply_supply_buffs()
	map_renderer.add_siege_equipment(wave, world_map.columns, world_map.rows)
	update_ui()
	if hud != null:
		hud.show_wave_start_notification(wave)


func _spawn_town_residents() -> void:
	var walk_cells: Array[Vector2i] = []
	var bounds := world_map.castle_cell_bounds()
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			var cell := Vector2i(x, y)
			if not world_map.castle_contains_cell(cell):
				continue
			var tile: int = world_map.get_tile(x, y)
			if tile in [WorldMap.Tile.COURTYARD, WorldMap.Tile.ROAD]:
				walk_cells.append(cell)
	var homes: Array[Dictionary] = []
	for building in world_map.buildings:
		if bool(building.get("residence", false)):
			var door_cell: Vector2i = building["door_cell"]
			if world_map.is_cell_passable(door_cell, gate_open):
				homes.append(building)
	if walk_cells.is_empty() or homes.is_empty():
		push_warning("Castle town has no walkable cells or resident houses")
		return
	var resident_random := RandomNumberGenerator.new()
	resident_random.seed = world_map.seed_value + 991
	var resident_kinds := [
		"farmer",
		"peasant_man",
		"peasant_woman",
		"child",
		"merchant",
		"blacksmith",
		"builder",
		"priest",
	]
	var landmarks: Array[Vector2] = []
	for building in world_map.buildings:
		var b_kind: String = str(building.get("kind", ""))
		if b_kind in ["chapel", "warehouse"] and building.has("door_cell"):
			var l_cell: Vector2i = building["door_cell"]
			if world_map.is_cell_passable(l_cell, gate_open):
				landmarks.append(world_map.to_world(l_cell))
	var road_cells: Array[Vector2i] = []
	for cell in walk_cells:
		if world_map.get_tile(cell.x, cell.y) == WorldMap.Tile.ROAD:
			road_cells.append(cell)
	var resident_count := clampi(homes.size() + 2, 12, 18)
	for index in resident_count:
		var resident = TownResidentScene.instantiate()
		var kind: String = resident_kinds[index % resident_kinds.size()]
		var palette: String = ["a", "b", "c", "d"][resident_random.randi_range(0, 3)]
		resident.call("setup", world_map, walk_cells, homes, kind, palette, resident_random)
		var home_dict: Dictionary = homes[index % homes.size()]
		var home_world: Vector2 = world_map.to_world(home_dict["door_cell"])
		var patrol: Array[Vector2] = [home_world]
		if not landmarks.is_empty():
			patrol.append(landmarks[index % landmarks.size()])
		if not road_cells.is_empty():
			patrol.append(world_map.to_world(road_cells[(index * 7) % road_cells.size()]))
			patrol.append(world_map.to_world(road_cells[(index * 13 + 3) % road_cells.size()]))
		elif walk_cells.size() >= 2:
			patrol.append(world_map.to_world(walk_cells[(index * 11) % walk_cells.size()]))
		if patrol.size() < 2:
			patrol.append(world_map.to_world(walk_cells[resident_random.randi_range(0, walk_cells.size() - 1)]))
		resident.call("set_patrol_route", patrol, home_world)
		resident.position = home_world
		add_child(resident)


func spawn_unit(kind: StringName, faction: StringName, position: Vector2) -> BattleUnit:
	var unit := _pop_pooled_unit(faction, kind)
	if unit == null:
		unit = BattleUnitScene.instantiate() as BattleUnit
		unit.configure(faction, kind)
		unit.game_ref = self
		add_child(unit)
	else:
		# Повторное использование из пула: _ready уже отработал при первом
		# спавне, configure сбрасывает боевое состояние и восстанавливает спрайт.
		unit.game_ref = self
		unit.configure(faction, kind)
	if (
		faction == &"enemy"
		and course_manager != null
		and course_manager.enabled
		and kind in [&"enemy_cav", &"enemy_champion", &"enemy_general"]
	):
		unit.course_speed_mult = course_manager.get_modifier("enemy_cavalry_speed_mult")
	unit.position = world_map.nearest_passable_world(position, gate_open)
	if faction == &"defender":
		unit.order_mode = &"hold"
		unit.morale_mult = 0.85 if starving else 1.0
	if not unit.died.is_connected(_on_battle_unit_died):
		unit.died.connect(_on_battle_unit_died)
	unit.add_to_group("battle_units")
	if not active_units.has(unit):
		active_units.append(unit)
	unit_spatial_timer = 0.0
	return unit


## Возврат погибшего юнита в пул вместо queue_free: prepare_for_pool()
## отключает узел от группы, сигналов и заявок на подъём по стене, скрывает
## его; следующий spawn_unit той же пары faction|kind переиспользует узел.
func recycle_battle_unit(unit: BattleUnit) -> void:
	if unit == null or not is_instance_valid(unit) or unit.in_object_pool:
		return
	if get_tree() == null:
		unit.queue_free()
		return
	var pool_key := "%s|%s" % [unit.faction, unit.unit_kind]
	var pool: Array = _battle_unit_pool.get(pool_key, [])
	if pool.size() >= BATTLE_UNIT_POOL_LIMIT_PER_KIND:
		unit.queue_free()
		return
	active_units.erase(unit)
	unit.prepare_for_pool()
	pool.append(unit)
	_battle_unit_pool[pool_key] = pool


func _pop_pooled_unit(faction: StringName, kind: StringName) -> BattleUnit:
	var pool_key := "%s|%s" % [faction, kind]
	var pool: Array = _battle_unit_pool.get(pool_key, [])
	var unit: BattleUnit = null
	while not pool.is_empty() and unit == null:
		var candidate: BattleUnit = pool.pop_back()
		if is_instance_valid(candidate):
			unit = candidate
	if pool.is_empty():
		_battle_unit_pool.erase(pool_key)
	return unit


func get_defender_unit_counts() -> Dictionary:
	var counts: Dictionary = {}
	for i in range(active_units.size() - 1, -1, -1):
		var unit: BattleUnit = active_units[i]
		if not is_instance_valid(unit) or unit.in_object_pool:
			active_units.remove_at(i)
			continue
		if unit.faction != &"defender" or unit.v2_dying >= 0.0:
			continue
		counts[unit.unit_kind] = int(counts.get(unit.unit_kind, 0)) + 1
	return counts


func spawn_campaign_invasion(unit_counts: Dictionary, faction: String) -> int:
	if director == null:
		GameLogger.error("Невозможно заспавнить Invasion: нет AIDirector", "game/invasion",
				{"faction": faction})
		push_error("Game: cannot spawn a campaign invasion without the AI director")
		return 0
	return director.spawn_scripted_invasion(unit_counts, faction)


func queue_unit_path_request(unit: BattleUnit) -> void:
	if not is_instance_valid(unit) or not unit.path_request_pending:
		return
	var unit_id := unit.get_instance_id()
	if queued_unit_path_units.has(unit_id):
		return
	queued_unit_path_units[unit_id] = unit
	unit_path_requests.append(unit_id)


func _process_unit_path_requests() -> void:
	var handled := 0
	while (
		unit_path_request_head < unit_path_requests.size()
		and handled < MAX_UNIT_PATH_REQUESTS_PER_FRAME
	):
		var unit_id := unit_path_requests[unit_path_request_head]
		unit_path_request_head += 1
		handled += 1
		var unit := queued_unit_path_units.get(unit_id) as BattleUnit
		queued_unit_path_units.erase(unit_id)
		if not is_instance_valid(unit):
			continue
		if not unit.path_request_pending:
			continue
		unit.resolve_path_request()
	if unit_path_request_head >= unit_path_requests.size():
		unit_path_requests.clear()
		unit_path_request_head = 0
		queued_unit_path_units.clear()
	elif unit_path_request_head >= 64:
		var pending: Array[int] = []
		for index in range(unit_path_request_head, unit_path_requests.size()):
			pending.append(unit_path_requests[index])
		unit_path_requests = pending
		unit_path_request_head = 0


func acquire_ranged_projectile() -> ArrowProjectile:
	while not ranged_projectile_pool.is_empty():
		var projectile: ArrowProjectile = ranged_projectile_pool.pop_back()
		if is_instance_valid(projectile):
			return projectile
	var projectile := ArrowProjectileScene.instantiate() as ArrowProjectile
	add_child(projectile)
	return projectile


func recycle_ranged_projectile(projectile: ArrowProjectile) -> void:
	if not is_instance_valid(projectile) or not projectile.deactivate():
		return
	ranged_projectile_pool.append(projectile)


## ---------- Ворота и стены ----------


func toggle_gate() -> void:
	gate_open = not gate_open
	if world_map != null:
		FortificationSystem.set_gates_open(world_map, gate_open)
	if map_renderer != null:
		map_renderer.set_gate_closed(not gate_open)
	_refresh_gate_hud_context()
	var text := "Ворота закрыты — враг не пройдёт" if not gate_open else "Ворота открыты"
	status_label.text = text
	hud.add_warning("🚪 " + text)


func _refresh_gate_hud_context() -> void:
	if not is_instance_valid(hud):
		return
	for method_name in [
		"update_gate_context",
		"update_status_indicators",
		"_refresh_context_panel",
		"_refresh_gate_panel",
	]:
		if hud.has_method(method_name):
			hud.call(method_name)
			return
	var gate_item := hud.get_node_or_null(
			"HUDRoot/CommandPanel/CommandBar/GateCommand") as Control
	if gate_item != null:
		var is_open := bool(gate_open)
		var gate_label := gate_item.get_node_or_null("Label") as Label
		var gate_button := gate_item.get_node_or_null("Button") as TextureButton
		if gate_label != null:
			gate_label.text = "Закрыть" if is_open else "Открыть"
		if gate_button != null:
			gate_button.tooltip_text = "Открыть ворота" if not is_open \
					else "Закрыть ворота"
		return
	if not _hud_gate_context_warning_emitted:
		_hud_gate_context_warning_emitted = true
		push_warning("Game: HUD script has no gate-context refresh method; "
				+ "gate state changed, but gate controls could not be refreshed.")


func open_political_courses() -> void:
	if political_course_window != null and course_manager != null and course_manager.enabled:
		political_course_window.open()


func open_diplomacy() -> void:
	if diplomatic_window != null and campaign_mode:
		diplomatic_window.open()


## ---------- Военный совет: прокачка, наём, припасы ----------


func toggle_council() -> void:
	if council == null:
		return
	if current_phase != &"build":
		status_label.text = "Военный совет доступен только между волнами (C)"
		return
	if council.visible:
		council.close()
	else:
		if supply_routes_menu != null and supply_routes_menu.visible:
			supply_routes_menu.close()
		council.open("⚑ Военный совет — волна %d отражена" % wave)


func toggle_supply_routes() -> void:
	if supply_routes_menu != null:
		supply_routes_menu.toggle()


## Покупка улучшения: true — куплено (золото списано, эффект применён).
func apply_upgrade(id: String) -> bool:
	var spec: Dictionary = {}
	for entry in UPGRADE_CATALOG:
		if str(entry["id"]) == id:
			spec = entry
			break
	if spec.is_empty():
		return false
	var level := int(upgrade_levels.get(id, 0))
	if level >= int(spec["levels"]):
		return false
	if not upgrade_requirements_met(id):
		return false
	var price := int(spec["cost"][level])
	if int(resources["gold"]) < price:
		return false
	resources["gold"] = int(resources["gold"]) - price
	upgrade_levels[id] = level + 1
	_apply_upgrade_effects(id, level + 1)
	return true


func upgrade_requirements_met(id: String) -> bool:
	var current_level := int(upgrade_levels.get(id, 0))
	if current_level > 0:
		return true
	for spec in UPGRADE_CATALOG:
		if str(spec["id"]) != id:
			continue
		var requirements: Dictionary = spec.get("requires", {})
		for prerequisite_id in requirements:
			if (
				int(upgrade_levels.get(str(prerequisite_id), 0))
				< int(requirements[prerequisite_id])
			):
				return false
		return true
	return false


func _apply_upgrade_effects(id: String, level: int) -> void:
	match id:
		"granary":
			resources["food"] = float(resources["food"]) + 30.0 * float(level)
	# Боевые улучшения бойцам применяет apply_supply_buffs.
	apply_supply_buffs()


func apply_course_upgrade(id: String, levels: int) -> void:
	var spec: Dictionary = {}
	for entry: Dictionary in UPGRADE_CATALOG:
		if str(entry["id"]) == id:
			spec = entry
			break
	if spec.is_empty():
		push_error("Unknown political-course upgrade: %s" % id)
		return
	for _index in maxi(0, levels):
		var current_level := int(upgrade_levels.get(id, 0))
		if current_level >= int(spec["levels"]):
			return
		upgrade_levels[id] = current_level + 1
		_apply_upgrade_effects(id, current_level + 1)


## Точка входа подкреплений: южный конец дороги у ворот (зп карты).
func reinforcement_entry_point() -> Vector2:
	return Vector2(
		world_map.castle_position.x * WorldMap.TILE_SIZE, world_map.rows * WorldMap.TILE_SIZE - 22.0
	)


func on_reinforcement_arrived(payload: Dictionary, castle_name: String) -> void:
	var parts: Array = []
	var entry := reinforcement_entry_point()
	for unit_order in payload["units"]:
		var kind := StringName(str(unit_order["kind"]))
		var count := int(unit_order["count"])
		for i in count:
			spawn_unit(
				kind,
				&"defender",
				entry + Vector2(rng.randf_range(-46.0, 46.0), rng.randf_range(-130.0, -18.0))
			)
		var kind_text := str(unit_order["kind"])
		if council != null:
			kind_text = council.kind_label(kind_text)
		parts.append("%s ×%d" % [kind_text, count])
	for supply in payload["supplies"]:
		var supply_type := str(supply["type"])
		var amount := int(supply["amount"])
		if supply_type == "food":
			if course_manager != null and course_manager.enabled:
				amount = int(round(float(amount) * course_manager.get_modifier("wagon_food_mult")))
			resources["food"] = float(resources["food"]) + float(amount)
			parts.append("еда +%d" % amount)
		else:
			supply_stocks[supply_type] = int(supply_stocks.get(supply_type, 0)) + amount
			parts.append("%s +%d" % [supply_type, amount])
	apply_supply_buffs()
	hud.add_warning("🚩 Подкрепление из %s: %s" % [castle_name, ", ".join(parts)])
	update_ui()


## Пересчёт бонусов припасов и прокачки всем защитникам.
func apply_supply_buffs() -> void:
	var course_modifiers: Dictionary = {}
	if course_manager != null and course_manager.enabled:
		course_modifiers = course_manager.get_modifiers()
	var enemy_cavalry_speed := float(course_modifiers.get("enemy_cavalry_speed_mult", 1.0))
	var smithy_l := float(upgrade_levels.get("smithy", 0))
	var marksmen_l := float(upgrade_levels.get("marksmen", 0))
	var garrison_l := float(upgrade_levels.get("garrison", 0))
	var spirit_l := float(upgrade_levels.get("spirit", 0))
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if not unit is BattleUnit or not is_instance_valid(unit):
			continue
		unit.course_speed_mult = (
			enemy_cavalry_speed
			if (
				unit.faction == &"enemy"
				and unit.unit_kind in [&"enemy_cav", &"enemy_champion", &"enemy_general"]
			)
			else 1.0
		)
		if unit.faction == &"defender":
			var mult := 1.0 + 0.05 * minf(float(supply_stocks["weapons"]), 10.0) + 0.05 * smithy_l
			if unit.unit_kind in [&"archer", &"crossbow", &"horse_archer"]:
				mult += 0.08 * minf(float(supply_stocks["arrows"]), 8.0) + 0.10 * marksmen_l
				mult *= float(course_modifiers.get("ranged_damage_mult", 1.0))
			else:
				mult *= float(course_modifiers.get("melee_damage_mult", 1.0))
			mult *= float(course_modifiers.get("damage_mult", 1.0))
			unit.damage_mult = minf(mult, 2.2)
			unit.extra_block = minf(
				(
					0.03 * float(supply_stocks["armor"])
					+ 0.03 * garrison_l
					+ float(course_modifiers.get("block_add", 0.0))
				),
				0.45
			)
			unit.cooldown_mult = (
				maxf(0.6, 1.0 - 0.08 * spirit_l)
				/ maxf(0.5, float(course_modifiers.get("attack_speed_mult", 1.0)))
			)
			unit.aura_damage_mult = 1.0


## Точки на стенах, равномерно раскиданные по периметру (для гарнизона).
func wall_garrison_points(count: int) -> Array[Vector2]:
	var points: Array[Vector2] = []
	if count <= 0:
		return points
	var ring := world_map.wall_perimeter_length()
	for i in count:
		# +0.5 — не сажаем первого юнита ровно на угловую башню.
		var t := ring * (float(i) + 0.5) / float(count)
		points.append(world_map.wall_point(t))
	return points


func garrison_archers_on_walls() -> int:
	var archers: Array[BattleUnit] = []
	for node in get_tree().get_nodes_in_group("battle_units"):
		if (
			node is BattleUnit
			and is_instance_valid(node)
			and node.faction == &"defender"
			and node.unit_kind == &"archer"
		):
			archers.append(node)
	if archers.is_empty():
		return 0
	var points := wall_garrison_points(archers.size())
	if points.size() != archers.size():
		push_error("Game: failed to allocate wall positions for all archers")
		return 0
	for index in archers.size():
		var unit := archers[index]
		unit.garrison_point = points[index]
		unit.wall_entry_point = Vector2.ZERO
		unit.wall_approach_point = Vector2.ZERO
		unit.order_mode = &"garrison"
	if hud != null:
		hud.add_warning("🏰 Лучники заняли позиции на стенах")
	return archers.size()


func _count_kind(kind: StringName) -> int:
	var count := 0
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if (
			is_instance_valid(unit)
			and unit is BattleUnit
			and unit.faction == &"defender"
			and unit.unit_kind == kind
		):
			count += 1
	return count


func _process(delta: float) -> void:
	_update_camera_visible_rect()
	_process_unit_path_requests()
	elapsed_time += delta
	unit_spatial_timer -= delta
	if unit_spatial_timer <= 0.0:
		_refresh_unit_spatial_hash()
		unit_spatial_timer = UNIT_SPATIAL_REFRESH_INTERVAL
	course_aura_timer += delta
	if course_aura_timer >= 0.25:
		course_aura_timer = 0.0
		_update_course_auras()
	if current_phase == &"build":
		build_time -= delta
		if build_time <= 0.0:
			start_siege()
	elif current_phase == &"siege":
		_tick_starvation(delta)
		check_siege_defeat()
		check_siege_end()
	ui_refresh_timer -= delta
	if ui_refresh_timer <= 0.0:
		ui_refresh_timer = UI_REFRESH_INTERVAL
		update_ui()


func _update_course_auras() -> void:
	var defenders: Array = []
	var heroes: Array = []
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if not unit is BattleUnit or not is_instance_valid(unit) or unit.faction != &"defender":
			continue
		unit.aura_damage_mult = 1.0
		defenders.append(unit)
		if unit.unit_kind == &"bogatyr":
			heroes.append(unit)
	for hero: BattleUnit in heroes:
		for ally: BattleUnit in defenders:
			if (
				ally != hero
				and ally.global_position.distance_squared_to(hero.global_position) <= 14400.0
			):
				ally.aura_damage_mult = 1.1


func _tick_starvation(delta: float) -> void:
	# Еда расходуется гарнизоном во время осады; обозы её привозят.
	var drain_rate := 0.12
	if director != null:
		drain_rate = float(director._cfg("starvation/food_per_second_per_pop", 0.12))
	var drain := drain_rate * float(resources["population"])
	if fast_resources_enabled:
		drain *= 0.5
	if course_manager != null and course_manager.enabled:
		drain *= course_manager.get_modifier("hunger_mult")
	resources["food"] = maxf(0.0, float(resources["food"]) - drain * delta)
	var was_starving := starving
	_set_starving(float(resources["food"]) <= 0.0)
	if starving and not was_starving:
		status_label.text = "ГОЛОД! Гарнизон ослаблен"
		hud.add_warning("💀 Продовольствие кончилось — гарнизон дерётся на 15% слабее!")


func _set_starving(value: bool) -> void:
	if starving == value:
		return
	starving = value
	var morale := 0.85 if starving else 1.0
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if unit is BattleUnit and unit.faction == &"defender":
			unit.morale_mult = morale


## Текущий множитель морали гарнизона (голод → −15%). Источник правды для
## HUD: game_hud._update_top_bar_gauges() вызывает этот метод каждый тик
## обновления интерфейса.
func _current_morale_multiplier() -> float:
	return 0.85 if starving else 1.0


func _count_faction(faction: StringName) -> int:
	var count := 0
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if unit is BattleUnit and unit.faction == faction and is_instance_valid(unit):
			count += 1
	return count


func check_siege_defeat() -> void:
	if current_phase != &"siege":
		return
	var has_enemies := false
	var has_defenders := false
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if not is_instance_valid(unit) or not unit is BattleUnit:
			continue
		if unit.faction == &"enemy":
			has_enemies = true
		elif unit.faction == &"defender":
			has_defenders = true
		if has_enemies and has_defenders:
			return
	if has_enemies:
		defeat()


func check_siege_end() -> void:
	if director != null and director.has_pending_wave_spawns():
		return
	if _count_faction(&"enemy") > 0:
		return
	if director != null:
		director.wave_cleared()
	var wave_reward: Dictionary = director.take_wave_reward() if director != null else {}
	if supply_routes_menu != null:
		supply_routes_menu.on_wave_cleared()
	score += 100
	if course_manager != null:
		course_manager.on_wave_cleared(wave)
	if wave >= victory_wave_target:
		current_phase = &"victory"
		Sfx.wave_end("victory_campaign")
		Sfx.music_for("epilogue", "", false, wave, map_ambience)
		status_label.text = "Победа: замок выдержал все %d волн" % victory_wave_target
		update_ui()
		if course_manager != null:
			course_manager.release_queued_events()
		return
	current_phase = &"build"
	Sfx.wave_end("repelled")
	Sfx.music_for("build", "", false, 1, map_ambience)
	var course_modifiers: Dictionary = {}
	if course_manager != null and course_manager.enabled:
		course_modifiers = course_manager.get_modifiers()
	build_time = 45.0 + float(course_modifiers.get("build_time_add", 0.0))
	resources["gold"] = (
		int(resources["gold"])
		+ int(
			round(
				(
					45.0 * float(course_modifiers.get("wave_gold_mult", 1.0))
					+ float(course_modifiers.get("wave_gold_add", 0.0))
				)
			)
		)
	)
	resources["food"] = (
		float(resources["food"])
		+ 60.0
		+ 30.0 * float(upgrade_levels.get("granary", 0))
		+ float(course_modifiers.get("wave_food_add", 0.0))
	)
	resources["gold"] = int(resources["gold"]) + int(wave_reward.get("gold", 0))
	resources["food"] = float(resources["food"]) + float(wave_reward.get("food", 0))
	var between_wave_healing := float(course_modifiers.get("between_wave_healing", 0.0))
	if between_wave_healing > 0.0:
		for unit in get_tree().get_nodes_in_group("battle_units"):
			if unit is BattleUnit and unit.faction == &"defender" and is_instance_valid(unit):
				unit.hp = minf(unit.max_hp, unit.hp + unit.max_hp * between_wave_healing)
	var militia_count := int(course_modifiers.get("militia_after_wave", 0.0))
	for index in militia_count:
		spawn_unit(
			&"shield",
			&"defender",
			castle_center() + Vector2(rng.randf_range(-48.0, 48.0), rng.randf_range(-32.0, 32.0))
		)
	_set_starving(false)
	status_label.text = "Волна отражена. Началось время подготовки."
	update_ui()
	if bool(SettingsManager.get_setting("autosave", false)) and active_save_slot > 0:
		if not save_slot(active_save_slot) and hud != null:
			hud.add_warning("Автосохранение после волны не удалось.")
	if director != null:
		director.plan_next_wave(wave + 1)
	_show_wave_report(wave_reward)


## ---------- Итог волны, разведка и модификаторы ----------


func _begin_wave_stats() -> void:
	_wave_stats = {
		"enemy_killed": 0,
		"defender_lost": 0,
		"gold": int(resources["gold"]),
		"food": float(resources["food"]),
		"walls": world_map.wall_segments.size(),
		"towers": world_map.towers.size(),
		"time": elapsed_time,
		"score": score,
		"modifier": director.active_modifier if director != null else "",
	}


func _on_battle_unit_died(unit: BattleUnit) -> void:
	if current_phase != &"siege" or unit == null:
		return
	if unit.faction == &"enemy":
		_wave_stats["enemy_killed"] = int(_wave_stats.get("enemy_killed", 0)) + 1
	elif unit.faction == &"defender":
		_wave_stats["defender_lost"] = int(_wave_stats.get("defender_lost", 0)) + 1


func _on_wave_modifier_changed(modifier_id: String) -> void:
	if modifier_id == "night":
		if _night_tint == null or not is_instance_valid(_night_tint):
			_night_tint = CanvasModulate.new()
			_night_tint.name = "NightTint"
			_night_tint.color = Color.WHITE
			add_child(_night_tint)
		create_tween().tween_property(_night_tint, "color", Color(0.5, 0.56, 0.82), 2.5)
	elif _night_tint != null and is_instance_valid(_night_tint):
		var tint := _night_tint
		_night_tint = null
		var tween := create_tween()
		tween.tween_property(tint, "color", Color.WHITE, 1.5)
		tween.tween_callback(tint.queue_free)


func _show_wave_report(reward: Dictionary) -> void:
	if not bool(SettingsManager.get_setting("wave_report", true)):
		_finish_wave_cleanup()
		return
	var report := WaveReportScript.new()
	report.name = "WaveReport"
	add_child(report)
	report.closed.connect(_finish_wave_cleanup)
	report.show_data(_build_wave_report(reward))


## После итога волны открываем военный совет и выпускаем отложенные события.
func _finish_wave_cleanup() -> void:
	if current_phase != &"build":
		return
	if council != null:
		council.open_for_wave()
	if course_manager != null:
		course_manager.release_queued_events()


func _build_wave_report(reward: Dictionary) -> Dictionary:
	var modifier_id := str(_wave_stats.get("modifier", ""))
	return {
		"wave": wave,
		"enemy_killed": int(_wave_stats.get("enemy_killed", 0)),
		"defender_lost": int(_wave_stats.get("defender_lost", 0)),
		"defenders_now": _count_faction(&"defender"),
		"walls_lost": maxi(0, int(_wave_stats.get("walls", 0)) - world_map.wall_segments.size()),
		"towers_lost": maxi(0, int(_wave_stats.get("towers", 0)) - world_map.towers.size()),
		"gold_delta": int(resources["gold"]) - int(_wave_stats.get("gold", 0)),
		"food_delta": int(round(float(resources["food"]) - float(_wave_stats.get("food", 0.0)))),
		"duration": elapsed_time - float(_wave_stats.get("time", elapsed_time)),
		"score_delta": score - int(_wave_stats.get("score", score)),
		"modifier_label": director.modifier_label(modifier_id) if director != null else "",
		"reward_text": _reward_text(reward),
		"next_text": _next_wave_text(),
	}


func _reward_text(reward: Dictionary) -> String:
	var parts: Array[String] = []
	if int(reward.get("gold", 0)) > 0:
		parts.append("%d золота" % int(reward["gold"]))
	if int(reward.get("food", 0)) > 0:
		parts.append("%d еды" % int(reward["food"]))
	return ", ".join(parts) if not parts.is_empty() else "—"


func _next_wave_text() -> String:
	if director == null or director.planned_wave.is_empty():
		return ""
	var info: Dictionary = director.planned_wave
	var side_names: Array[String] = []
	for side in info.get("sides", []):
		side_names.append(AIDirector.SIDE_NAMES[int(side)])
	var text := "Разведка: волна %d ударит на %s" % [int(info.get("wave", 0)), " и ".join(side_names)]
	var modifier_id := str(info.get("modifier", ""))
	if modifier_id != "":
		text += ". %s: %s" % [director.modifier_label(modifier_id), director.modifier_description(modifier_id)]
	return text


func defeat() -> void:
	if current_phase == &"defeat":
		return
	current_phase = &"defeat"
	Sfx.wave_end("defeat")
	Sfx.music_for("epilogue", "", false, wave, map_ambience)
	if council != null and council.visible:
		council.close()
	if director != null:
		director.wave_cleared()
	status_label.text = "Гарнизон разбит"
	update_ui()


func update_ui() -> void:
	if resource_label == null:
		return
	var supplies_text := ""
	if (
		int(supply_stocks["arrows"]) > 0
		or int(supply_stocks["armor"]) > 0
		or int(supply_stocks["weapons"]) > 0
	):
		supplies_text = (
			"  |  🏹%d 🛡%d ⚔%d"
			% [
				int(supply_stocks["arrows"]),
				int(supply_stocks["armor"]),
				int(supply_stocks["weapons"])
			]
		)
	resource_label.text = (
		"Золото: %d  Еда: %d  Население: %d%s"
		% [int(resources["gold"]), int(resources["food"]), resources["population"], supplies_text]
	)
	var phase_text := ""
	if deployment_menu != null and deployment_menu.visible:
		phase_text = "Расстановка войск · игра на паузе"
	elif current_phase == &"build":
		phase_text = "Подготовка к следующей волне"
	elif current_phase == &"siege":
		phase_text = "ОСАДА"
	elif current_phase == &"defeat":
		phase_text = "Замок взят"
	elif current_phase == &"victory":
		phase_text = "Победа | Очки: %d" % score
	if course_manager != null and course_manager.enabled:
		phase_text += " | %d год" % course_manager.get_available_year()
	if starving:
		phase_text += " | ⚠ ГОЛОД"
	phase_label.text = phase_text
	if debug_visible:
		hud.update_debug(_build_debug_info())
	if hud != null:
		hud.update_resource_display()
		hud.update_unit_counts()
		hud.update_course_display()
		hud.update_game_status(elapsed_time)
		hud.update_wave_display(
			wave + 1 if current_phase == &"build" else maxi(1, wave),
			ceili(build_time),
			current_phase == &"build"
		)
		if hud.council_button != null:
			hud.council_button.visible = current_phase == &"build"


func _build_debug_info() -> String:
	var state_names := ["СБОР", "ВЫДВИЖЕНИЕ", "ШТУРМ", "ОТХОД", "СЛОМ"]
	var lines := [
		"FPS: %d" % Engine.get_frames_per_second(),
		"Фаза: %s | Волна: %d | Очки: %d" % [current_phase, wave, score],
		"Еда: %d | Голод: %s" % [int(resources["food"]), "да" if starving else "нет"],
		"Юниты: защитники %d | враги %d" % [_count_faction(&"defender"), _count_faction(&"enemy")],
	]
	if director != null:
		lines.append(
			(
				"Перенос очков: %d | Тактики партии: %s"
				% [director.carryover_points, ", ".join(director.used_tactics)]
			)
		)
		lines.append("Обозов в пути: %d" % director.wagons.size())
		for general in director.generals:
			if is_instance_valid(general):
				var state_text: String = state_names[clampi(int(general.state), 0, 4)]
				lines.append(
					(
						"  ⚔ %s [%s]: %s | %d/%d"
						% [
							general.display_name,
							state_text,
							general.tactic_id,
							general.army_strength(),
							general.initial_strength
						]
					)
				)
	return "\n".join(lines)


func toggle_save_menu() -> void:
	save_bar.visible = not save_bar.visible


func toggle_pause() -> void:
	paused = not paused
	pause_panel.visible = paused
	save_bar.visible = false
	get_tree().paused = paused
	status_label.text = "Игра на паузе" if paused else "Игра продолжена"
	if hud != null:
		hud.update_pause_button()


func restart_current_game() -> void:
	get_tree().paused = false
	paused = false
	pause_panel.visible = false
	Engine.time_scale = 1.0
	if hud != null:
		hud.update_speed_buttons()
		hud.update_pause_button()
	var selected_size: Vector2i = MAP_SIZES[game_map_size]
	world_map.generate(selected_size.x, selected_size.y, 0)
	map_renderer.setup(world_map)
	if supply_routes_menu != null:
		supply_routes_menu.reset_routes()
	gate_open = true
	map_renderer.set_gate_closed(false)
	resources = {
		"gold": 120, "food": STARTING_FOOD, "population": 30,
		"wood": 120, "stone": 80
	}
	supply_stocks = {"arrows": 0, "armor": 0, "weapons": 0}
	upgrade_levels = {
		"walls": 0, "garrison": 0, "marksmen": 0, "smithy": 0, "spirit": 0, "granary": 0
	}
	wave = 0
	score = 0
	build_time = 45.0
	_set_starving(false)
	current_phase = &"build"
	if director != null:
		director.wave_cleared()
		director.carryover_points = 0
		director.used_tactics.clear()
		director.used_names.clear()
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if is_instance_valid(unit):
			unit.queue_free()
	unit_commands.reset_deployment_reserve()
	if council != null:
		council.reset_run()
	apply_supply_buffs()
	if course_manager != null and campaign_mode:
		course_manager.begin_campaign()
		course_manager.events_held = campaign_mode and course_manager.enabled
		if historical_event_manager != null:
			historical_event_manager.begin_campaign()
	deployment_menu.begin_deployment()
	queue_redraw()
	update_ui()


func save_slot(slot: int) -> bool:
	active_save_slot = slot
	var units_data: Array = []
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if unit is BattleUnit:
			units_data.append(
				{
					"faction": str(unit.faction),
					"kind": str(unit.unit_kind),
					"x": unit.global_position.x,
					"y": unit.global_position.y,
					"hp": unit.hp
				}
			)
	var data := {
		"seed": world_map.seed_value,
		"map_size": game_map_size,
		"difficulty": difficulty_level,
		"profile_name": profile_name,
		"campaign_mode": campaign_mode,
		"tutorial": tutorial_enabled,
		"victory_wave_target": victory_wave_target,
		"wave": wave,
		"score": score,
		"elapsed_time": elapsed_time,
		"phase": str(current_phase),
		"build_time": build_time,
		"siege_ladders": _siege_ladder_save_data(),
		"resources": resources,
		"supplies": supply_stocks.duplicate(true),
		"upgrades": upgrade_levels.duplicate(true),
		"fortifications": FortificationSystem.save_state(world_map),
		"council": council.get_save_data() if council != null else {},
		"course": course_manager.get_save_data() if course_manager != null else {},
		"historical_events":
		historical_event_manager.get_save_data() if historical_event_manager != null else {},
		"diplomacy": diplomatic_manager.get_save_data() if diplomatic_manager != null else {},
		"supply_routes": supply_routes_menu.get_save_data() if supply_routes_menu != null else {},
		"units": units_data
	}
	var saved := save_manager.save_game(slot, data)
	if saved:
		status_label.text = "Игра сохранена в слот %d" % slot
	else:
		status_label.text = "Не удалось сохранить игру в слот %d" % slot
	return saved


func load_slot(slot: int) -> void:
	var data := save_manager.load_game(slot)
	if data.is_empty():
		status_label.text = "Слот %d пуст" % slot
		return
	active_save_slot = slot
	game_map_size = int(data.get("map_size", 1))
	profile_name = str(data.get("profile_name", profile_name))
	tutorial_enabled = bool(data.get("tutorial", tutorial_enabled))
	var selected_size: Vector2i = MAP_SIZES[game_map_size]
	var saved_seed := int(data.get("seed", 1))
	if saved_seed == 0:
		saved_seed = 1
	world_map.generate(selected_size.x, selected_size.y, saved_seed)
	FortificationSystem.restore_state(world_map, data.get("fortifications", {}))
	map_renderer.setup(world_map)
	for ladder_data in data.get("siege_ladders", []):
		if ladder_data is Dictionary:
			deploy_siege_ladder(
				Vector2i(int(ladder_data.get("x", -1)), int(ladder_data.get("y", -1)))
			)
	if supply_routes_menu != null:
		supply_routes_menu.rebuild_routes(data.get("supply_routes", {}))
	gate_open = true
	map_renderer.set_gate_closed(false)
	resources = data["resources"].duplicate(true)
	resources["wood"] = int(resources.get("wood", 0))
	resources["stone"] = int(resources.get("stone", 0))
	if data.has("supplies"):
		supply_stocks = data["supplies"].duplicate(true)
	if data.has("upgrades"):
		upgrade_levels = data["upgrades"].duplicate(true)
	if data.has("council") and council != null:
		council.load_save_data(data["council"])
	wave = int(data["wave"])
	score = int(data.get("score", 0))
	elapsed_time = float(data.get("elapsed_time", 0.0))
	current_phase = StringName(data["phase"])
	build_time = float(data["build_time"])
	difficulty_level = int(data.get("difficulty", 1))
	victory_wave_target = int(data.get("victory_wave_target", 10))
	campaign_mode = bool(data.get("campaign_mode", false))
	if course_manager != null:
		course_manager.load_save_data(data.get("course", {}))
	if historical_event_manager != null:
		historical_event_manager.load_save_data(data.get("historical_events", {}))
	if diplomatic_manager != null:
		diplomatic_manager.load_save_data(data.get("diplomacy", {}))
	if council != null:
		council.refresh_campaign_tab()
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if is_instance_valid(unit):
			unit.queue_free()
	for unit_data in data["units"]:
		var unit := BattleUnitScene.instantiate() as BattleUnit
		unit.configure(StringName(unit_data["faction"]), StringName(unit_data["kind"]))
		unit.game_ref = self
		if not unit.died.is_connected(_on_battle_unit_died):
			unit.died.connect(_on_battle_unit_died)
		unit.position = Vector2(float(unit_data["x"]), float(unit_data["y"]))
		unit.hp = float(unit_data["hp"])
		if unit.faction == &"defender":
			unit.order_mode = &"hold"
		unit.add_to_group("battle_units")
		add_child(unit)
	apply_supply_buffs()
	if current_phase == &"siege" and director != null:
		director.current_wave = wave
		director.adopt_existing_enemies()
	if current_phase == &"build" and director != null:
		director.plan_next_wave(wave + 1)
	status_label.text = "Игра загружена из слота %d" % slot
	queue_redraw()
	update_ui()


func _siege_ladder_save_data() -> Array[Dictionary]:
	var saved_ladders: Array[Dictionary] = []
	if map_renderer == null:
		return saved_ladders
	for key in map_renderer.siege_ladders:
		var cell: Vector2i = key
		saved_ladders.append({"x": cell.x, "y": cell.y})
	return saved_ladders
