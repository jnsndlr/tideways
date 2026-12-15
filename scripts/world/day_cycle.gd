class_name DayCycle
extends Node
## Time-of-day lighting: moves the sun (or moon) across the sky and blends sky, fog,
## ambient, haze, glow and exposure between night, twilight, sunset, golden-hour and
## daytime palettes.
##
## Follows the simulation clock by default; set_hour() pins a fixed time instead and
## follow_clock() hands control back to the clock.

# The night lights switch on over LIGHTS_FADE hours from LIGHTS_ON, a few at a
# time, and are all off again by LIGHTS_OFF.
const LIGHTS_ON := 20.0
const LIGHTS_OFF := 6.5
const LIGHTS_FADE := 0.5
const MAX_ELEVATION := 62.0
const NOON_YAW := -35.0

# Palettes keyed by sun elevation in degrees. Night applies below the first key,
# day above the last; in between they blend. "haze" is volumetric fog density,
# "sun_glow" the size of the sun's halo in the sky (degrees).
const KEYS := [
	{
		"elev": -10.0,  # night (moonlight)
		"light": Color(0.52, 0.64, 1.0),
		"energy": 0.26,
		"top": Color(0.012, 0.025, 0.07),
		"horizon": Color(0.05, 0.08, 0.16),
		"ambient": Color(0.2, 0.26, 0.44),
		"ambient_energy": 0.45,
		"fog": Color(0.05, 0.08, 0.14),
		"exposure": 1.0,
		"haze": 0.00002,
		"glow": 0.35,
		"saturation": 1.0,
		"sun_glow": 20.0
	},
	{
		"elev": 0.0,  # twilight: sun just gone, sky still burning
		"light": Color(1.0, 0.36, 0.2),
		"energy": 0.0,
		"top": Color(0.12, 0.13, 0.34),
		"horizon": Color(1.0, 0.42, 0.26),
		"ambient": Color(0.4, 0.4, 0.66),
		"ambient_energy": 0.5,
		"fog": Color(0.7, 0.38, 0.4),
		"exposure": 1.05,
		"haze": 0.00004,
		"glow": 0.6,
		"saturation": 1.25,
		"sun_glow": 70.0
	},
	{
		"elev": 4.0,  # sunset: low, deep orange, long shadows
		"light": Color(1.0, 0.46, 0.2),
		"energy": 1.9,
		"top": Color(0.2, 0.24, 0.52),
		"horizon": Color(1.0, 0.5, 0.26),
		"ambient": Color(0.42, 0.5, 0.75),
		"ambient_energy": 0.55,
		"fog": Color(0.98, 0.56, 0.38),
		"exposure": 1.05,
		"haze": 0.000046667,
		"glow": 0.65,
		"saturation": 1.3,
		"sun_glow": 60.0
	},
	{
		"elev": 14.0,  # golden hour
		"light": Color(1.0, 0.7, 0.42),
		"energy": 1.7,
		"top": Color(0.3, 0.44, 0.72),
		"horizon": Color(0.98, 0.74, 0.54),
		"ambient": Color(0.42, 0.52, 0.86),
		"ambient_energy": 0.52,
		"fog": Color(0.92, 0.76, 0.64),
		"exposure": 1.0,
		"haze": 0.00003,
		"glow": 0.4,
		"saturation": 1.18,
		"sun_glow": 40.0
	},
	{
		"elev": 30.0,  # day
		"light": Color(1.0, 0.92, 0.8),
		"energy": 1.45,
		"top": Color(0.36, 0.56, 0.8),
		"horizon": Color(0.74, 0.83, 0.9),
		"ambient": Color(0.48, 0.62, 0.9),
		"ambient_energy": 0.52,
		"fog": Color(0.74, 0.82, 0.88),
		"exposure": 1.0,
		"haze": 0.000013333,
		"glow": 0.25,
		"saturation": 1.12,
		"sun_glow": 30.0
	},
]

var sim: Simulation
var sun: DirectionalLight3D
var shadow_grid := DirectionalShadowGrid.new()
var env: Environment
var sky_mat: ShaderMaterial
var water_mat: ShaderMaterial

## 0 by day .. 1 at night: lights come on from LIGHTS_ON and are off by LIGHTS_OFF.
var night := 0.0
var override_hour := -1.0
var _applied := -100.0
# The sun the sky draws. Moving a light the sky sees forces a radiance re-render,
# so this copy follows the throttled apply() while `sun` (lighting and shadows only)
# is turned every frame so shadows sweep smoothly instead of ticking.
var _sky_sun: DirectionalLight3D


func set_hour(h: float) -> void:
	override_hour = fposmod(h, 24.0)


func follow_clock() -> void:
	override_hour = -1.0


func is_following_clock() -> bool:
	return override_hour < 0.0


func hour() -> float:
	return sim.hour() if override_hour < 0.0 else override_hour


func _ready() -> void:
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	_sky_sun = DirectionalLight3D.new()
	_sky_sun.name = "SkySun"
	_sky_sun.sky_mode = DirectionalLight3D.SKY_MODE_SKY_ONLY
	_sky_sun.shadow_enabled = false
	# A session can close before deferred sibling attachment runs.
	add_child(_sky_sun)


func _process(_delta: float) -> void:
	var h := hour()
	# Re-applying the sky forces a radiance update, so skip sub-minute changes.
	if absf(h - _applied) > 0.02:
		apply(h)
	else:
		_place_sun(h)


static func _elevation(h: float) -> float:
	var day_t := (h - Daylight.SUNRISE) / (Daylight.SUNSET - Daylight.SUNRISE)
	if day_t <= 0.0 or day_t >= 1.0:
		# Sink below the horizon over ~1.5 h of dusk / dawn.
		var from_horizon := minf(
			fposmod(h - Daylight.SUNSET, 24.0), fposmod(Daylight.SUNRISE - h, 24.0)
		)
		return -12.0 * clampf(from_horizon / 1.5, 0.0, 1.0)
	return sin(day_t * PI) * MAX_ELEVATION


## Above the horizon the light is the sun sweeping east to west; below it, a moon
## riding high opposite. Energy is zero at the horizon so the swap never pops.
static func _sun_rotation(h: float) -> Vector3:
	var day_t := (h - Daylight.SUNRISE) / (Daylight.SUNSET - Daylight.SUNRISE)
	var elev := _elevation(h)
	if elev > 0.0:
		return Vector3(-maxf(elev, 9.0), NOON_YAW + (day_t - 0.5) * 190.0, 0.0)
	var night_t := fposmod(h - Daylight.SUNSET, 24.0) / (24.0 - Daylight.SUNSET + Daylight.SUNRISE)
	return Vector3(
		-(20.0 + sin(night_t * PI) * 35.0), NOON_YAW + 180.0 + (night_t - 0.5) * 120.0, 0.0
	)


func _place_sun(h: float) -> void:
	sun.rotation_degrees = _sun_rotation(h)
	RenderingServer.global_shader_parameter_set("sun_direction", sun.global_transform.basis.z)
	shadow_grid.apply(sun)


func apply(h: float) -> void:
	_applied = h
	var elev := _elevation(h)
	var p := _palette(elev)
	var lit_for := fposmod(h - LIGHTS_ON, 24.0)
	var left := fposmod(LIGHTS_OFF - LIGHTS_ON, 24.0) - lit_for
	night = smoothstep(0.0, LIGHTS_FADE, lit_for) * smoothstep(0.0, LIGHTS_FADE, left)
	RenderingServer.global_shader_parameter_set("night_lights", night)

	_place_sun(h)
	# Storm cloud swallows much of the sun.
	var dim := 1.0 - (sim.weather.storm * 0.4 if sim else 0.0)
	sun.light_color = p.light
	sun.light_energy = p.energy * dim
	sun.shadow_enabled = p.energy > 0.02
	if _sky_sun:
		_sky_sun.rotation_degrees = _sun_rotation(h)
		_sky_sun.light_color = p.light
		_sky_sun.light_energy = p.energy * dim

	sky_mat.set_shader_parameter("sky_top_color", p.top)
	sky_mat.set_shader_parameter("sky_horizon_color", p.horizon)
	sky_mat.set_shader_parameter("ground_horizon_color", p.horizon)
	sky_mat.set_shader_parameter(
		"ground_bottom_color", (p.top as Color).lerp(Color(0.05, 0.16, 0.24), 0.6)
	)
	env.ambient_light_color = p.ambient
	env.ambient_light_energy = p.ambient_energy * lerpf(1.0, dim, 0.5)
	env.fog_light_color = p.fog
	env.tonemap_exposure = p.exposure
	env.volumetric_fog_density = p.haze
	env.volumetric_fog_albedo = p.fog.lerp(Color.WHITE, 0.7)
	env.glow_intensity = p.glow
	env.adjustment_saturation = p.saturation
	sky_mat.set_shader_parameter("sun_angle_max", p.sun_glow)
	# For the hand-lit backdrop (mainland haze).
	var sl: Color = (p.light as Color).srgb_to_linear() * p.energy
	RenderingServer.global_shader_parameter_set("sun_light", Vector3(sl.r, sl.g, sl.b))
	var zc: Color = (p.top as Color).srgb_to_linear()
	RenderingServer.global_shader_parameter_set("sky_zenith", Vector3(zc.r, zc.g, zc.b))
	var hc: Color = (p.horizon as Color).srgb_to_linear()
	RenderingServer.global_shader_parameter_set("haze_sky", Vector3(hc.r, hc.g, hc.b))
	var fc: Color = (p.fog as Color).srgb_to_linear()
	RenderingServer.global_shader_parameter_set("haze_fog", Vector3(fc.r, fc.g, fc.b))
	if water_mat:
		water_mat.set_shader_parameter("daylight", clampf(elev / 20.0, 0.0, 1.0))
		water_mat.set_shader_parameter("sky_top_color", p.top)
		water_mat.set_shader_parameter("sky_horizon_color", p.horizon)


func _palette(elev: float) -> Dictionary:
	if elev <= KEYS[0].elev:
		return KEYS[0]
	for i in range(1, KEYS.size()):
		var b: Dictionary = KEYS[i]
		if elev <= b.elev:
			var a: Dictionary = KEYS[i - 1]
			var t := smoothstep(a.elev, b.elev, elev)
			var out := {}
			for k in a:
				out[k] = lerp(a[k], b[k], t)
			return out
	return KEYS[KEYS.size() - 1]
