extends Control

signal cancelled
signal profile_started(slot: int, profile_name: String)
signal profile_continue_requested(slot: int, profile_name: String)
signal settings_requested
signal feedback_requested
signal exit_requested

const PixelThemeScript = preload("res://scripts/pixel_art_theme.gd")
const SaveManagerScript = preload("res://scripts/save_manager.gd")
const PROFILE_BACKGROUND_TEXTURE = preload(
		"res://Textures/UI/MainMenu/Profile_Selection/bg_menu.png")
const PROFILE_CONFIG_PATH := "user://profiles.cfg"
const PROFILE_DESCRIPTION := "Новый профиль: ни славы, ни преимуществ, открыт размер I."
## Макет сделан под 1920x1080, а базовый размер окна проекта — 1280x720: все размеры макета умножаются на UI.
const UI := 2.0 / 3.0
const GOLD := Color("#D4AF37")
const GOLD_BRIGHT := Color("#E5C158")
const GOLD_MUTED := Color("#B89A3E")
const NAVY := Color(0.102, 0.133, 0.173, 0.95)           # #1A222C, прозрачность ~95 %
const NAVY_ACTIVE := Color(0.125, 0.16, 0.208, 0.97)
const NAVY_SOLID := Color("#1A222C")
const CREAM := Color("#EDE6D6")
const CREAM_HOVER := Color("#F7F2E6")
const CREAM_PRESSED := Color("#D8D0BC")
const INACTIVE_BG := Color(0.165, 0.196, 0.239, 0.6)     # #2A323D, ~60 %
const INACTIVE_TEXT := Color("#7A828C")
const MENU_INK := Color("#1A222C")                        # крупные заголовки на светлом
const MENU_RUST := Color("#6E472B")                       # мелкие подзаголовки на светлом
const CARD_COLOR := NAVY
const ACTIVE_CARD_COLOR := NAVY_ACTIVE
const CARD_TEXT := Color("#F2E4C8")
const CARD_MUTED_TEXT := GOLD
const NAME_PATTERN := "^[\\p{L}\\p{N}][\\p{L}\\p{N} _'-]{0,23}$"

var _profiles: Array[String] = ["", "", ""]
var _validation_messages: Array[String] = ["", "", ""]
var _editing_profiles: Array[bool] = [false, false, false]
var _editing_existing: Array[bool] = [false, false, false]
var _original_profile_names: Array[String] = ["", "", ""]
var _name_regex := RegEx.new()
var _selected_profile := 0
var _profile_cards: Array[Dictionary] = []
var _cards_row: HBoxContainer
var _safe_area: MarginContainer
var _top_spacer: Control
var _name_edits: Array[LineEdit] = []
var _validation_labels: Array[Label] = []
var _start_buttons: Array[Button] = []


class PixelCardSurface extends Control:
	var fill_color := Color(0.102, 0.133, 0.173, 0.95)
	var border_color := Color("#D4AF37")
	var corner_color := Color("#E5C158")

	func _draw() -> void:
		if size.x < 16.0 or size.y < 16.0:
			return
		var style := StyleBoxFlat.new()
		style.bg_color = fill_color
		style.border_color = border_color
		style.set_border_width_all(2)
		draw_style_box(style, Rect2(Vector2.ZERO, size))
		var dot := 4.0
		for corner: Vector2 in [Vector2(4.0, 4.0), Vector2(size.x - dot - 4.0, 4.0),
				Vector2(4.0, size.y - dot - 4.0), Vector2(size.x - dot - 4.0, size.y - dot - 4.0)]:
			draw_rect(Rect2(corner, Vector2(dot, dot)), corner_color)
		var bar := minf(54.0, size.x * 0.22)
		draw_rect(Rect2((size.x - bar) * 0.5, 0.0, bar, 3.0), corner_color)
		draw_rect(Rect2((size.x - bar) * 0.5, size.y - 3.0, bar, 3.0), corner_color)


## Тонкая золотая рамка-«окантовка» внутри кнопки: линия, точки по углам и засечки по центру.
class GoldFrame extends Control:
	var line_color := Color("#D4AF37")
	var dot_color := Color("#E5C158")

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var parent := get_parent()
		if parent != null:
			parent.draw.connect(queue_redraw)

	func _draw() -> void:
		if size.x < 24.0 or size.y < 14.0:
			return
		var muted := false
		var parent := get_parent()
		if parent is BaseButton:
			muted = (parent as BaseButton).disabled
		var alpha := 0.32 if muted else 0.85
		draw_rect(Rect2(Vector2(3.0, 3.0), size - Vector2(6.0, 6.0)),
				Color(line_color, alpha * 0.55), false, 1.0)
		for corner: Vector2 in [Vector2(1.0, 1.0), Vector2(size.x - 4.0, 1.0),
				Vector2(1.0, size.y - 4.0), Vector2(size.x - 4.0, size.y - 4.0)]:
			draw_rect(Rect2(corner, Vector2(3.0, 3.0)), Color(dot_color, alpha))
		var bar := minf(22.0, size.x * 0.25)
		draw_rect(Rect2((size.x - bar) * 0.5, 0.0, bar, 2.0), Color(dot_color, alpha))
		draw_rect(Rect2((size.x - bar) * 0.5, size.y - 2.0, bar, 2.0), Color(dot_color, alpha))


class ProfileActionGlyph extends Control:
	var glyph_kind := &"edit"
	var glyph_color := Color("#E5C158")

	func _draw() -> void:
		var offset := (size - Vector2(26.0, 26.0)) * 0.5
		draw_set_transform(offset, 0.0, Vector2.ONE)
		if glyph_kind == &"edit":
			draw_line(Vector2(8.0, 19.0), Vector2(18.0, 9.0), glyph_color, 3.0)
			draw_line(Vector2(15.0, 8.0), Vector2(19.0, 12.0), glyph_color, 2.0)
			draw_rect(Rect2(7.0, 18.0, 4.0, 3.0), glyph_color)
			return
		draw_rect(Rect2(8.0, 9.0, 10.0, 12.0), glyph_color, false, 2.0)
		draw_line(Vector2(6.0, 7.0), Vector2(20.0, 7.0), glyph_color, 2.0)
		draw_line(Vector2(10.0, 5.0), Vector2(16.0, 5.0), glyph_color, 2.0)
		draw_line(Vector2(11.0, 12.0), Vector2(11.0, 18.0), glyph_color, 1.0)
		draw_line(Vector2(15.0, 12.0), Vector2(15.0, 18.0), glyph_color, 1.0)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = PixelThemeScript.create_theme()
	var regex_error := _name_regex.compile(NAME_PATTERN)
	if regex_error != OK:
		push_error("Could not compile profile-name validation pattern.")
	_load_profiles()
	_sync_profile_names_from_saves()
	_build_interface()
	_refresh_cards()
	get_viewport().size_changed.connect(_layout_profile_cards)
	_layout_profile_cards()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode != KEY_ESCAPE:
		return
	if _editing_profiles[_selected_profile]:
		_cancel_profile_editor(_selected_profile)
	else:
		cancelled.emit()


func get_active_profile_data() -> Dictionary:
	var name := _profiles[_selected_profile].strip_edges()
	if _editing_profiles[_selected_profile] and is_instance_valid(
			_name_edits[_selected_profile]):
		name = _name_edits[_selected_profile].text.strip_edges()
	return {"slot": _selected_profile + 1, "name": name, "is_valid": _is_valid_profile_name(name)}


func show_profile_error(message: String) -> void:
	if not _editing_profiles[_selected_profile]:
		_open_profile_editor(_selected_profile, not _profiles[_selected_profile].is_empty())
	_validation_messages[_selected_profile] = message
	_refresh_validation(_selected_profile)


func clear_profile_error() -> void:
	_validation_messages[_selected_profile] = ""
	_refresh_validation(_selected_profile)


func save_active_profile() -> bool:
	var profile_data := get_active_profile_data()
	if not bool(profile_data["is_valid"]):
		return false
	_profiles[_selected_profile] = str(profile_data["name"])
	if not _save_profiles():
		_validation_messages[_selected_profile] = "Не удалось сохранить профиль."
		_refresh_validation(_selected_profile)
		return false
	_refresh_cards()
	return true


func _build_interface() -> void:
	# Фон: картина на весь экран; воин со знаменем остаётся слева, золотая часть справа — под интерфейс.
	var backdrop := TextureRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.texture = PROFILE_BACKGROUND_TEXTURE
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(backdrop)

	_safe_area = MarginContainer.new()
	_safe_area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_safe_area.z_index = 5
	add_child(_safe_area)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 0)
	_safe_area.add_child(layout)

	# Шапка: слева KYIV и подзаголовок, справа четыре кнопки.
	var header := HBoxContainer.new()
	header.custom_minimum_size.y = roundi(96.0 * UI)
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_theme_constant_override("separation", 14)
	layout.add_child(header)
	var logo_box := VBoxContainer.new()
	logo_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	logo_box.add_theme_constant_override("separation", 0)
	header.add_child(logo_box)
	_add_wordmark(logo_box)
	var toolbar := HBoxContainer.new()
	toolbar.alignment = BoxContainer.ALIGNMENT_END
	toolbar.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	toolbar.add_theme_constant_override("separation", roundi(10.0 * UI))
	header.add_child(toolbar)
	_build_footer_buttons(toolbar)

	_top_spacer = Control.new()
	layout.add_child(_top_spacer)

	# Строка «ВЫБЕРИТЕ ПРОФИЛЬ» и подсказка справа (по краю третьей карточки).
	var section_header := HBoxContainer.new()
	section_header.add_theme_constant_override("separation", 12)
	layout.add_child(section_header)
	var section_title := _make_label("ВЫБЕРИТЕ ПРОФИЛЬ", roundi(40.0 * UI), MENU_INK)
	section_title.add_theme_font_override("font", PixelThemeScript.bitmap_font("lg_gold"))
	section_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	section_header.add_child(section_title)
	var section_hint := _make_label("3 СЛОТА  /  ОТДЕЛЬНЫЕ ПОХОДЫ", roundi(18.0 * UI), MENU_RUST)
	section_hint.add_theme_font_override("font", _spaced_font(1))
	section_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	section_hint.size_flags_vertical = Control.SIZE_SHRINK_END
	section_header.add_child(section_hint)

	var gap := Control.new()
	gap.custom_minimum_size.y = roundi(38.0 * UI)
	layout.add_child(gap)

	# Три одинаковые карточки в ряд.
	_cards_row = HBoxContainer.new()
	_cards_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards_row.add_theme_constant_override("separation", roundi(28.0 * UI))
	layout.add_child(_cards_row)
	for index in range(3):
		_cards_row.add_child(_build_profile_card(index))

	var bottom := Control.new()
	bottom.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(bottom)

	var version := Label.new()
	version.text = "v1189"
	version.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	version.add_theme_font_size_override("font_size", 11)
	version.add_theme_color_override("font_color", Color(GOLD_MUTED, 0.7))
	version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	version.offset_left = -72
	version.offset_top = -24
	version.offset_right = -12
	version.offset_bottom = -8
	version.z_index = 6
	add_child(version)


func _spaced_font(spacing: int) -> FontVariation:
	var variation := FontVariation.new()
	variation.base_font = PixelThemeScript.bitmap_font("lg_gold")
	variation.spacing_glyph = spacing
	return variation


func _add_wordmark(parent: VBoxContainer) -> void:
	var wordmark := _make_label("KYIV", roundi(68.0 * UI), MENU_INK)
	wordmark.add_theme_font_override("font", PixelThemeScript.bitmap_font("lg_gold"))
	wordmark.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	parent.add_child(wordmark)

	var subtitle := _make_label("CALL OF THE KING  /  KINGDOM STRATEGY", roundi(17.0 * UI), MENU_RUST)
	subtitle.add_theme_font_override("font", _spaced_font(2))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	parent.add_child(subtitle)


func _build_profile_card(index: int) -> Control:
	var card := Control.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_FILL
	card.mouse_filter = Control.MOUSE_FILTER_STOP

	var surface := PixelCardSurface.new()
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(surface)

	var card_margin := MarginContainer.new()
	card_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	card_margin.add_theme_constant_override("margin_left", roundi(26.0 * UI))
	card_margin.add_theme_constant_override("margin_top", roundi(22.0 * UI))
	card_margin.add_theme_constant_override("margin_right", roundi(26.0 * UI))
	card_margin.add_theme_constant_override("margin_bottom", roundi(22.0 * UI))
	card.add_child(card_margin)

	var card_layout := VBoxContainer.new()
	card_layout.add_theme_constant_override("separation", 0)
	card_margin.add_child(card_layout)

	var empty_card := _build_empty_profile_view(index)
	var saved_card := _build_saved_profile_view(index)
	var editor_card := _build_profile_editor(index)
	for part: Dictionary in [empty_card, saved_card, editor_card]:
		(part["view"] as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
		card_layout.add_child(part["view"])
	_profile_cards.append({
		"surface": surface,
		"empty": empty_card,
		"saved": saved_card,
		"editor": editor_card
	})
	return card


func _build_empty_profile_view(index: int) -> Dictionary:
	var view := VBoxContainer.new()
	view.add_theme_constant_override("separation", roundi(10.0 * UI))

	var title := _make_label("ПРОФИЛЬ %d" % (index + 1), roundi(30.0 * UI), CARD_TEXT)
	title.add_theme_font_override("font", PixelThemeScript.bitmap_font("lg_gold"))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	view.add_child(title)

	var status := _make_label("ПУСТО", roundi(22.0 * UI), GOLD)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	view.add_child(status)

	var description := _make_label(PROFILE_DESCRIPTION, roundi(19.0 * UI), CARD_TEXT)
	description.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	view.add_child(description)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.add_child(spacer)

	var new_profile_button := _make_button("НОВЫЙ ПРОФИЛЬ", "cream", "", roundi(22.0 * UI))
	new_profile_button.custom_minimum_size.y = roundi(46.0 * UI)
	new_profile_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	new_profile_button.pressed.connect(_open_profile_editor.bind(index, false))
	view.add_child(new_profile_button)
	return {"view": view, "status": status}


func _build_saved_profile_view(index: int) -> Dictionary:
	var view := VBoxContainer.new()
	view.add_theme_constant_override("separation", roundi(8.0 * UI))

	# 1. Шапка: имя профиля и две квадратные кнопки (переименовать, удалить).
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", roundi(8.0 * UI))
	view.add_child(header)
	var name_label := _make_label("", roundi(30.0 * UI), CARD_TEXT)
	name_label.add_theme_font_override("font", PixelThemeScript.bitmap_font("lg_gold"))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_label.clip_text = true
	header.add_child(name_label)
	var edit_button := _make_icon_button("edit", "Изменить имя профиля")
	edit_button.pressed.connect(_open_profile_editor.bind(index, true))
	header.add_child(edit_button)
	var delete_button := _make_icon_button("delete", "Удалить профиль")
	delete_button.pressed.connect(_ask_delete_profile.bind(index))
	header.add_child(delete_button)

	# 2. Статус сохранения.
	var status := _make_label("", roundi(24.0 * UI), GOLD)
	view.add_child(status)

	# 3. Слава.
	var glory := _make_label("СЛАВА: 0", roundi(30.0 * UI), Color.WHITE)
	view.add_child(glory)

	# 4. Прогресс преимуществ: полоса слева, подпись справа.
	var advantage_row := HBoxContainer.new()
	advantage_row.add_theme_constant_override("separation", roundi(14.0 * UI))
	view.add_child(advantage_row)
	var advantage_bar := ProgressBar.new()
	advantage_bar.min_value = 0
	advantage_bar.max_value = 15
	advantage_bar.show_percentage = false
	advantage_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	advantage_bar.custom_minimum_size = Vector2(roundi(110.0 * UI), maxf(5.0, roundi(12.0 * UI)))
	advantage_bar.add_theme_stylebox_override("background", _flat_style(
			Color("#0B0F14"), Color("#0B0F14"), 0))
	advantage_bar.add_theme_stylebox_override("fill", _flat_style(GOLD, GOLD, 0))
	advantage_row.add_child(advantage_bar)
	var advantage_label := _make_label("0 / 15 ПРЕИМУЩЕСТВ", roundi(17.0 * UI), Color(1.0, 1.0, 1.0, 0.92))
	advantage_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	advantage_row.add_child(advantage_label)

	# 5. Размеры I–V.
	var sizes_row := HBoxContainer.new()
	sizes_row.add_theme_constant_override("separation", roundi(7.0 * UI))
	view.add_child(sizes_row)
	var sizes_label := _make_label("РАЗМЕРЫ", roundi(20.0 * UI), GOLD)
	sizes_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sizes_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sizes_row.add_child(sizes_label)
	var size_chips: Array[PanelContainer] = []
	for size_name in ["I", "II", "III", "IV", "V"]:
		var chip := PanelContainer.new()
		chip.custom_minimum_size = Vector2(roundi(36.0 * UI), roundi(36.0 * UI))
		var chip_label := _make_label(size_name, roundi(17.0 * UI), GOLD_MUTED)
		chip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		chip_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		chip.add_child(chip_label)
		sizes_row.add_child(chip)
		size_chips.append(chip)

	# 6. Статус осады.
	var siege_status := _make_label("", roundi(18.0 * UI), GOLD)
	siege_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	view.add_child(siege_status)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.add_child(spacer)

	# 7. Кнопки внизу карточки.
	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", roundi(12.0 * UI))
	view.add_child(actions)
	var play_button := _make_button("ИГРАТЬ", "cream", "", roundi(25.0 * UI))
	play_button.custom_minimum_size.y = roundi(46.0 * UI)
	play_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play_button.pressed.connect(_play_profile.bind(index))
	actions.add_child(play_button)
	var continue_button := _make_button("ПРОДОЛЖИТЬ", "cream", "", roundi(25.0 * UI))
	continue_button.custom_minimum_size.y = roundi(46.0 * UI)
	continue_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	continue_button.pressed.connect(_continue_profile.bind(index))
	actions.add_child(continue_button)

	return {
		"view": view,
		"name": name_label,
		"status": status,
		"glory": glory,
		"advantage_bar": advantage_bar,
		"advantage_label": advantage_label,
		"size_chips": size_chips,
		"siege_status": siege_status,
		"continue_button": continue_button
	}


func _build_profile_editor(index: int) -> Dictionary:
	var view := VBoxContainer.new()
	view.add_theme_constant_override("separation", roundi(10.0 * UI))
	var title := _make_label("НОВЫЙ ПРОФИЛЬ", roundi(28.0 * UI), CARD_TEXT)
	title.add_theme_font_override("font", PixelThemeScript.bitmap_font("lg_gold"))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	view.add_child(title)

	var name_caption := _make_label("ИМЯ ПРОФИЛЯ", roundi(20.0 * UI), GOLD)
	name_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	view.add_child(name_caption)

	var name_edit := LineEdit.new()
	name_edit.custom_minimum_size.y = roundi(56.0 * UI)
	name_edit.max_length = 24
	name_edit.placeholder_text = "Введите имя"
	name_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_edit.add_theme_stylebox_override("normal", _flat_style(CREAM, GOLD, 2))
	name_edit.add_theme_stylebox_override("focus", _flat_style(CREAM_HOVER, GOLD_BRIGHT, 2))
	name_edit.add_theme_color_override("font_color", MENU_INK)
	name_edit.add_theme_color_override("font_placeholder_color", Color("#7d6a53"))
	name_edit.add_theme_font_size_override("font_size", roundi(26.0 * UI))
	name_edit.text_changed.connect(_on_profile_name_changed.bind(index))
	view.add_child(name_edit)
	_name_edits.append(name_edit)

	var validation_label := _make_label("", roundi(18.0 * UI), Color("#ffb0a5"))
	validation_label.custom_minimum_size.y = roundi(40.0 * UI)
	validation_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	validation_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	view.add_child(validation_label)
	_validation_labels.append(validation_label)

	var description := _make_label(PROFILE_DESCRIPTION, roundi(18.0 * UI), GOLD_MUTED)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	view.add_child(description)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.add_child(spacer)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", roundi(10.0 * UI))
	view.add_child(actions)
	var cancel_button := _make_button("ОТМЕНА", "dark", "", roundi(21.0 * UI))
	cancel_button.custom_minimum_size.y = roundi(46.0 * UI)
	cancel_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel_button.pressed.connect(_cancel_profile_editor.bind(index))
	actions.add_child(cancel_button)
	var start_button := _make_button("НАЧАТЬ", "cream", "", roundi(21.0 * UI))
	start_button.custom_minimum_size.y = roundi(46.0 * UI)
	start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	start_button.pressed.connect(_start_selected_profile.bind(index))
	actions.add_child(start_button)
	_start_buttons.append(start_button)
	return {"view": view, "title": title, "start_button": start_button}


func _build_footer_buttons(parent: HBoxContainer) -> void:
	var ratings := _make_button("РЕЙТИНГИ", "dark", "", roundi(20.0 * UI))
	ratings.custom_minimum_size = Vector2(roundi(150.0 * UI), roundi(52.0 * UI))
	ratings.disabled = true
	parent.add_child(ratings)

	var feedback := _make_button("ОТЗЫВ", "dark", "", roundi(20.0 * UI))
	feedback.custom_minimum_size = Vector2(roundi(110.0 * UI), roundi(52.0 * UI))
	feedback.pressed.connect(func() -> void: feedback_requested.emit())
	parent.add_child(feedback)

	var settings := _make_button("НАСТРОЙКИ", "dark", "", roundi(20.0 * UI))
	settings.custom_minimum_size = Vector2(roundi(164.0 * UI), roundi(52.0 * UI))
	settings.pressed.connect(func() -> void: settings_requested.emit())
	parent.add_child(settings)

	var exit := _make_button("ВЫЙТИ ИЗ ИГРЫ", "dark", "", roundi(20.0 * UI))
	exit.custom_minimum_size = Vector2(roundi(214.0 * UI), roundi(52.0 * UI))
	exit.pressed.connect(func() -> void: exit_requested.emit())
	parent.add_child(exit)


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", maxi(font_size, 10))
	label.add_theme_color_override("font_color", color)
	return label


## skin: "cream" — светлая кнопка действия, "dark" — тёмная с золотой рамкой.
## icon_frame оставлен ради совместимости вызовов: в новом макете иконок на кнопках нет.
func _make_button(text: String, skin: String, _icon_frame: String = "", font_size: int = 20) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, roundi(46.0 * UI))
	button.focus_mode = Control.FOCUS_ALL
	var light := skin == "cream"
	var normal_bg := CREAM if light else NAVY_SOLID
	var hover_bg := CREAM_HOVER if light else Color("#232F3D")
	var pressed_bg := CREAM_PRESSED if light else Color("#11171F")
	button.add_theme_stylebox_override("normal", _button_style(normal_bg, GOLD))
	button.add_theme_stylebox_override("hover", _button_style(hover_bg, GOLD_BRIGHT))
	button.add_theme_stylebox_override("pressed", _button_style(pressed_bg, GOLD))
	button.add_theme_stylebox_override("focus", _button_style(hover_bg, Color.WHITE))
	button.add_theme_stylebox_override("disabled", _button_style(INACTIVE_BG, Color(GOLD, 0.35)))
	var font := PixelThemeScript.bitmap_font("lg_gold")
	if font != null:
		button.add_theme_font_override("font", font)
	button.add_theme_font_size_override("font_size", maxi(font_size, 11))
	var text_color := MENU_INK if light else GOLD_BRIGHT
	button.add_theme_color_override("font_color", text_color)
	button.add_theme_color_override("font_hover_color", text_color.lightened(0.12))
	button.add_theme_color_override("font_pressed_color", text_color.darkened(0.1))
	button.add_theme_color_override("font_focus_color", text_color)
	button.add_theme_color_override("font_disabled_color", INACTIVE_TEXT)
	button.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0))
	button.add_theme_constant_override("outline_size", 0)
	var frame := GoldFrame.new()
	frame.line_color = Color("#6E472B") if light else GOLD
	frame.dot_color = GOLD_BRIGHT
	button.add_child(frame)
	return button


func _make_icon_button(icon_kind: StringName, tooltip: String) -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(roundi(38.0 * UI), roundi(38.0 * UI))
	button.size_flags_horizontal = Control.SIZE_SHRINK_END
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.tooltip_text = tooltip
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var background := NAVY_SOLID if state != "hover" else Color("#232F3D")
		var style := _button_style(background, GOLD if state != "hover" else GOLD_BRIGHT)
		style.content_margin_left = 0.0
		style.content_margin_right = 0.0
		style.content_margin_top = 0.0
		style.content_margin_bottom = 0.0
		button.add_theme_stylebox_override(state, style)
	var glyph := ProfileActionGlyph.new()
	glyph.glyph_kind = icon_kind
	glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(glyph)
	return button


func _button_style(background: Color, border: Color) -> StyleBoxFlat:
	var style := _flat_style(background, border, 2)
	style.content_margin_left = 10.0
	style.content_margin_right = 10.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	return style


func _flat_style(background: Color, border: Color, border_width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(border_width)
	return style


## Раскладка в процентах: интерфейс сдвинут вправо (слева ~32 % — воин со знаменем), карточки — три равные колонки.
func _layout_profile_cards() -> void:
	if not is_instance_valid(_cards_row) or not is_instance_valid(_safe_area):
		return
	var viewport_size := get_viewport_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	_safe_area.add_theme_constant_override("margin_left", roundi(viewport_size.x * 0.323))
	_safe_area.add_theme_constant_override("margin_right", roundi(viewport_size.x * 0.058))
	_safe_area.add_theme_constant_override("margin_top", roundi(viewport_size.y * 0.037))
	_safe_area.add_theme_constant_override("margin_bottom", roundi(viewport_size.y * 0.03))
	# Строка «Выберите профиль» — примерно на 30 % высоты, карточки сразу под ней (≈36–73 %).
	_top_spacer.custom_minimum_size.y = viewport_size.y * 0.162
	var card_height := clampf(viewport_size.y * 0.375, 250.0, 520.0)
	_cards_row.add_theme_constant_override("separation", roundi(viewport_size.x * 0.0146))
	for child in _cards_row.get_children():
		var card := child as Control
		if card != null:
			card.custom_minimum_size = Vector2(0.0, card_height)


func _select_profile(index: int) -> void:
	if index < 0 or index >= _profiles.size():
		push_error("Invalid profile slot selected: %d" % index)
		return
	_open_profile_editor(index, false)


func _open_profile_editor(index: int, editing_existing: bool) -> void:
	if index < 0 or index >= _profiles.size():
		push_error("Invalid profile slot edited: %d" % index)
		return
	_selected_profile = index
	_editing_profiles[index] = true
	_editing_existing[index] = editing_existing
	_original_profile_names[index] = _profiles[index]
	_validation_messages[index] = ""
	var editor: Dictionary = _profile_cards[index]["editor"]
	(editor["title"] as Label).text = (
		"ИЗМЕНИТЬ ПРОФИЛЬ" if editing_existing else "НОВЫЙ ПРОФИЛЬ"
	)
	(editor["start_button"] as Button).text = (
		"СОХРАНИТЬ" if editing_existing else "НАЧАТЬ"
	)
	_name_edits[index].text = _profiles[index]
	_refresh_cards()
	_name_edits[index].call_deferred("grab_focus")


func _cancel_profile_editor(index: int) -> void:
	if index < 0 or index >= _profiles.size():
		push_error("Invalid profile slot edit cancelled: %d" % index)
		return
	_profiles[index] = _original_profile_names[index]
	_name_edits[index].text = _profiles[index]
	_validation_messages[index] = ""
	_editing_profiles[index] = false
	_editing_existing[index] = false
	_refresh_cards()


func _start_selected_profile(index: int) -> void:
	if index != _selected_profile or not _editing_profiles[index]:
		push_error("Attempted to start an inactive profile editor.")
		return
	var profile_name := _name_edits[index].text.strip_edges()
	if not _is_valid_profile_name(profile_name):
		_validation_messages[index] = ("Введите 2–24 символа: буквы, цифры, пробел, дефис или апостроф.")
		_refresh_validation(index)
		return
	_validation_messages[index] = ""
	if not save_active_profile():
		return
	if _editing_existing[index]:
		var save_manager := SaveManagerScript.new()
		if save_manager.has_save(index + 1):
			var save_data: Dictionary = save_manager.load_game(index + 1)
			save_data["profile_name"] = profile_name
			if not save_manager.save_game(index + 1, save_data):
				_validation_messages[index] = "Не удалось обновить сохранение."
				_refresh_validation(index)
				return
		_editing_profiles[index] = false
		_editing_existing[index] = false
		_refresh_cards()
		return
	_editing_profiles[index] = false
	_editing_existing[index] = false
	_refresh_cards()
	profile_started.emit(index + 1, profile_name)


func _play_profile(index: int) -> void:
	if index < 0 or index >= _profiles.size():
		push_error("Invalid profile slot started: %d" % index)
		return
	_selected_profile = index
	if _profiles[index].strip_edges().is_empty():
		_open_profile_editor(index, false)
		return
	if not _is_valid_profile_name(_profiles[index]):
		show_profile_error("Введите корректное имя профиля.")
		return
	if not save_active_profile():
		return
	profile_started.emit(index + 1, _profiles[index].strip_edges())


func _continue_profile(index: int) -> void:
	if index < 0 or index >= _profiles.size():
		push_error("Invalid profile slot continued: %d" % index)
		return
	_selected_profile = index
	var save_manager := SaveManagerScript.new()
	if not save_manager.has_save(index + 1):
		return
	profile_continue_requested.emit(index + 1, _profiles[index].strip_edges())


func _ask_delete_profile(index: int) -> void:
	if index < 0 or index >= _profiles.size():
		push_error("Invalid profile slot deletion requested: %d" % index)
		return
	var dialog := ConfirmationDialog.new()
	dialog.title = "Удалить профиль?"
	dialog.dialog_text = (
		"Профиль «%s» и сохранение этого слота будут удалены." % _profiles[index]
	)
	add_child(dialog)
	dialog.get_ok_button().text = "Удалить"
	dialog.get_cancel_button().text = "Отмена"
	dialog.confirmed.connect(_delete_profile.bind(index, dialog))
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()


func _delete_profile(index: int, dialog: ConfirmationDialog) -> void:
	var save_manager := SaveManagerScript.new()
	if save_manager.has_save(index + 1) and not save_manager.delete_game(index + 1):
		push_error("Could not delete save for profile slot %d." % (index + 1))
		dialog.queue_free()
		return
	_selected_profile = index
	var previous_name := _profiles[index]
	_profiles[index] = ""
	_editing_profiles[index] = false
	_editing_existing[index] = false
	if not _save_profiles():
		_profiles[index] = previous_name
		_refresh_cards()
		push_error("Could not persist profile deletion for slot %d." % (index + 1))
		dialog.queue_free()
		return
	_name_edits[index].text = ""
	_refresh_cards()
	dialog.queue_free()


func _on_profile_name_changed(value: String, index: int) -> void:
	_profiles[index] = value
	if value.strip_edges().is_empty() or _is_valid_profile_name(value):
		_validation_messages[index] = ""
	else:
		_validation_messages[index] = ("Имя: 2–24 символа; буквы, цифры, пробел, дефис или апостроф.")
	_refresh_validation(index)


func _refresh_cards() -> void:
	var save_manager := SaveManagerScript.new()
	for index in range(_profiles.size()):
		var card: Dictionary = _profile_cards[index]
		var empty_card: Dictionary = card["empty"]
		var saved_card: Dictionary = card["saved"]
		var editor_card: Dictionary = card["editor"]
		var summary := save_manager.slot_summary(index + 1)
		var has_save := bool(summary.get("exists", false))
		var profile_name := _profiles[index].strip_edges()
		if profile_name.is_empty() and has_save:
			profile_name = str(summary.get("profile_name", "")).strip_edges()
			if profile_name.is_empty():
				profile_name = "Профиль %d" % (index + 1)
			_profiles[index] = profile_name
		var has_profile := not profile_name.is_empty()
		var editing := _editing_profiles[index]
		(empty_card["view"] as Control).visible = not has_profile and not editing
		(saved_card["view"] as Control).visible = has_profile and not editing
		(editor_card["view"] as Control).visible = editing

		var surface := card["surface"] as PixelCardSurface
		surface.fill_color = ACTIVE_CARD_COLOR if index == _selected_profile else CARD_COLOR
		surface.border_color = GOLD_BRIGHT if index == _selected_profile else GOLD
		surface.queue_redraw()

		if has_profile:
			(saved_card["name"] as Label).text = profile_name
			(saved_card["status"] as Label).text = (
				"ЕСТЬ СОХРАНЕНИЕ" if has_save else "НОВАЯ ПАРТИЯ"
			)
			(saved_card["glory"] as Label).text = "СЛАВА: %d" % int(summary.get("score", 0))
			var benefit_count := _count_profile_benefits(summary.get("upgrades", {}))
			(saved_card["advantage_bar"] as ProgressBar).value = benefit_count
			(saved_card["advantage_label"] as Label).text = (
				"%d / 15 ПРЕИМУЩЕСТВ" % benefit_count
			)
			var size_index := clampi(int(summary.get("map_size", 0)), 0, 4)
			var size_chips: Array = saved_card["size_chips"]
			for chip_index in size_chips.size():
				var chip := size_chips[chip_index] as PanelContainer
				var selected_size := chip_index == size_index
				chip.add_theme_stylebox_override("panel", _flat_style(
						Color("#0A0E14") if selected_size else Color(0.16, 0.14, 0.07, 0.75),
						Color.WHITE if selected_size else Color(GOLD, 0.55),
						2 if selected_size else 1))
				var chip_label := chip.get_child(0) as Label
				chip_label.add_theme_color_override(
						"font_color", Color.WHITE if selected_size else GOLD_MUTED)
			(saved_card["siege_status"] as Label).text = _profile_siege_status(summary, has_save).to_upper()
			(saved_card["continue_button"] as Button).disabled = not has_save
		_refresh_validation(index)


func _refresh_validation(index: int) -> void:
	_validation_labels[index].text = _validation_messages[index]
	_start_buttons[index].disabled = (
		not _editing_profiles[index]
		or not _is_valid_profile_name(_name_edits[index].text)
	)


func _count_profile_benefits(upgrades: Variant) -> int:
	if typeof(upgrades) != TYPE_DICTIONARY:
		return 0
	var count := 0
	for level in upgrades.values():
		count += maxi(0, int(level))
	return mini(15, count)


func _profile_siege_status(save_data: Dictionary, has_save: bool) -> String:
	if not has_save:
		return "Осада ещё не началась"
	if str(save_data.get("phase", "")) != "siege":
		return "Осада ещё не началась"
	var target := int(save_data.get("victory_wave_target", 10))
	var target_text := "без ограничения" if target >= 999 else str(target)
	return "Идёт осада · раунд %d из %s" % [int(save_data.get("wave", 0)), target_text]


func _is_valid_profile_name(value: String) -> bool:
	var normalized := value.strip_edges()
	if normalized.length() < 2 or normalized.length() > 24:
		return false
	return _name_regex.search(normalized) != null


func _load_profiles() -> void:
	var config := ConfigFile.new()
	var error := config.load(PROFILE_CONFIG_PATH)
	if error == ERR_FILE_NOT_FOUND:
		return
	if error != OK:
		push_error("Could not load profile data (%d)." % error)
		return
	for index in range(_profiles.size()):
		_profiles[index] = str(config.get_value("profiles", str(index + 1), ""))


func _save_profiles() -> bool:
	var config := ConfigFile.new()
	var load_error := config.load(PROFILE_CONFIG_PATH)
	if load_error != OK and load_error != ERR_FILE_NOT_FOUND:
		push_error("Could not read profile data before saving (%d)." % load_error)
		return false
	for index in range(_profiles.size()):
		config.set_value("profiles", str(index + 1), _profiles[index])
	var error := config.save(PROFILE_CONFIG_PATH)
	if error != OK:
		push_error("Could not save profile data (%d)." % error)
		return false
	return true


func _sync_profile_names_from_saves() -> void:
	var save_manager := SaveManagerScript.new()
	for index in range(_profiles.size()):
		if not _profiles[index].strip_edges().is_empty():
			continue
		var save_data := save_manager.load_game(index + 1)
		var saved_name := str(save_data.get("profile_name", "")).strip_edges()
		if not saved_name.is_empty():
			_profiles[index] = saved_name
