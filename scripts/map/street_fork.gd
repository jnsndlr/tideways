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


## Keep arm positions in the original order so growth cannot renumber a road.
static func open_arms(indices: Array, stages: PackedInt32Array) -> PackedInt32Array:
	var result := PackedInt32Array()
	for i in indices.size():
		if stages[indices[i]] >= 0:
			result.append(i)
	return result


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


## Match the paved inside corner of the turn off the hill, independent of
## the order in which the other (often dirt) approaches were constructed.
static func freight_corner(
	edges: Array, active: PackedInt32Array, directions: PackedVector3Array, stages: PackedInt32Array
) -> Vector2i:
	var turn := Vector2i(-1, -1)
	for i in active.size():
		if stages[edges[active[i]]] != TownStreetSurface.Stage.PAVED:
			continue
		for j in active.size():
			if i == j or stages[edges[active[j]]] != TownStreetSurface.Stage.PAVED:
				continue
			if directions[i].cross(Vector3.UP).dot(directions[j]) > .4:
				turn = Vector2i(i, j)
	return turn
