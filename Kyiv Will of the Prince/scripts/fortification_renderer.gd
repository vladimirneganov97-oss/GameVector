class_name FortificationRenderer
extends Node2D
## Создаёт отдельные слои стен, ворот и башен с предсказуемым Z-порядком.

const FortificationRenderLayerScript = preload(
		"res://scripts/fortification_render_layer.gd")
const WOOD_ROUND_TOWER_TEXTURE: Texture2D = preload(
		"res://Textures/Buildings/Walls/Legacy/tower_wood_round_1x.png")
const STONE_SQUARE_TOWER_TEXTURE: Texture2D = preload(
		"res://Textures/Buildings/Walls/Legacy/tower_stone_square_1x.png")
const WOOD_GATEHOUSE_TEXTURE: Texture2D = preload(
		"res://Textures/Buildings/Walls/Legacy/barbican_gate_1x.png")
const STONE_GATEHOUSE_TEXTURE: Texture2D = preload(
		"res://Textures/Buildings/Walls/Legacy/barbican_gate_stone_1x.png")

const FORTIFICATION_Z_INDEX := -8
const WALLS_Z_INDEX := 0
const GATES_Z_INDEX := 10  # эффективный Z = 2: скрывает наземных юнитов (Z=0, 1) под аркой
const TOWERS_Z_INDEX := 2
const SELECTION_Z_INDEX := 11  # эффективный Z = 3: рамка выделения поверх ворот
const LAYER_PARTS := [0, 1, 2, 3]
const LAYER_NAMES := ["Walls", "Gates", "Towers", "Selection"]
const LAYER_Z_INDICES := [
	WALLS_Z_INDEX, GATES_Z_INDEX, TOWERS_Z_INDEX, SELECTION_Z_INDEX
]

var world_map: WorldMap
var structures_texture: Texture2D
var frames: Dictionary = {}
var render_layers: Array[Node2D] = []


func configure(p_map: WorldMap, p_texture: Texture2D,
		p_frames: Dictionary) -> void:
	world_map = p_map
	structures_texture = p_texture
	frames = p_frames
	z_index = FORTIFICATION_Z_INDEX
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_ensure_render_layers()
	for index in render_layers.size():
		render_layers[index].call("configure", world_map, structures_texture,
				frames, WOOD_ROUND_TOWER_TEXTURE, STONE_SQUARE_TOWER_TEXTURE,
				WOOD_GATEHOUSE_TEXTURE, STONE_GATEHOUSE_TEXTURE,
				LAYER_PARTS[index], LAYER_Z_INDICES[index])


func refresh() -> void:
	for layer in render_layers:
		layer.queue_redraw()


func set_selected_gatehouse(index: int) -> void:
	if render_layers.size() < LAYER_NAMES.size():
		return
	var selection_layer := render_layers[3] as FortificationRenderLayer
	selection_layer.selected_gatehouse_index = index
	selection_layer.queue_redraw()


func _ensure_render_layers() -> void:
	if not render_layers.is_empty():
		return
	for index in LAYER_NAMES.size():
		var layer := Node2D.new()
		layer.name = LAYER_NAMES[index]
		layer.set_script(FortificationRenderLayerScript)
		add_child(layer)
		render_layers.append(layer)
