class_name StreetJunctionPlan
extends RefCounted
## Streets closer than a road width share the ferry square's pavement.
## Keep source indices for lot growth, traffic routes and street visibility.


static func for_town(town: MapData.Town) -> StreetPlan:
	var plan := town.street_plan
	if plan == null or plan.edges.size() != town.road_lanes.size():
		return null
	return joined(plan, town.road_main_a[-1])


static func joined(plan: StreetPlan, center: Vector3) -> StreetPlan:
	var nearby: Array[int] = []
	var square := -1
	for i in plan.nodes.size():
		if plan.nodes[i].is_equal_approx(center):
			square = i
		if plan.nodes[i].distance_to(center) < RoadGeometry.HALF_WIDTH * 2.0:
			nearby.append(i)
	if square < 0 or nearby.size() < 2:
		return plan
	var result := StreetPlan.new()
	result.truck_corner = plan.truck_corner
	result.nodes = plan.nodes
	result.node_zone = plan.node_zone
	result.edges = plan.edges.duplicate()
	# The connector from the square is the parent for street growth, so
	# it is always at least as developed as a duplicate grid arm.
	var arms: Array[int] = []
	for edge in plan.edges:
		if edge.a == square or edge.b == square:
			arms.append(edge.b if edge.a == square else edge.a)
	for i in plan.edges.size():
		var edge := plan.edges[i]
		var a: int = edge.a
		var b: int = edge.b
		if a not in nearby and b not in nearby:
			continue
		var arm := b if a in nearby else a
		var copy := edge.duplicate()
		if arm in nearby or (arm >= 0 and arm in arms and square not in [a, b]):
			copy.pts = PackedVector3Array()
		elif square not in [a, b]:
			var start := a in nearby
			copy.a = square if start else a
			copy.b = b if start else square
			copy.pts = _join(edge.pts, start, center)
			arms.append(arm)
		result.edges[i] = copy
	return result


static func _join(line: PackedVector3Array, start: bool, center: Vector3) -> PackedVector3Array:
	var points := line.duplicate()
	var origin := line[0] if start else line[-1]
	var reach := minf(RoadGeometry.length_of(line), RoadGeometry.HALF_WIDTH * 6.0)
	for i in line.size():
		var weight := 1.0 - smoothstep(0.0, reach, origin.distance_to(line[i]))
		points[i] += (center - origin) * weight
	RoadGrading.limit_pinned_slope(points, MapGenerator.ROAD_GRADE_STEEP)
	return points


## Rendering must never change the paths used by dispatch or saved journeys.
static func visible_plan(town: MapData.Town) -> StreetPlan:
	var source := for_town(town)
	if source == null or not town.plaza or not town.plaza.trial_approach:
		return source
	var result := StreetPlan.new()
	result.truck_corner = source.truck_corner
	result.nodes = source.nodes
	result.node_zone = source.node_zone
	result.edges = source.edges.duplicate()
	var square := town.road_main_a[-1]
	var corner := source.truck_corner
	for i in source.edges.size():
		var edge := source.edges[i]
		var line: PackedVector3Array = edge.pts
		if line.size() < 2:
			continue
		if edge.b >= 0 and (line[0].is_equal_approx(square) or line[-1].is_equal_approx(square)):
			var from_end := line[-1].is_equal_approx(square)
			line = line.duplicate()
			if from_end:
				line.reverse()
			_grade_feeder(line, corner != null)
			if from_end:
				line.reverse()
		elif corner and corner.node in [edge.a, edge.b]:
			line = line.duplicate()
			_grade_arm(line, corner.center, edge.b == corner.node)
		else:
			continue
		result.edges[i] = edge.duplicate()
		result.edges[i].pts = line
	return result


## Leave a level landing at the square. A long bypass needs more of the
## available climb at the far junction to avoid a step through the booths.
static func _grade_feeder(line: PackedVector3Array, bypass: bool) -> void:
	var run := RoadGeometry.length_of(line)
	if run < .01:
		return
	var h0 := line[0].y
	var h1 := line[-1].y
	var shelf := clampf((run - absf(h1 - h0) / .13) * .5, 0., 16.)
	var d := 0.
	for i in range(1, line.size() - 1):
		var delta := line[i] - line[i - 1]
		d += Vector2(delta.x, delta.z).length()
		var weight: float
		if bypass and run > 22.:
			weight = clampf(_ease(d - 13., 4.) / (run - 22.), 0., 1.)
		else:
			var offset := minf(d, run - d) - shelf
			weight = _ease(offset, minf(shelf, run * .24)) / maxf(.01, run - 2. * shelf)
			if d > run * .5:
				weight = 1. - weight
		line[i].y = lerpf(h0, h1, weight)
	RoadGrading.limit_pinned_slope(line, MapGenerator.ROAD_GRADE_STEEP * .97)


static func _ease(offset: float, blend: float) -> float:
	if absf(offset) >= blend:
		return maxf(0., offset)
	return (offset + blend) * (offset + blend) / (4. * blend)


## Grade outwards from the shared junction even when a street is stored
## backwards. The final slope limiter also respects the far pinned end.
static func _grade_arm(line: PackedVector3Array, center: Vector3, from_end: bool) -> void:
	if from_end:
		line.reverse()
	for j in range(1, line.size() - 1):
		var point := line[j]
		var dist := Vector2(point.x - center.x, point.z - center.z).length()
		var target := lerpf(center.y, point.y, smoothstep(11., 28., dist))
		var last := line[j - 1]
		var dy := (
			Vector2(last.x - point.x, last.z - point.z).length() * MapGenerator.ROAD_GRADE_STEEP
		)
		line[j].y = clampf(target, last.y - dy, last.y + dy)
	RoadGrading.limit_pinned_slope(line, MapGenerator.ROAD_GRADE_STEEP)
	if from_end:
		line.reverse()
