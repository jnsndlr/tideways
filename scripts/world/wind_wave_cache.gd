class_name WindWaveCache
extends SubViewport
## Bakes the time-independent warp and six octave amplitudes once per map.
## Wind, wave travel, foam and wakes continue to animate in the water shader.

const TILE_SIZE := 1280
const NOISE_EXTENT := 15.0
const BAKE_SHADER := preload("res://shaders/wind_cache.gdshader")

var _water: ShaderMaterial


func _init(water: ShaderMaterial) -> void:
	_water = water
	name = "WindWaveCache"
	disable_3d = true
	# Alpha holds two of the amplitudes. Opaque viewports replace it with 1.
	transparent_bg = true
	use_hdr_2d = true
	size = Vector2i(TILE_SIZE * 2, TILE_SIZE)
	render_target_update_mode = SubViewport.UPDATE_ONCE


func _ready() -> void:
	var material := ShaderMaterial.new()
	material.shader = BAKE_SHADER
	material.set_shader_parameter("extent", NOISE_EXTENT)
	material.set_shader_parameter("tile_size", float(TILE_SIZE))
	var rect := ColorRect.new()
	rect.size = size
	rect.material = material
	add_child(rect)
	RenderingServer.frame_post_draw.connect(_publish, CONNECT_ONE_SHOT)


func _publish() -> void:
	if is_inside_tree():
		_water.set_shader_parameter("wind_cache", get_texture())
		_water.set_shader_parameter("wind_cache_extent", NOISE_EXTENT)


func _exit_tree() -> void:
	_water.set_shader_parameter("wind_cache_extent", 0.0)
	_water.set_shader_parameter("wind_cache", null)
