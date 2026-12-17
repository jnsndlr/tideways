extends RefCounted
## Plan-space description of the inside of a right turn from a terminal feeder.
const REACH := 15.0
const WIDTH := 7.6
var center: Vector3
var node: int
var feeder: int
var exit_edge: int
var outward: Vector3
var inbound: Vector3


static func at_node(edges: Array[Dictionary], node: int, point: Vector3, square: int):
	var source := -1
	for index in edges.size():
		if (
			(edges[index].b == node and edges[index].a == square)
			or (edges[index].a == node and edges[index].b == square)
		):
			source = index
			break
	if source < 0:
		return null
	var back := RoadGeometry.heading(edges[source].pts, edges[source].b == node)
	var best := -1
	var dot := -INF
	for i in edges.size():
		if i == source:
			continue
		var edge := edges[i]
		if node not in [edge.a, edge.b]:
			continue
		var heading := RoadGeometry.heading(edge.pts, edge.b == node)
		var score := heading.dot((-back).cross(Vector3.UP))
		if score > .7 and score > dot:
			dot = score
			best = i
	if best < 0:
		return null
	var corner = new()
	corner.node = node
	corner.center = point
	corner.feeder = source
	corner.exit_edge = best
	corner.outward = RoadGeometry.heading(edges[best].pts, edges[best].b == node)
	corner.inbound = back
	return corner


func setback(index: int, point: Vector2) -> float:
	if index != feeder and index != exit_edge:
		return 0.
	var dist := point.distance_to(Vector2(center.x, center.z))
	if dist < 42.:
		return 7. * (1. - smoothstep(19., 42., dist))
	return 4. * smoothstep(42., 62., dist) if index == exit_edge else 0.


func reach_at(index: int, origin: Vector3) -> float:
	if origin.is_equal_approx(center) and index in [feeder, exit_edge]:
		return REACH
	return 0.


func shoulder(distance: float) -> float:
	return WIDTH * (1. - smoothstep(REACH, 43., distance))


func rounded_edge(a: Vector3, heading: Vector3, b: Vector3, approach: Vector3, t: float) -> Vector3:
	var start := a + heading.cross(Vector3.UP) * WIDTH
	var p := start.bezier_interpolate(start - heading * 5., b - approach * 5., b, t)
	p.y = lerpf(a.y, b.y, t)
	return p


## The road strip's positive side flips when its stations run into the junction.
func shoulder_side(points: PackedVector3Array) -> int:
	if points.size() < 2:
		return 0
	for reverse in [false, true]:
		var end := points[-1] if reverse else points[0]
		if end.is_equal_approx(center) and RoadGeometry.heading(points, reverse).dot(outward) > .98:
			return -1 if reverse else 1
	return 0
