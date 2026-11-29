shader_type spatial;
render_mode cull_back;

// Shop signs (ShopDressing): one quad, one atlas of every sign; INSTANCE_CUSTOM.r is
// the sign's cell in the atlas.
uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 grid = vec2(4.0, 10.0);

void vertex() {
	float cell = INSTANCE_CUSTOM.r;
	vec2 at = vec2(mod(cell, grid.x), floor(cell / grid.x));
	UV = (at + UV) / grid;
}

void fragment() {
	vec4 c = texture(atlas, UV);
	ALBEDO = c.rgb;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = 0.9;
}
