extends Control

signal closed

const PixelThemeScript = preload("res://scripts/pixel_art_theme.gd")
const PANEL_COLOR := Color(0.035, 0.025, 0.018, 0.97)
const GOLD_COLOR := Color(0.95, 0.76, 0.38)

var _controls: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	z_index = 100
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = PixelThemeScript.create_theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_screen()
	SettingsManager.settings_changed.connect(_refresh_controls)
	_refresh_controls()
	get_viewport().size_changed.connect(_fit_panel)
	_fit_panel()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()


func _build_screen() -> void:
	var shade := ColorRect.new()
	shade.name = "SettingsShade"
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.015, 0.012, 0.008, 0.76)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shade)

	var center := CenterContainer.new()
	center.name = "SettingsCenter"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel := PanelContainer.new()
	panel.name = "SettingsPanel"
	panel.custom_minimum_size = Vector2(820, 590)
	panel.add_theme_stylebox_override("panel", _panel_style())
	center.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_bottom", 18)
	panel.add_child(margin)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 14)
	margin.add_child(layout)

	var title := Label.new()
	title.text = "НАСТРОЙКИ"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", GOLD_COLOR)
	title.add_theme_font_size_override("font_size", 26)
	layout.add_child(title)

	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs.add_theme_constant_override("side_margin", 8)
	layout.add_child(tabs)
	_add_audio_tab(tabs)
	_add_graphics_tab(tabs)
	_add_gameplay_tab(tabs)

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 12)
	layout.add_child(footer)
	_add_footer_button(footer, "Применить / Сохранить", "green", _apply_and_save)
	_add_footer_button(footer, "По умолчанию", "wood", _reset_to_defaults)
	_add_footer_button(footer, "Назад", "red", _close)


func _add_audio_tab(tabs: TabContainer) -> void:
	var page := _new_tab(tabs, "Звук")
	_add_section(page, "Громкость")
	_add_slider_row(page, "Музыка", "music_volume")
	_add_slider_row(page, "Сражения и эффекты", "effects_volume")


func _add_graphics_tab(tabs: TabContainer) -> void:
	var page := _new_tab(tabs, "Графика")
	_add_section(page, "Экран и производительность")
	_add_option_row(page, "Разрешение", "resolution", [
		["1280x720", "1280x720"], ["1366x768", "1366x768"],
		["1600x900", "1600x900"], ["1920x1080", "1920x1080"],
		["Нативное", "Native"],
	])
	_add_toggle_row(page, "Полноэкранный режим", "fullscreen")
	_add_option_row(page, "Качество текстур", "texture_quality", [
		["Низкое (LOD)", 0], ["Среднее", 1], ["Высокое", 2],
	])
	_add_toggle_row(page, "Тени", "shadows")
	_add_option_row(page, "Ограничение FPS", "fps_mode", [
		["30 FPS", 0], ["60 FPS", 1],
		["Без ограничений", 2], ["V-Sync", 3],
	])
	_add_toggle_row(page, "Частицы и эффекты боя", "combat_effects")


func _add_gameplay_tab(tabs: TabContainer) -> void:
	var page := _new_tab(tabs, "Игра")
	_add_section(page, "Сражение и интерфейс")
	_add_option_row(page, "Масштаб боёв", "battle_scale", [
		["Малый (0.5x)", 0], ["Стандартный (1.0x)", 1],
		["Крупный (1.5x)", 2], ["Эпический (2.0x)", 3],
	])
	_add_option_row(page, "Скорость камеры", "camera_speed", [
		["1.0x", 0], ["1.5x", 1], ["2.0x", 2],
	])
	_add_option_row(page, "Полоски здоровья", "health_bars", [
		["Всегда показывать", 0], ["Только при ранении", 1],
		["При выделении", 2],
	])
	_add_toggle_row(page, "Автосохранение до и после волн", "autosave")
	_add_toggle_row(page, "Модификаторы волн (ночь, двойной удар…)", "wave_modifiers")
	_add_toggle_row(page, "Окно итога после волны", "wave_report")


func _new_tab(tabs: TabContainer, title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 10)
	scroll.add_child(content)
	return content


func _add_section(parent: VBoxContainer, title_text: String) -> void:
	var title := Label.new()
	title.text = title_text
	title.add_theme_color_override("font_color", GOLD_COLOR)
	title.add_theme_font_size_override("font_size", 18)
	parent.add_child(title)


func _add_slider_row(parent: VBoxContainer, title_text: String, key: String) -> void:
	var row := _new_row(parent, title_text)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.custom_minimum_size = Vector2(190, 0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	var value_label := Label.new()
	value_label.custom_minimum_size = Vector2(48, 0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value_label)
	slider.value_changed.connect(_on_slider_changed.bind(key, value_label))
	_controls[key] = {"control": slider, "value_label": value_label}


func _add_option_row(parent: VBoxContainer, title_text: String, key: String,
		options: Array) -> void:
	var row := _new_row(parent, title_text)
	var option := OptionButton.new()
	option.custom_minimum_size = Vector2(250, 38)
	option.size_flags_horizontal = Control.SIZE_SHRINK_END
	for item in options:
		option.add_item(str(item[0]))
		option.set_item_metadata(option.item_count - 1, item[1])
	option.item_selected.connect(_on_option_selected.bind(key, option))
	row.add_child(option)
	_controls[key] = {"control": option}


func _add_toggle_row(parent: VBoxContainer, title_text: String, key: String) -> void:
	var row := _new_row(parent, title_text)
	var toggle := CheckButton.new()
	toggle.text = "Включено"
	toggle.custom_minimum_size = Vector2(160, 38)
	toggle.size_flags_horizontal = Control.SIZE_SHRINK_END
	toggle.toggled.connect(_on_toggle_changed.bind(key))
	row.add_child(toggle)
	_controls[key] = {"control": toggle, "key": key}


func _new_row(parent: VBoxContainer, title_text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	parent.add_child(row)
	var label := Label.new()
	label.text = title_text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	return row


func _add_footer_button(parent: HBoxContainer, text: String, skin: String,
		callback: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(190, 48)
	button.add_theme_font_size_override("font_size", 16)
	PixelThemeScript.apply_button_skin(button, skin)
	button.pressed.connect(callback)
	parent.add_child(button)


func _on_slider_changed(value: float, key: String, label: Label) -> void:
	label.text = "%d%%" % roundi(value)
	SettingsManager.set_setting(key, value)


func _on_option_selected(index: int, key: String, option: OptionButton) -> void:
	SettingsManager.set_setting(key, option.get_item_metadata(index))


func _on_toggle_changed(enabled: bool, key: String) -> void:
	SettingsManager.set_setting(key, enabled)


func _refresh_controls(_settings: Dictionary = {}) -> void:
	for key in _controls:
		var data: Dictionary = _controls[key]
		var control: Control = data["control"]
		var value: Variant = SettingsManager.get_setting(key)
		if control is HSlider:
			control.set_value_no_signal(float(value))
			var value_label: Label = data["value_label"]
			value_label.text = "%d%%" % roundi(float(value))
		elif control is OptionButton:
			for index in control.item_count:
				if control.get_item_metadata(index) == value:
					control.select(index)
					break
		elif control is CheckButton:
			control.set_pressed_no_signal(bool(value))
			control.text = "Вкл" if bool(value) else "Выкл"


func _apply_and_save() -> void:
	SettingsManager.apply_settings()
	SettingsManager.save_settings()


func _reset_to_defaults() -> void:
	SettingsManager.reset_to_defaults()
	_refresh_controls()


func _close() -> void:
	closed.emit()
	queue_free()


func _fit_panel() -> void:
	var panel := get_node_or_null("SettingsCenter/SettingsPanel") as PanelContainer
	if panel == null:
		return
	var viewport_size := get_viewport_rect().size
	panel.custom_minimum_size = Vector2(
			minf(820.0, maxf(320.0, viewport_size.x - 32.0)),
			minf(590.0, maxf(360.0, viewport_size.y - 32.0)))


func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_COLOR
	style.border_color = Color(0.78, 0.56, 0.24, 0.95)
	style.set_border_width_all(3)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(12)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.5)
	style.shadow_size = 8
	return style
