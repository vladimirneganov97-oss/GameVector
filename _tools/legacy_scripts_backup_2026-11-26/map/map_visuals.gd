@tool
class_name MapVisuals
extends Node2D
## Отрисовка карты: террейн, замок (секции), маяки, дорога снабжения.
## Всё строится из данных CastleLayout. Умеет работать в редакторе
## (preview_mode) — сцены просмотра открываются без запуска игры.

var layout: CastleLayout
var preview_mode := false  # в редакторе не трогаем автолоады
var _terrain: Sprite2D
var _section_sprites: Dictionary = {}  # id секции -> Sprite2D
var _gate_sprite: Sprite2D
var _beacon_nodes: Array[Sprite2D] = []
var _prop_nodes: Array[Sprite2D] = []


func setup(p_layout: CastleLayout, p_preview := false) -> void:
	layout = p_layout
	preview_mode = p_preview
	z_index = -10
	_build_terrain()
	_build_props()


func _editor_ready() -> void:
	# Для preview-сцен: раскладка по умолчанию без seed.
	if layout == null:
		layout = CastleLayout.new()
		layout.setup(0, 1)
	setup(layout, true)
	build_castle(layout.build_sections())


func _build_terrain() -> void:
	if _terrain != null and is_instance_valid(_terrain):
		_terrain.queue_free()
	_terrain = Sprite2D.new()
	# В preview-режиме (редактор) автолоады недоступны — путь прямой.
	var path := "res://assets_improved/pixel_native/map/castle_map.png"
	var tex: Texture2D = load(path)
	if tex != null:
		_terrain.texture = tex
		var s := layout.world_scale
		_terrain.scale = Vector2(s, s)
		# Центр карты в мире — (0,0), поэтому спрайт центрируем на world_size/2.
		_terrain.centered = false
		_terrain.position = Vector2.ZERO
	add_child(_terrain)
	if _sepia_enabled():
		_terrain.modulate = Color(0.93, 0.84, 0.66)


func _sepia_enabled() -> bool:
	if preview_mode:
		return false
	return GameSettings.sepia_map


func _build_props() -> void:
	for node in _prop_nodes:
		if is_instance_valid(node):
			node.queue_free()
	_prop_nodes.clear()
	var tex: Texture2D = load("res://assets_improved/pixel_native/structures/tree.png")
	if tex == null:
		return
	var s := layout.world_scale * 0.8
	for spot in layout.prop_spots:
		var spr := Sprite2D.new()
		spr.texture = tex
		spr.position = layout.to_world(spot)
		spr.scale = Vector2(s, s)
		spr.z_index = 1
		add_child(spr)
		_prop_nodes.append(spr)


## Строит замок из секций (wall/gate/tower/keep). Вызывается менеджером.
func build_castle(sections: Array[Dictionary]) -> void:
	for id in _section_sprites:
		var spr: Sprite2D = _section_sprites[id]
		if is_instance_valid(spr):
			spr.queue_free()
	_section_sprites.clear()
	for section in sections:
		var spr := Sprite2D.new()
		var kind: StringName = section["kind"]
		var tex: Texture2D
		match kind:
			&"wall":
				tex = load("res://assets_improved/pixel_native/structures/wall_segment.png")
				if bool(section.get("rotated", false)):
					spr.rotation_degrees = 90.0
			&"gate":
				tex = load("res://assets_improved/pixel_native/structures/gate_wood.png")
			&"tower":
				tex = load("res://assets_improved/pixel_native/structures/tower.png")
			&"keep":
				tex = load("res://assets_improved/pixel_native/structures/tower.png")
				spr.scale = Vector2(2.0, 2.0) * layout.world_scale / 8.0
		if tex != null:
			spr.texture = tex
		spr.position = section["world_pos"]
		if kind != &"keep":
			var s := layout.world_scale
			spr.scale = Vector2(s, s)
		# Спрайт растёт вверх: origin у низа, чтобы y-sort работал правильно.
		spr.offset = Vector2(0, -tex.get_height() * 0.5) if tex != null else Vector2.ZERO
		add_child(spr)
		_section_sprites[int(section["id"])] = spr
		if kind == &"gate":
			_gate_sprite = spr


func build_beacons() -> Array[Sprite2D]:
	for node in _beacon_nodes:
		if is_instance_valid(node):
			node.queue_free()
	_beacon_nodes.clear()
	var tex: Texture2D = load("res://assets_improved/pixel_native/structures/beacon.png")
	if tex == null:
		return _beacon_nodes
	for spot in layout.BEACON_SPOTS:
		var spr := Sprite2D.new()
		spr.texture = tex
		spr.position = layout.to_world(spot)
		var s := layout.world_scale * 0.9
		spr.scale = Vector2(s, s)
		spr.modulate = Color(0.55, 0.55, 0.55)  # потушен
		add_child(spr)
		_beacon_nodes.append(spr)
	return _beacon_nodes


func build_supply() -> void:
	# Посты снабжения вдоль дороги.
	var tex: Texture2D = load("res://assets_improved/pixel_native/structures/tower_wood.png")
	if tex == null:
		return
	for post in layout.SUPPLY_POSTS:
		var spr := Sprite2D.new()
		spr.texture = tex
		spr.position = layout.to_world(post)
		var s := layout.world_scale * 0.7
		spr.scale = Vector2(s, s)
		add_child(spr)


## Обновление секции после урона/разрушения.
func update_section(section: Dictionary) -> void:
	var spr: Sprite2D = _section_sprites.get(int(section["id"]), null)
	if spr == null or not is_instance_valid(spr):
		return
	if bool(section.get("destroyed", false)):
		spr.modulate = Color(0.35, 0.3, 0.28)
	else:
		var ratio := float(section["hp"]) / maxf(float(section["max_hp"]), 1.0)
		if ratio < 0.55:
			spr.modulate = Color(0.8, 0.72, 0.66)
		else:
			spr.modulate = Color.WHITE


func set_gate_open(open: bool) -> void:
	if _gate_sprite == null or not is_instance_valid(_gate_sprite):
		return
	# Открытые ворота: полупрозрачные, чтобы был виден проход.
	_gate_sprite.modulate.a = 0.35 if open else 1.0


func clear_all() -> void:
	for id in _section_sprites:
		var spr: Sprite2D = _section_sprites[id]
		if is_instance_valid(spr):
			spr.queue_free()
	_section_sprites.clear()
	for node in _beacon_nodes:
		if is_instance_valid(node):
			node.queue_free()
	_beacon_nodes.clear()
	for node in _prop_nodes:
		if is_instance_valid(node):
			node.queue_free()
	_prop_nodes.clear()
