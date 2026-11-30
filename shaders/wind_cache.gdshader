shader_type canvas_item;
render_mode unshaded, blend_disabled;
#include "wind_noise.gdshaderinc"

uniform float extent;
uniform float tile_size;

void fragment() {
	vec2 uv = vec2(fract(UV.x * 2.0), UV.y);
	vec2 mp = (((uv * tile_size - 1.0) / (tile_size - 2.0)) * 2.0 - 1.0) * extent;
	vec4 data;
	if (UV.x < 0.5) {
		data = vec4(wave_warp(mp), wave_patch(mp, 0), wave_patch(mp, 1));
	} else {
		data = vec4(wave_patch(mp, 2), wave_patch(mp, 3), wave_patch(mp, 4), wave_patch(mp, 5));
	}
	COLOR = data * 0.2 + 0.5;
}
