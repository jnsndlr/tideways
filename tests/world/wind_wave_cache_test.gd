extends SceneTree
## Run with a rendering driver to check both halves of the wind texture against
## procedural samples. Swapped channels, flipped Y or filtering across the seam
## would move the ripples when switching between cached and analytical water.

const WATER := preload("res://shaders/water.gdshader")
const TEXELS := [Vector2i(640, 640), Vector2i(1, 1278), Vector2i(1278, 1), Vector2i(524, 937)]


func _initialize() -> void:
	_run.call_deferred()


func _check_procedural_water() -> void:
	var map := MapData.new()
	map.half_size = 32.0
	var terrain := Terrain.new(123, map.half_size)
	terrain.h_grid.resize((terrain.n + 1) * (terrain.n + 1))
	var builder := WorldBuilder.new(map, terrain)
	builder.root = Node3D.new()
	builder._build_water()
	var surface := builder.root.get_node("Water") as MeshInstance3D
	var horizon := builder.root.get_node("WaterRing") as MeshInstance3D
	var valid := (
		builder.water_material.shader == WATER
		and surface.material_override == builder.water_material
		and horizon.material_override == builder.water_material
		and not builder.root.has_node("WindWaveCache")
	)
	builder.root.free()
	if not valid:
		printerr("Headless water should use the procedural shader without a cache viewport.")
		quit(1)
		return
	print("TEST PASSED")
	quit()


func _run() -> void:
	if "--check-fallback" in OS.get_cmdline_user_args():
		_check_procedural_water()
		return
	if RenderingServer.get_rendering_device() == null:
		printerr("A rendering device is required for the wind texture check.")
		quit(1)
		return
	var water := ShaderMaterial.new()
	water.shader = WATER
	var cache := WindWaveCache.new(water)
	root.add_child(cache)
	for i in 3:
		await RenderingServer.frame_post_draw
	if water.get_shader_parameter("wind_cache_extent") != WindWaveCache.NOISE_EXTENT:
		printerr("The wind texture was not published.")
		quit(1)
		return
	var sample := ShaderMaterial.new()
	sample.shader = Shader.new()
	sample.shader.code = """
shader_type canvas_item;
render_mode unshaded, blend_disabled;
#include "res://shaders/wind_noise.gdshaderinc"
uniform vec2 point;
void fragment() {
	vec4 v;
	if (UV.x < 0.5) {
		v = vec4(wave_warp(point), wave_patch(point, 0), wave_patch(point, 1));
	} else {
		v = vec4(wave_patch(point, 2), wave_patch(point, 3), wave_patch(point, 4), wave_patch(point, 5));
	}
	vec4 encoded = v * 0.2 + 0.5;
	// Use an opaque reference. The neighboring pixel stores the fourth value in red.
	COLOR = fract(UV.x * 2.0) < 0.5 ? vec4(encoded.rgb, 1.0) : vec4(encoded.aaa, 1.0);
}
"""
	var reference := SubViewport.new()
	reference.disable_3d = true
	reference.use_hdr_2d = true
	reference.size = Vector2i(4, 2)
	reference.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(reference)
	var rect := ColorRect.new()
	rect.material = sample
	rect.size = reference.size
	reference.add_child(rect)
	var baked := cache.get_texture().get_image()
	for xy: Vector2i in TEXELS:
		var uv := (Vector2(xy) - Vector2.ONE * 0.5) / float(WindWaveCache.TILE_SIZE - 2)
		var point := (2.0 * uv - Vector2.ONE) * WindWaveCache.NOISE_EXTENT
		sample.set_shader_parameter("point", point)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var exact := reference.get_texture().get_image()
		for tile in 2:
			var actual := baked.get_pixel(xy.x + tile * WindWaveCache.TILE_SIZE, xy.y)
			var expected := exact.get_pixel(tile * 2, 0)
			expected.a = exact.get_pixel(tile * 2 + 1, 0).r
			# Both evaluations sample the same center in half precision.
			for channel in 4:
				if absf(actual[channel] - expected[channel]) > 0.002:
					printerr(
						"Wind cache disagrees at ", point, " tile ", tile, " channel ", channel
					)
					quit(1)
					return
	root.remove_child(cache)
	if (
		water.get_shader_parameter("wind_cache_extent") != 0.0
		or water.get_shader_parameter("wind_cache") != null
	):
		printerr("The material retained the wind texture after map exit.")
		quit(1)
		return
	cache.free()
	reference.queue_free()
	await process_frame
	print("TEST PASSED")
	quit()
