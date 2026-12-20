extends Node
## GameSettings — настройки производительности и читаемости.
## Пишутся в user://settings.json, применяются на ходу.

const SETTINGS_PATH := "user://settings.json"

## Пониженный рендер: весь кадр рисуется в масштабе и растягивается.
## 1.0 = полноценно, 0.75 = экономно, 0.5 = для очень слабого ПК.
var render_scale := 1.0
## 0 = полные эффекты, 1 = минимум эффектов (стрелки-трассеры, без частиц).
var effects_level := 0
## Предохранитель: максимум юнитов на карте. 0 = без лимита.
var unit_cap := 200
## Красный флэш урона (кровь) вкл/выкл.
var blood_enabled := true
## Масштаб интерфейса: 0.8 / 1.0 / 1.25.
var ui_scale := 1.0
## Сепия-режим карты (пергамент).
var sepia_map := false
## Стиль юнитов: "sprites" или "shapes" (геометрические фигуры).
var unit_render := "sprites"
## Активный профиль (1..3).
var profile := 1


func _ready() -> void:
	load_settings()
	apply()


func apply() -> void:
	var win := get_window()
	if win != null:
		win.content_scale_factor = render_scale
	get_viewport().scaling_3d_scale = render_scale


func load_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var file := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	render_scale = float(parsed.get("render_scale", 1.0))
	effects_level = int(parsed.get("effects_level", 0))
	unit_cap = int(parsed.get("unit_cap", 200))
	blood_enabled = bool(parsed.get("blood_enabled", true))
	ui_scale = float(parsed.get("ui_scale", 1.0))
	sepia_map = bool(parsed.get("sepia_map", false))
	unit_render = str(parsed.get("unit_render", "sprites"))
	profile = int(parsed.get("profile", 1))


func save_settings() -> void:
	var data := {
		"render_scale": render_scale,
		"effects_level": effects_level,
		"unit_cap": unit_cap,
		"blood_enabled": blood_enabled,
		"ui_scale": ui_scale,
		"sepia_map": sepia_map,
		"unit_render": unit_render,
		"profile": profile
	}
	var file := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(data, "  "))
		file.close()
