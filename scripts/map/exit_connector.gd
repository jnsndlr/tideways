extends RefCounted
## One-way exit from a terminal approach to the far arm of a hairpin.
## Keep the original route index and destination, including store drives.
const STEPS := 20
const LEAD := 9.6
const MERGE_DISTANCE := 41.
var line := PackedVector3Array()
var approach := Vector3.ZERO
var direction: Vector3
var apex: Vector3
var merge: Vector3


static func plan(town: MapData.Town, routes: Array[PackedVector3Array]) -> RefCounted:
	var streets := town.street_plan
	if not streets or town.road_main_a.size() < 2:
		return null
	var square := town.road_main_a[-1]
	var start := streets.nodes.find(square)
	for link in streets.edges:
		if link.a != start or link.b < 0:
			continue
		var back := RoadGeometry.heading(link.pts, true)
		for arm in streets.edges:
			if arm.a != link.b or arm.b < 0 or arm.b == start:
				continue
			if back.dot(RoadGeometry.heading(arm.pts, false)) < .90:
				continue
			for street in streets.edges:
				if street.a != arm.b or street.b < 0:
					continue
				if RoadGeometry.heading(street.pts, false).dot(back) < .97:
					continue
				var trial = new()
				trial.apex = streets.nodes[link.b]
				trial.merge = RoadGeometry.point_along(street.pts, false, MERGE_DISTANCE)
				for original in routes:
					var route := original.duplicate()
					var index: int = trial._join_index(route)
					if index > 0:
						var begin := route[1].move_toward(route[0], LEAD)
						trial.direction = (route[index + 1] - route[index]).normalized()
						if route.size() > original.size():
							trial.approach = (begin - route[0]).normalized()
						trial.line = _curve(begin, route[index], route[index + 1])
						return trial
	return null


func _join_index(route: PackedVector3Array) -> int:
	var passed := false
	for i in range(2, route.size() - 1):
		if route[i].distance_to(apex) < 16.:
			passed = true
		if not passed:
			continue
		if route[i].distance_to(merge) <= 4.:
			return i
		# Simplification can remove the waypoint beside the merge. Split the
		# segment at the lane centre, keeping the original destination.
		if route[i + 1].distance_to(merge) <= 4.:
			continue
		var projected := Geometry3D.get_closest_point_to_segment(merge, route[i], route[i + 1])
		if (
			i + 1 < route.size() - 1
			and projected.distance_to(merge) <= 4.
			and projected.distance_to(route[i + 1]) > 4.
		):
			route.insert(i + 1, projected)
			return i + 1
	return -1


func redirect(route: PackedVector3Array) -> PackedVector3Array:
	var candidate := route.duplicate()
	var index := _join_index(candidate)
	if index < 0 or not line[-1].is_equal_approx(candidate[index]):
		return route
	var result := PackedVector3Array([route[0]])
	result.append_array(line)
	result.append_array(candidate.slice(index + 1))
	return result


static func _curve(start: Vector3, end: Vector3, following: Vector3) -> PackedVector3Array:
	var direction := (following - end).normalized()
	var across := Vector3(end.x - start.x, 0, end.z - start.z).normalized()
	var control := start + across * 17. + across.cross(Vector3.UP).normalized() * -11.
	var path := PackedVector3Array()
	for i in STEPS + 1:
		path.append(start.bezier_interpolate(control, end - direction * 13., end, float(i) / STEPS))
	var length := RoadGeometry.length_of(path) - 17.5
	var ease := 5.0
	var distance := 0.
	for i in range(1, STEPS):
		var d := path[i] - path[i - 1]
		distance += Vector2(d.x, d.z).length()
		var s := clampf(distance - 7., 0., length)
		var rise := s - ease * .5
		if s < ease:
			rise = s * s / (2. * ease)
		elif s > length - ease:
			rise = length - ease - (length - s) * (length - s) / (2. * ease)
		path[i].y = lerpf(start.y, end.y, rise / (length - ease))
	return path


func overlaps(quad: PackedVector2Array) -> bool:
	for p in line:
		var v := Vector2(p.x, p.z)
		if Geometry2D.is_point_in_polygon(v, quad):
			return true
		for i in quad.size():
			if Geometry2D.get_closest_point_to_segment(v, quad[i - 1], quad[i]).distance_to(v) < 8.:
				return true
	return false
