extends RefCounted
## Measurements shared by the route planner and the road view. Edge numbers
## always refer to the source plan, including streets which have yet to open.
const LANE_OFFSET := 2.4
const BUMPER_ALLOWANCE := .8
const FREIGHT_SHOULDER := 3.5
const GRADE_BLEND := 16.0
const GRADE_BREAK := 5.0
var node: int
var feed_edge: int
var approaches: Array[int] = []
var neighbours: Array[int] = []
var reach := 0.0


func _init(plan: StreetPlan, origin: int, feed: int) -> void:
	node = origin
	feed_edge = feed
	for i in plan.edges.size():
		var edge := plan.edges[i]
		if origin not in [edge.a, edge.b] or i == feed:
			continue
		var other: int = edge.a if edge.b == origin else edge.b
		if other < 0:
			continue
		var run := plan.nodes[other].distance_to(plan.nodes[origin])
		if run > StreetPlan.BLOCK_ALONG:
			continue
		neighbours.append(other)
		reach = maxf(reach, run + 2. * GRADE_BLEND)
		if plan.nodes[other].y < plan.nodes[origin].y - GRADE_BREAK:
			approaches.append(other)


## Intersect the offset lanes before rounding. The inside of a right turn
## needs extra room for the bumper while the long axis rotates.
static func align_turn(centre: PackedVector3Array, lane: PackedVector3Array, fork: Vector3) -> void:
	for i in range(1, centre.size() - 1):
		if centre[i].distance_to(fork) > .1:
			continue
		var incoming := (fork - centre[i - 1]).slide(Vector3.UP).normalized()
		var outgoing := (centre[i + 1] - fork).slide(Vector3.UP).normalized()
		var alignment := incoming.dot(outgoing)
		if alignment > -.5:
			var inset := BUMPER_ALLOWANCE * clampf(-incoming.cross(outgoing).y, 0., 1.)
			var offset := (incoming + outgoing).cross(Vector3.UP)
			lane[i] = fork + offset * (LANE_OFFSET + inset) / (1. + alignment)
		return
