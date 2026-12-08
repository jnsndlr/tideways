class_name HudMinimap
extends PanelContainer
## A one-shot regional chart with live camera, vessel, terminal and wildlife overlays.

signal location_chosen(point: Vector3)

var half_size: float
var sim: Simulation
var rig: CameraRig
var selected_town: MapData.Town
var selected_vessel: Vessel
var selected_ferry: Ferry
var _chart_viewport := SubViewport.new()
var _texture: TextureRect
var _footprint: Control
var _markers: Control
var _marker_refresh := 0.0


func setup(chart: MapData, simulation: Simulation, camera_rig: CameraRig, env: Environment) -> void:
	half_size = chart.half_size
	sim = simulation
	rig = camera_rig
	_chart_viewport.size = Vector2i(440, 440)
	_chart_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_chart_viewport)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = half_size * 2.0
	cam.near = 3.0
	cam.far = 3000.0
	cam.position = Vector3(0, 1200, 0)
	cam.rotation_degrees = Vector3(-90, 0, 0)
	cam.cull_mask = 1  # skip the visible cloud layer
	var mini_env := env.duplicate() as Environment
	mini_env.fog_enabled = false
	mini_env.ssao_enabled = false
	mini_env.volumetric_fog_enabled = false
	# Rendered once, so give it flat daylight regardless of the time of day it starts at.
	mini_env.ambient_light_color = Color(0.85, 0.9, 1.0)
	mini_env.ambient_light_energy = 1.0
	mini_env.tonemap_exposure = 1.0
	cam.environment = mini_env
	_chart_viewport.add_child(cam)

	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = -242
	offset_top = -242
	offset_right = -20
	offset_bottom = -20
	name = "Minimap"
	_texture = TextureRect.new()
	_texture.name = "MinimapMap"
	_texture.texture = _chart_viewport.get_texture()
	_texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_texture.stretch_mode = TextureRect.STRETCH_SCALE
	_texture.custom_minimum_size = Vector2(210, 210)
	_texture.mouse_filter = Control.MOUSE_FILTER_STOP
	_texture.gui_input.connect(_on_map_input)
	add_child(_texture)
	_footprint = Control.new()
	_footprint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_footprint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_footprint.draw.connect(_draw_map)
	_texture.add_child(_footprint)
	_markers = Control.new()
	_markers.set_anchors_preset(Control.PRESET_FULL_RECT)
	_markers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_markers.draw.connect(_draw_markers)
	_footprint.add_child(_markers)


func refresh(ferry: Ferry, vessel: Vessel, town: MapData.Town, real_dt: float) -> void:
	selected_ferry = ferry
	selected_vessel = vessel
	selected_town = town
	_footprint.queue_redraw()
	_marker_refresh -= real_dt
	if _marker_refresh <= 0.0:
		_marker_refresh = 0.1
		_markers.queue_redraw()


## Used by the screenshot tool after it changes the time of day.
func redraw_chart() -> void:
	_chart_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func chart_image() -> Image:
	return _chart_viewport.get_texture().get_image()


func _to_minimap(p: Vector3) -> Vector2:
	var hs := half_size
	var sz := _footprint.size
	return Vector2((p.x + hs) / (2.0 * hs) * sz.x, (p.z + hs) / (2.0 * hs) * sz.y)


func _draw_map() -> void:
	var o := _footprint
	var vr := get_viewport().get_visible_rect().size
	var pts := PackedVector2Array()
	for c: Vector2 in [Vector2.ZERO, Vector2(vr.x, 0), vr, Vector2(0, vr.y)]:
		var g: Variant = rig.ground_at(c)
		if g == null:
			pts.clear()
			break
		pts.append(_to_minimap(g).clamp(Vector2.ZERO, o.size))
	if pts.size() == 4:
		pts.append(pts[0])
		o.draw_polyline(pts, Color(1, 1, 1, 0.9), 1.5)
	o.draw_circle(_to_minimap(rig.position), 2.5, Color(1, 1, 1, 0.9))


func _draw_markers() -> void:
	var o := _markers
	for v in sim.marine.vessels:
		if v is Ferry:
			continue
		# Small craft lying at a berth or at anchor are left off.
		var small := v.spec != null and v.spec.half_length < 10.5
		if small and not v.wants_to_move() and v != selected_vessel:
			continue
		var at := _to_minimap(v.global_position)
		# Ships entering or leaving the map sail beyond its edge.
		if not Rect2(Vector2.ZERO, o.size).has_point(at):
			continue
		var vc := (
			HudStyle.ACCENT
			if v == selected_vessel
			else (Color(0.85, 0.9, 0.95, 0.8) if small else Color(0.95, 0.6, 0.35))
		)
		var r := 1.5 if small else (2.2 if v.spec and v.spec.half_length < 36.0 else 3.0)
		o.draw_circle(at, r, vc)
	for f in sim.ferries:
		var col := HudStyle.ACCENT if f == selected_ferry else Color(1, 1, 1)
		o.draw_circle(_to_minimap(f.global_position), 3.5, Color(0, 0, 0, 0.5))
		o.draw_circle(_to_minimap(f.global_position), 2.5, col)
	for v in sim.wildlife.active_visits():
		var at := _to_minimap(v.pos)
		o.draw_circle(at, 4.0, Color(0.05, 0.06, 0.07, 0.9))
		o.draw_arc(at, 5.5, 0, TAU, 16, HudStyle.WILD, 1.5)
	if selected_town:
		o.draw_arc(_to_minimap(selected_town.town_center), 9.0, 0, TAU, 24, HudStyle.ACCENT, 1.5)


func _on_map_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var p: Vector2 = event.position / _texture.size
		var hs := half_size
		location_chosen.emit(Vector3(p.x * 2.0 * hs - hs, 0, p.y * 2.0 * hs - hs))
