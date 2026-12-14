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
