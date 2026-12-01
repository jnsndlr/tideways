vec2 grad(vec2 i) {
	vec3 p3 = fract(vec3(i.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	vec2 g = fract((p3.xx + p3.yz) * p3.zy) * 2.0 - 1.0;
	return g * inversesqrt(max(dot(g, g), 1e-4));
}

// Gradient noise, about -1..1.
float gnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float n0 = dot(grad(i), f);
	float n1 = dot(grad(i + vec2(1.0, 0.0)), f - vec2(1.0, 0.0));
	float n2 = dot(grad(i + vec2(0.0, 1.0)), f - vec2(0.0, 1.0));
	float n3 = dot(grad(i + vec2(1.0, 1.0)), f - vec2(1.0, 1.0));
	return mix(mix(n0, n1, u.x), mix(n2, n3, u.x), u.y) * 1.5;
}

// Spatial variation shared by the water shader and its one-shot cache.
vec2 wave_warp(vec2 mp) {
	return vec2(gnoise(mp + vec2(17.1, 3.4)), gnoise(mp * 1.3 + vec2(-8.2, 21.7)))
			+ 0.5 * vec2(gnoise(mp * 2.7 + 40.0), gnoise(mp * 2.7 - 40.0));
}

float wave_patch(vec2 mp, int octave) {
	float i = float(octave);
	return gnoise(mp * (1.6 + 0.4 * i) + i * 13.7);
}
