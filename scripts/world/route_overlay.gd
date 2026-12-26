class_name RouteOverlay
extends RefCounted
## The faint dashes on the water along the lines the ferries sail.


static func _dash(mb: MeshBuilder, line: MapData.Line, col: Color) -> void:
	var s := 42.0
	while s < line.length - 48.0:
		var a := line.curve.sample_baked(s)
		var b := line.curve.sample_baked(s + 7.2)
		var lat := (b - a).normalized().cross(Vector3.UP) * 0.75
		# High enough to clear the swell so waves don't swallow dashes.
		a.y = 2.4
		b.y = 2.4
		mb.quad(a - lat, a + lat, b + lat, b - lat, col, Vector3.UP)
		s += 16.5


static func mesh(map: MapData) -> Mesh:
	var mb := MeshBuilder.new()
	var col := Color(0.92, 0.96, 1.0, 0.1)
	for r in map.routes:
		if r.in_service:
			for key in [r.key] if r.sailed.is_empty() else r.sailed:
				_dash(mb, r.line_by_key(key), col)
	# Water is also transparent and both meshes sit centred on the origin, so depth
	# sorting between them flips with the camera. Force the overlay to draw after it.
	var mat := Models.unshaded_material()
	mat.render_priority = 5
	return mb.commit(mat)
