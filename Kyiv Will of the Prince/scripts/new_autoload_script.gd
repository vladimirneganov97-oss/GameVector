extends Node

@export var enable_auto_test: bool = false
@export var action_interval: float = 0.20 # 5 действий в секунду
@export var report_interval: float = 15.0 # Печатать промежуточный отчёт каждые 15 сек

var _elapsed_time: float = 0.0
var _action_timer: float = 0.0
var _report_timer: float = 0.0
var _total_clicks: int = 0
var _buttons_pressed: int = 0
var _keys_pressed: int = 0
var _min_fps: float = 9999.0
var _visited_buttons: Dictionary = {}

# Горячие клавиши игры для проверки волн, окон и режимов
const TEST_ACTIONS: Array[StringName] = [
	&"game_next_wave",      # F4 — принудительный запуск волны
	&"game_council",        # C — военный совет
	&"game_supply_routes",  # M — карта поставок
	&"game_toggle_gate",    # Ворота
	&"game_add_resources",  # F6 — ресурсы
	&"game_spawn_wagon",    # F10 — обоз
	&"game_help",           # F1 — справка
	&"game_cancel"          # Esc — закрыть окна / пауза
]

func _ready() -> void:
	if not enable_auto_test:
		queue_free()
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	print("==========================================================")
	print("=== [AUTO-TEST] БЕСКОНЕЧНЫЙ СТРЕСС-ТЕСТ ЗАПУЩЕН ===")
	print("Работает до первой ошибки или нажатия F8 / Shift+F12")
	print("==========================================================")

func _unhandled_key_input(event: InputEvent) -> void:
	# Shift + F12 — вывести текущую статистику и остановить тест вручную
	if event is InputEventKey and event.pressed and event.keycode == KEY_F12 and event.shift_pressed:
		_print_report("ОСТАНОВЛЕНО ВРУЧНУЮ (Shift+F12)")
		enable_auto_test = false
		queue_free()

func _process(delta: float) -> void:
	if not enable_auto_test:
		return

	_elapsed_time += delta
	_action_timer += delta
	_report_timer += delta

	# Замеряем минимальный FPS (после первых 3 секунд прогрева)
	if _elapsed_time > 3.0:
		var current_fps := Engine.get_frames_per_second()
		if current_fps > 0 and current_fps < _min_fps:
			_min_fps = current_fps

	# Промежуточный отчёт в консоль каждые 15 секунд
	if _report_timer >= report_interval:
		_report_timer = 0.0
		print("[AUTO-TEST] Работает %.0f сек | Действий: %d | Уник. кнопок: %d | Мин. FPS: %.1f" % [
			_elapsed_time, _total_clicks, _visited_buttons.size(), _min_fps
		])

	if _action_timer >= action_interval:
		_action_timer = 0.0
		_perform_random_action()

func _perform_random_action() -> void:
	var roll := randf()

	# 60% — нажатие видимых кнопок интерфейса
	if roll < 0.60:
		var buttons: Array[BaseButton] = []
		_collect_visible_buttons(get_tree().root, buttons)

		if buttons.size() > 0:
			var unvisited: Array[BaseButton] = []
			for b in buttons:
				if not _visited_buttons.has(b.get_instance_id()):
					unvisited.append(b)

			var target: BaseButton = unvisited.pick_random() if unvisited.size() > 0 else buttons.pick_random()

			if is_instance_valid(target) and not target.disabled:
				_visited_buttons[target.get_instance_id()] = true
				_buttons_pressed += 1
				var btn_text: String = target.text if target is Button else ""
				print("[AUTO-TEST] Кнопка: '%s' (%s)" % [target.name, btn_text])

				if target.toggle_mode:
					target.button_pressed = not target.button_pressed
				target.emit_signal("pressed")

	# 25% — клики по карте (размещение отрядов, выделение юнитов, приказы)
	elif roll < 0.85:
		_simulate_random_map_click()

	# 15% — симуляция горячих клавиш (волны, окна, обозы)
	else:
		_simulate_random_hotkey()

	_total_clicks += 1

func _collect_visible_buttons(node: Node, result: Array[BaseButton]) -> void:
	if not is_instance_valid(node):
		return
	if node is CanvasItem and not node.is_visible_in_tree():
		return

	if node is BaseButton and not node.disabled and node.is_visible_in_tree():
		var lower_name: String = String(node.name).to_lower()
		var lower_text: String = node.text.to_lower() if node is Button else ""
		# Игнорируем кнопки выхода и перезапуска, чтобы не сбрасывать сессию
		if not ("quit" in lower_name or "exit" in lower_name or "restart" in lower_name
				or "выход" in lower_text or "выйти" in lower_text or "заново" in lower_text):
			result.append(node)

	for child in node.get_children():
		_collect_visible_buttons(child, result)

func _simulate_random_map_click() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var random_pos := Vector2(
		randf_range(viewport_size.x * 0.1, viewport_size.x * 0.9),
		randf_range(viewport_size.y * 0.1, viewport_size.y * 0.9)
	)

	var btn_index := MOUSE_BUTTON_LEFT if randf() < 0.65 else MOUSE_BUTTON_RIGHT
	var press_event := InputEventMouseButton.new()
	press_event.button_index = btn_index
	press_event.pressed = true
	press_event.position = random_pos
	press_event.global_position = random_pos
	Input.parse_input_event(press_event)

	var release_event := InputEventMouseButton.new()
	release_event.button_index = btn_index
	release_event.pressed = false
	release_event.position = random_pos
	release_event.global_position = random_pos
	Input.parse_input_event(release_event)

func _simulate_random_hotkey() -> void:
	var action_name: StringName = TEST_ACTIONS.pick_random()
	if not InputMap.has_action(action_name):
		return

	var ev_press := InputEventAction.new()
	ev_press.action = action_name
	ev_press.pressed = true
	Input.parse_input_event(ev_press)

	var ev_release := InputEventAction.new()
	ev_release.action = action_name
	ev_release.pressed = false
	Input.parse_input_event(ev_release)

	_keys_pressed += 1

func _print_report(status: String) -> void:
	print("==========================================================")
	print("=== [AUTO-TEST] %s ===" % status)
	print("Общее время: %.1f сек." % _elapsed_time)
	print("Всего действий: %d | Кнопок: %d | Горячих клавиш: %d" % [
		_total_clicks, _buttons_pressed, _keys_pressed
	])
	print("Уникальных кнопок проверено: %d" % _visited_buttons.size())
	print("Минимальный FPS за весь прогон: %.1f" % _min_fps)
	print("==========================================================")
