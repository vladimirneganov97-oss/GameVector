extends Control

const SKY_TINTS: Array[Color] = [
	Color("#efbd8d"),
	Color("#f2d5a5"),
	Color("#e88c65"),
	Color("#393541"),
	Color("#efbd8d")
]
const LAYER_FILES := [
	"01_sky.png",
	"02_stars.png",
	"03_twinkle.png",
	"04_moon.png",
	"05_moon_rays_ADD.png",
	"06_cloud_3.png",
	"07_cloud_4.png",
	"08_cloud_5.png",
	"09_mountains_far.png",
	"10_horizon_glow_ADD.png",
	"11_hills_far.png",
	"12_fog_far.png",
	"13_birds.png",
	"14_hills_mid.png",
	"15_fog_mid.png",
	"16_castle.png",
	"17_castle_glow_ADD.png",
	"18_castle_flags.png",
	"19_hills_near.png",
	"20_fog_near.png",
	"21_pine_0.png",
	"22_pine_1.png",
	"23_pine_2.png",
	"24_pine_3.png",
	"25_pine_4.png",
	"26_pine_5.png",
	"30_ground.png",
	"31_fireflies.png",
	"32_fg_ground.png",
	"33_fg_branch_left.png",
	"34_fg_branch_right.png",
	"35_ui_shade_left.png",
	"36_ui_shade_right.png",
	"37_vignette.png",
	"38_grain.png"
]
const LAYER_TEXTURES := [
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__01_sky.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__02_stars.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__03_twinkle.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__04_moon.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__05_moon_rays_ADD.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__06_cloud_3.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__07_cloud_4.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__08_cloud_5.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__09_mountains_far.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__10_horizon_glow_ADD.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__11_hills_far.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__12_fog_far.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__13_birds.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__14_hills_mid.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__15_fog_mid.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__16_castle.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__17_castle_glow_ADD.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__18_castle_flags.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__19_hills_near.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__20_fog_near.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__21_pine_0.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__22_pine_1.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__23_pine_2.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__24_pine_3.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__25_pine_4.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__26_pine_5.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__30_ground.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__31_fireflies.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__32_fg_ground.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__33_fg_branch_left.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__34_fg_branch_right.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__35_ui_shade_left.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__36_ui_shade_right.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__37_vignette.png"),
	preload("res://Textures/UI/MainMenu/Background/Main_Menu__Background__parallax__38_grain.png")
]
const NIGHT_LAYERS := {
	"02_stars.png": "stars",
	"03_twinkle.png": "twinkle",
	"04_moon.png": "night",
	"05_moon_rays_ADD.png": "night",
	"17_castle_glow_ADD.png": "night",
	"31_fireflies.png": "night"
}
const LAYER_MOTION := {
	"04_moon.png": Vector3(24.0, 0.016, 0.5),
	"05_moon_rays_ADD.png": Vector3(24.0, 0.016, 0.5),
	"06_cloud_3.png": Vector3(18.0, 0.025, 0.0),
	"07_cloud_4.png": Vector3(26.0, 0.018, 1.7),
	"08_cloud_5.png": Vector3(14.0, 0.031, 3.2),
	"12_fog_far.png": Vector3(5.0, 0.035, 0.8),
	"13_birds.png": Vector3(42.0, 0.028, 2.4),
	"15_fog_mid.png": Vector3(8.0, 0.032, 2.0),
	"20_fog_near.png": Vector3(12.0, 0.026, 4.1)
}
const LANDSCAPE_LAYERS := [
	"06_cloud_3.png",
	"07_cloud_4.png",
	"08_cloud_5.png",
	"09_mountains_far.png",
	"11_hills_far.png",
	"12_fog_far.png",
	"14_hills_mid.png",
	"15_fog_mid.png",
	"16_castle.png",
	"18_castle_flags.png",
	"19_hills_near.png",
	"20_fog_near.png",
	"21_pine_0.png",
	"22_pine_1.png",
	"23_pine_2.png",
	"24_pine_3.png",
	"25_pine_4.png",
	"26_pine_5.png",
	"30_ground.png",
	"32_fg_ground.png"
]

var _layers: Array[TextureRect] = []
var _layer_files: Array[String] = []
var _phase := 0.0
var _motion_time := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for index in LAYER_FILES.size():
		var file_name: String = LAYER_FILES[index]
		var texture: Texture2D = LAYER_TEXTURES[index]
		var layer := TextureRect.new()
		layer.name = file_name.get_basename()
		layer.texture = texture
		layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		layer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		layer.stretch_mode = TextureRect.STRETCH_SCALE
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		if file_name.ends_with("_ADD.png"):
			var additive := CanvasItemMaterial.new()
			additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
			layer.material = additive
		add_child(layer)
		_layers.append(layer)
		_layer_files.append(file_name)
	set_cycle_phase(_phase)


func _process(delta: float) -> void:
	_motion_time += delta
	for index in _layers.size():
		var file_name: String = _layer_files[index]
		if not LAYER_MOTION.has(file_name):
			continue
		var motion: Vector3 = LAYER_MOTION[file_name]
		var layer := _layers[index]
		var movement := Vector2(
			sin(_motion_time * motion.y + motion.z) * motion.x,
			cos(_motion_time * motion.y + motion.z) * motion.x * 0.08
		)
		layer.offset_left = movement.x
		layer.offset_right = movement.x
		layer.offset_top = movement.y
		layer.offset_bottom = movement.y


func set_cycle_phase(phase: float) -> void:
	_phase = fposmod(phase, 1.0)
	var tint_position := _phase * 4.0
	var segment := mini(3, floori(tint_position))
	var sky_tint := SKY_TINTS[segment].lerp(SKY_TINTS[segment + 1], tint_position - float(segment))
	var landscape_tint := _landscape_tint(_phase)
	var night_strength := clampf(-sin(_phase * TAU) * 1.5, 0.0, 1.0)
	var twilight_strength := clampf(1.0 - absf(sin(_phase * TAU)) * 3.0, 0.0, 1.0)
	for index in _layers.size():
		var file_name := _layer_files[index]
		var tint := Color.WHITE
		if file_name == "01_sky.png":
			tint = sky_tint
		elif LANDSCAPE_LAYERS.has(file_name):
			tint = landscape_tint
		elif file_name == "10_horizon_glow_ADD.png":
			tint.a = twilight_strength * 0.8
		elif NIGHT_LAYERS.has(file_name):
			var role: String = NIGHT_LAYERS[file_name]
			tint.a = (
				(0.62 + 0.38 * absf(sin(_phase * TAU * 2.0))) * night_strength
				if role == "twinkle"
				else night_strength
			)
		elif file_name == "13_birds.png":
			tint.a = 1.0 - night_strength
		elif file_name == "38_grain.png":
			tint.a = 0.16
		_layers[index].modulate = tint


func _landscape_tint(phase: float) -> Color:
	var daylight := maxf(0.0, sin(phase * TAU))
	var twilight := clampf(1.0 - absf(sin(phase * TAU)) * 3.0, 0.0, 1.0)
	return Color("#51495a").lerp(Color("#f0e2c6"), daylight).lerp(
		Color("#c87555"), twilight * 0.72
	)
