extends Node

signal settings_changed(settings: Dictionary)

const SETTINGS_PATH := "user://settings.cfg"
const SAVE_DELAY := 0.4
const EFFECT_BUSES := [
	"UI", "Combat", "Siege", "World", "Ambience", "Course", "Stinger"
]
const RESOLUTIONS := ["1280x720", "1366x768", "1600x900", "1920x1080", "Native"]
const DEFAULTS := {
	"music_volume": 100.0,
	"effects_volume": 100.0,
	"resolution": "1280x720",
	"fullscreen": false,
	"texture_quality": 2,
	"shadows": true,
	"fps_mode": 3,
	"combat_effects": true,
	"battle_scale": 1,
	"camera_speed": 0,
	"health_bars": 0,
	"autosave": false,
	"wave_modifiers": true,
	"wave_report": true,
}

var settings: Dictionary = DEFAULTS.duplicate(true)
var _save_timer: Timer
var _last_texture_quality := -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = SAVE_DELAY
	_save_timer.timeout.connect(save_settings)
	add_child(_save_timer)
	_load_settings()
	apply_settings()
	GameLogger.info("Настройки загружены и применены", "settings", settings.duplicate(true))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_settings()


func get_setting(key: String, fallback: Variant = null) -> Variant:
	return settings.get(key, fallback)


func set_setting(key: String, value: Variant) -> void:
	if not DEFAULTS.has(key):
		push_error("SettingsManager: unknown setting '%s'" % key)
		return
	var normalized: Variant = _normalize_value(key, value)
	if settings.get(key) == normalized:
		return
	settings[key] = normalized
	GameLogger.info("Настройка изменена", "settings", {"setting": key, "value": normalized})
	apply_settings()
	_save_timer.start()


func apply_settings() -> void:
	_apply_audio()
	_apply_display()
	_apply_performance()
	_apply_unit_settings_if_needed()
	settings_changed.emit(settings.duplicate(true))


func reset_to_defaults() -> void:
	settings = DEFAULTS.duplicate(true)
	apply_settings()
	save_settings()
	GameLogger.info("Настройки сброшены к значениям по умолчанию", "settings")


func save_settings() -> void:
	if _save_timer != null:
		_save_timer.stop()
	var config := ConfigFile.new()
	for key in DEFAULTS:
		config.set_value("settings", key, settings.get(key, DEFAULTS[key]))
	var error := config.save(SETTINGS_PATH)
	if error != OK:
		GameLogger.error("Не удалось сохранить настройки", "settings", {"path": SETTINGS_PATH,
				"error": error})
		push_error("SettingsManager: failed to save %s (error %d)" % [
				SETTINGS_PATH, error])


func get_battle_scale_multiplier() -> float:
	return [0.5, 1.0, 1.5, 2.0][clampi(int(settings["battle_scale"]), 0, 3)]


func get_camera_speed_multiplier() -> float:
	return [1.0, 1.5, 2.0][clampi(int(settings["camera_speed"]), 0, 2)]


func should_show_health_bar(is_selected: bool, current_hp: float,
		maximum_hp: float) -> bool:
	match int(settings["health_bars"]):
		0:
			return true
		1:
			return current_hp < maximum_hp
		2:
			return is_selected
	return false


func _load_settings() -> void:
	var config := ConfigFile.new()
	var error := config.load(SETTINGS_PATH)
	if error == ERR_FILE_NOT_FOUND:
		return
	if error != OK:
		GameLogger.warn("Не удалось прочитать настройки из %s", "settings", {"path": SETTINGS_PATH})
		push_warning("SettingsManager: could not read %s (error %d)" % [
				SETTINGS_PATH, error])
		return
	for key in DEFAULTS:
		settings[key] = _normalize_value(
				key, config.get_value("settings", key, DEFAULTS[key]))


func _normalize_value(key: String, value: Variant) -> Variant:
	match key:
		"music_volume", "effects_volume":
			if typeof(value) not in [TYPE_FLOAT, TYPE_INT]:
				return DEFAULTS[key]
			return clampf(float(value), 0.0, 100.0)
		"resolution":
			var resolution := str(value)
			return resolution if resolution in RESOLUTIONS else DEFAULTS[key]
		"fullscreen", "shadows", "combat_effects", "autosave", "wave_modifiers", "wave_report":
			if typeof(value) != TYPE_BOOL:
				return DEFAULTS[key]
			return bool(value)
		"texture_quality":
			if typeof(value) != TYPE_INT:
				return DEFAULTS[key]
			return clampi(int(value), 0, 2)
		"fps_mode":
			if typeof(value) != TYPE_INT:
				return DEFAULTS[key]
			return clampi(int(value), 0, 3)
		"battle_scale":
			if typeof(value) != TYPE_INT:
				return DEFAULTS[key]
			return clampi(int(value), 0, 3)
		"camera_speed", "health_bars":
			if typeof(value) != TYPE_INT:
				return DEFAULTS[key]
			return clampi(int(value), 0, 2)
	return DEFAULTS[key]


func _apply_audio() -> void:
	_set_bus_volume("Music", float(settings["music_volume"]))
	for bus_name in EFFECT_BUSES:
		_set_bus_volume(bus_name, float(settings["effects_volume"]))


func _set_bus_volume(bus_name: String, percent: float) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index < 0:
		return
	var volume_db := linear_to_db(percent / 100.0) if percent > 0.0 else -80.0
	AudioServer.set_bus_volume_db(index, volume_db)


func _apply_display() -> void:
	var window := get_window()
	if window == null or DisplayServer.get_name() == "headless":
		return
	var fullscreen := bool(settings["fullscreen"])
	DisplayServer.window_set_mode(
			DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen
			else DisplayServer.WINDOW_MODE_WINDOWED)
	if fullscreen:
		return
	var size := _resolution_size(str(settings["resolution"]))
	window.size = size
	window.move_to_center()


func _resolution_size(resolution: String) -> Vector2i:
	if resolution == "Native":
		return DisplayServer.screen_get_size()
	var dimensions := resolution.split("x")
	if dimensions.size() != 2:
		return Vector2i(1280, 720)
	return Vector2i(int(dimensions[0]), int(dimensions[1]))


func _apply_performance() -> void:
	var headless := DisplayServer.get_name() == "headless"
	match int(settings["fps_mode"]):
		0:
			Engine.max_fps = 30
			if not headless:
				DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		1:
			Engine.max_fps = 60
			if not headless:
				DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		2:
			Engine.max_fps = 0
			if not headless:
				DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		3:
			Engine.max_fps = 0
			if not headless:
				DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)


func _apply_unit_settings_if_needed() -> void:
	var quality := int(settings["texture_quality"])
	if quality == _last_texture_quality:
		return
	_last_texture_quality = quality
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if unit.has_method("apply_user_settings"):
			unit.call("apply_user_settings", settings.duplicate(true))
