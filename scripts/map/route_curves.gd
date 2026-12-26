class_name RouteCurves
extends RefCounted
## The curves routes are drawn with: straights and turns joined between two docks, and
## the few points each is saved as.


## Its own points (not the baked ones), thinned to within 10 cm and rounded to
## 1 cm so the saved routes stay small; the curve is rebuilt from them either
## way, so a planned and a loaded route are the same. Empty for no curve.
static func points_of(c: Curve3D) -> Array:
	var flat: Array = []
	if c != null:
		var pts := PackedVector2Array()
		for i in c.point_count:
			var p := c.get_point_position(i)
			pts.append(Vector2(p.x, p.z))
		for p in _thin(pts, 0.1):
			flat.append(snappedf(p.x, 0.01))
			flat.append(snappedf(p.y, 0.01))
	return flat


## `pts` with the points dropped that lie within `tolerance` of the line through
## their neighbours (Ramer–Douglas–Peucker). The ends are kept.
static func _thin(pts: PackedVector2Array, tolerance: float) -> PackedVector2Array:
	if pts.size() < 3:
		return pts
	var keep := PackedByteArray()
	keep.resize(pts.size())
	keep[0] = 1
	keep[pts.size() - 1] = 1
	var stack: Array[Vector2i] = [Vector2i(0, pts.size() - 1)]
	while not stack.is_empty():
		var span: Vector2i = stack.pop_back()
		var worst := -1
		var worst_d := tolerance
		for i in range(span.x + 1, span.y):
			var d := pts[i].distance_to(
				Geometry2D.get_closest_point_to_segment(pts[i], pts[span.x], pts[span.y])
			)
			if d > worst_d:
				worst_d = d
				worst = i
		if worst >= 0:
			keep[worst] = 1
			stack.append(Vector2i(span.x, worst))
			stack.append(Vector2i(worst, span.y))
	var out := PackedVector2Array()
	for i in pts.size():
		if keep[i]:
			out.append(pts[i])
	return out


## The curve `flat` was saved from (points_of), or null if it was none.
static func from_points(flat: Array) -> Curve3D:
	if flat.is_empty():
		return null
	var c := Curve3D.new()
	c.bake_interval = 3.0
	for i in range(0, flat.size(), 2):
		c.add_point(Vector3(flat[i], 0.0, flat[i + 1]))
	return c


static func _left(v: Vector2) -> Vector2:
	return Vector2(-v.y, v.x)


## The four turn–straight–turn paths from pose (p0, h0) to (p1, h1) at the given
## turn radius, as [length, PackedVector2Array of points every ~6 m].
static func turn_paths(p0: Vector2, h0: Vector2, p1: Vector2, h1: Vector2, radius: float) -> Array:
	var out := []
	for s0: float in [1.0, -1.0]:
		for s1: float in [1.0, -1.0]:
			# A point turning with sign s about centre c has position c - s·R·left(h).
			var c0 := p0 + _left(h0) * s0 * radius
			var c1 := p1 + _left(h1) * s1 * radius
			var d := c1 - c0
			var k := (s1 - s0) * radius
			var dl2 := d.length_squared() - k * k
			if dl2 < 1e-4:
				continue
			var straight := sqrt(dl2)
			var t := d.rotated(-atan2(k, straight)).normalized()
			var a0 := fposmod(s0 * (t.angle() - h0.angle()), TAU)
			var a1 := fposmod(s1 * (h1.angle() - t.angle()), TAU)
			var pts := PackedVector2Array()
			_arc(pts, c0, h0, s0, radius, a0)
			var q0 := c0 - _left(t) * s0 * radius
			var q1 := c1 - _left(t) * s1 * radius
			var steps := maxi(1, ceili(straight / 6.0))
			for i in steps:
				pts.append(q0.lerp(q1, float(i) / steps))
			_arc(pts, c1, t, s1, radius, a1)
			pts.append(p1)
			out.append([radius * (a0 + a1) + straight, pts])
	return out


static func _arc(
	pts: PackedVector2Array, c: Vector2, h: Vector2, sgn: float, radius: float, angle: float
) -> void:
	var steps := ceili(radius * angle / 6.0)
	for i in steps:
		var hh := h.rotated(sgn * angle * i / steps)
		pts.append(c - _left(hh) * sgn * radius)


## Straight out of `pa` for `run_in`, along `mid`, and straight into `pb` for
## `run_out` (the same as `run_in` if not given).
static func join(
	pa: Vector3, mid: PackedVector2Array, pb: Vector3, run_in: float, run_out := -1.0
) -> Curve3D:
	var c := Curve3D.new()
	c.bake_interval = 3.0
	var a2 := Vector2(pa.x, pa.z)
	var b2 := Vector2(pb.x, pb.z)
	var steps := ceili(run_in / 6.0)
	for i in steps:
		var q := a2.lerp(mid[0], float(i) / steps)
		c.add_point(Vector3(q.x, 0.0, q.y))
	for q in mid:
		c.add_point(Vector3(q.x, 0.0, q.y))
	steps = ceili((run_in if run_out < 0.0 else run_out) / 6.0)
	for i in range(1, steps + 1):
		var q := mid[mid.size() - 1].lerp(b2, float(i) / steps)
		c.add_point(Vector3(q.x, 0.0, q.y))
	return c
