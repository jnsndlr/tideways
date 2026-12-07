class_name FerryOrderPreview
extends Node3D
## The selection ring, slip hover, ghost hull and dashed manual-order path.
## Both the HUD command and the hover preview use the same screen-space target queries.

var _camera: Camera3D
var _terminals: Dictionary
var _nav: NavGrid
var _select_ring: MeshInstance3D
var _hover_ring: MeshInstance3D
var _ghost: Node3D  # see-through copy of the selected ferry where an order would put her
var _ghost_of: Ferry
var _path_line: MeshInstance3D  # dotted line from her to the ghost
var _path_pts := PackedVector2Array()  # last planned way there (nav grid), reused between plans
var _path_key := Vector2i(1 << 30, 0)
var _path_from := Vector3.INF
var _path_of: Ferry
var _path_at := -100000


func _init(camera: Camera3D, terminals: Dictionary, nav: NavGrid) -> void:
	_camera = camera
	_terminals = terminals
	_nav = nav


## Where the pointer meets the sea (y = 0); INF if it points above the horizon.
func water_point(screen_pos: Vector2) -> Vector3:
	var o := _camera.project_ray_origin(screen_pos)
	var d := _camera.project_ray_normal(screen_pos)
	if absf(d.y) < 1e-4 or (o.y / -d.y) < 0.0:
		return Vector3.INF
	return o + d * (o.y / -d.y)


## The slip of a built terminal under the pointer, as [terminal, slip index], or [].
## Picks along each slip's whole length (berth out past the dolphins), not just the shore.
func dock_under(screen_pos: Vector2) -> Array:
	var best: Array = []
	var best_d := 60.0
	for term: Terminal in _terminals.values():
		var xf := term.global_transform
		for i in term.town.slips.size():
			if term.town.slips[i].building:
				continue
			for z in [0.0, 25.0, 50.0, 75.0, -25.0, -50.0, -75.0]:
				var c: Vector3 = xf * Vector3(term.town.slip_offset(i), 0.0, z)
				if _camera.is_position_behind(c):
					continue
				var d := _camera.unproject_position(c).distance_to(screen_pos)
				if d < best_d:
					best_d = d
					best = [term, i]
	return best


func _ring(color: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = 0.92
	t.outer_radius = 1.0
	t.rings = 64
	t.ring_segments = 6
	m.mesh = t
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# Depth-tested so hulls, dolphins and piers hide it; drawn after the water so the sea never does.
	mat.render_priority = 10
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.visible = false
	m.top_level = true
	add_child(m)
	return m


## Selection ring under the selected ferry; hover ring on the slip a right-click would send her to.
func refresh(f: Ferry) -> void:
	if _select_ring == null:
		_select_ring = _ring(Color(0.45, 1.0, 0.55, 0.9))
		_hover_ring = _ring(Color(1.0, 0.85, 0.3, 0.95))
	var on := f != null and is_instance_valid(f)
	_select_ring.visible = on
	_hover_ring.visible = false
	if _ghost and (not on or _ghost_of != f):
		_ghost.queue_free()
		_ghost = null
	if _ghost:
		_ghost.visible = false
	if _path_line:
		_path_line.visible = false
	if not on:
		return
	var r := f.fc.half_length + 6.0
	_select_ring.global_transform = Transform3D(
		Basis().scaled(Vector3(r, 2.0, r)), Vector3(f.global_position.x, 0.4, f.global_position.z)
	)
	if get_viewport().gui_get_hovered_control() != null:
		return
	var mouse := get_viewport().get_mouse_position()
	var pick := dock_under(mouse)
	var c: Vector3
	var yaw: Basis
	if not pick.is_empty():
		# Where she'd lie on that slip: on its axis, hull centre in from the route's end.
		var term: Terminal = pick[0]
		var txf := term.global_transform
		c = txf * Vector3(term.town.slip_offset(pick[1]), 0.0, Layout.DOCK_U - f.dock_inset())
		yaw = Basis(Vector3.UP, txf.basis.get_euler().y)
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
	else:
		# Open water: she sails straight there, so she'd lie along the line from here.
		c = water_point(mouse)
		if not c.is_finite():
			return
		var d := c - f.global_position
		yaw = (
			Basis(Vector3.UP, atan2(d.x, d.z))
			if Vector2(d.x, d.z).length() > 1.0
			else f.global_basis
		)
	var hr := f.fc.half_length + 6.0
	_hover_ring.global_transform = Transform3D(
		Basis().scaled(Vector3(hr, 2.0, hr)), Vector3(c.x, 0.4, c.z)
	)
	_hover_ring.visible = true
	if _ghost == null:
		_ghost = _make_ghost(f)
		_ghost_of = f
	_ghost.global_transform = Transform3D(yaw.orthonormalized(), Vector3(c.x, 0.0, c.z))
	_ghost.visible = true
	_draw_order_path(f, c)


## A dotted yellow line on the water from the ferry to where the order would put
## her, bowed gently: it leaves along her heading, the way she'd actually turn.
func _draw_order_path(f: Ferry, to: Vector3) -> void:
	if _path_line == null:
		_path_line = MeshInstance3D.new()
		_path_line.mesh = ImmediateMesh.new()
		_path_line.top_level = true
		_path_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1.0, 0.85, 0.3, 0.8)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.render_priority = 10
		_path_line.material_override = mat
		add_child(_path_line)
	var im := _path_line.mesh as ImmediateMesh
	im.clear_surfaces()
	var a := Vector3(f.global_position.x, 0.0, f.global_position.z)
	var b := Vector3(to.x, 0.0, to.z)
	var span := a.distance_to(b)
	if span < 2.0 * (f.fc.half_length + 6.0) + 15.0:  # too close for any dash to show
		_path_line.visible = false
		return
	# Her real way there round the land, re-planned only when the pointer moves to
	# another nav cell or she has come a fair way, and at most a couple of times a
	# second; in between the last plan is reused with its ends pinned to her and to b.
	var key := Vector2i((b / NavGrid.CELL).round().x, (b / NavGrid.CELL).round().z)
	var now := Time.get_ticks_msec()
	var stale := key != _path_key or a.distance_to(_path_from) > 60.0 or _path_of != f
	if stale and now - _path_at >= 450:
		_path_key = key
		_path_from = a
		_path_of = f
		_path_at = now
		var found := _nav.find_path(Vector2(a.x, a.z), Vector2(b.x, b.z), true)
		_path_pts = NavGrid.smooth(found, 2) if found.size() >= 2 else PackedVector2Array()
	var pts := PackedVector3Array([Vector3(a.x, 0.45, a.z)])
	if _path_pts.size() > 2 and _path_of == f:
		for i in range(1, _path_pts.size() - 1):
			pts.append(Vector3(_path_pts[i].x, 0.45, _path_pts[i].y))
	pts.append(Vector3(b.x, 0.45, b.z))
	_dash_along(im, pts, f.fc.half_length + 6.0)
	_path_line.visible = true


## Even dashes along polyline `pts`, measured back from its far end so they stay put
## on the water as the near end moves; `clear` metres left bare at each end.
func _dash_along(im: ImmediateMesh, pts: PackedVector3Array, clear: float) -> void:
	var cum := PackedFloat32Array([0.0])
	for i in range(1, pts.size()):
		cum.append(cum[i - 1] + pts[i - 1].distance_to(pts[i]))
	var total := cum[cum.size() - 1]
	var dash := 9.0
	var gap := 7.0
	var w := 1.1
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var e := total - clear
	var any := false
	while e - dash > clear:
		var s := e - dash
		# The dash as a short strip through every corner it spans.
		var strip := PackedVector3Array([_at(pts, cum, s)])
		for i in pts.size():
			if cum[i] > s and cum[i] < e:
				strip.append(pts[i])
		strip.append(_at(pts, cum, e))
		for j in strip.size() - 1:
			var p0 := strip[j]
			var p1 := strip[j + 1]
			if p0.distance_squared_to(p1) < 1e-4:
				continue
			var side := (p1 - p0).cross(Vector3.UP).normalized() * w * 0.5
			im.surface_add_vertex(p0 - side)
			im.surface_add_vertex(p0 + side)
			im.surface_add_vertex(p1 + side)
			im.surface_add_vertex(p0 - side)
			im.surface_add_vertex(p1 + side)
			im.surface_add_vertex(p1 - side)
			any = true
		e -= dash + gap
	if not any:  # an empty surface is an error; one degenerate triangle is not
		for k in 3:
			im.surface_add_vertex(pts[0])
	im.surface_end()


static func _at(pts: PackedVector3Array, cum: PackedFloat32Array, d: float) -> Vector3:
	for i in range(1, pts.size()):
		if cum[i] >= d:
			var seg := cum[i] - cum[i - 1]
			return pts[i - 1].lerp(pts[i], (d - cum[i - 1]) / seg if seg > 0.0 else 0.0)
	return pts[pts.size() - 1]


## A see-through copy of the ferry's hull and cabins (her own meshes, not the cars
## aboard), to show where an order would put her.
func _make_ghost(f: Ferry) -> Node3D:
	var g := Node3D.new()
	g.top_level = true
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.9, 0.45, 0.2)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.render_priority = 10
	var inv := f.global_transform.affine_inverse()
	var stack: Array[Node] = [f]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Vehicle:
			continue
		if n is MeshInstance3D and n.visible and n.mesh:
			var m := MeshInstance3D.new()
			m.mesh = n.mesh
			m.material_override = mat
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			m.transform = inv * (n as MeshInstance3D).global_transform
			g.add_child(m)
		stack.append_array(n.get_children())
	add_child(g)
	return g
