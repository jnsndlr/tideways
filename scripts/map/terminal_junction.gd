extends RefCounted
## A square's street arms, booth approaches and departures. The source graph
## remains the authority for growth and frontage. Never edit its points here.

const MIN_TURN_DEPTH := 10.0
const SETBACK := 28.0
const BOOTH_STRAIGHT := 16.0
const SAMPLES := 32
const HALF_LANE := Layout.EXIT_V
## Centre the approach between the island and the adjacent canopy support.
const PLAZA_OFFSET := 0.45
const EXIT := -1


class Movement:
	var street: int
	var booth: int
	var line := PackedVector3Array()
	var left := PackedVector3Array()
	var right := PackedVector3Array()

	func _init(edge: int, lane: int, points: PackedVector3Array) -> void:
		street = edge
		booth = lane
		line = points
		for i in line.size():
			var tangent := line[mini(i + 1, line.size() - 1)] - line[maxi(i - 1, 0)]
			var offset := tangent.cross(Vector3.UP).normalized() * HALF_LANE
			left.append(line[i] - offset)
			right.append(line[i] + offset)

	## Broad phase only. A vehicle still needs to clear the turn with its tail.
	func conflicts(other: Movement) -> bool:
		for i in range(1, line.size()):
			for j in range(1, other.line.size()):
				var pair := Geometry3D.get_closest_points_between_segments(
					line[i - 1], line[i], other.line[j - 1], other.line[j]
				)
				if pair[0].distance_squared_to(pair[1]) < pow(2.0 * HALF_LANE - 0.01, 2):
					return true
		return false


var movements: Array[Movement] = []
var street_for_edge: Dictionary[int,int] = {}
var short_arms: Array[int] = []


## Feed the joined plan, retaining the original edge indices even for a
## suppressed arm. Internal links wholly inside the square have no movement.
func build(
	raw: StreetPlan, joined: StreetPlan, square: Vector3, entrance: Vector3, axis: Vector3
) -> void:
	movements.clear()
	street_for_edge.clear()
	short_arms.clear()
	var by_node: Dictionary[int,int] = {}
	for i in joined.edges.size():
		var edge := joined.edges[i]
		var line: PackedVector3Array = edge.pts
		if line.size() < 2:
			continue
		var reverse := line[-1].is_equal_approx(square)
		if not reverse and not line[0].is_equal_approx(square):
			continue
		if reverse:
			line = line.duplicate()
			line.reverse()
		var outer: int = edge.a if reverse else edge.b
		if outer >= 0:
			by_node[outer] = i
		street_for_edge[i] = i
		_add_arm(i, line, entrance, axis)
	for i in raw.edges.size():
		if not joined.edges[i].pts.is_empty():
			continue
		var edge := raw.edges[i]
		for node: int in [edge.a, edge.b]:
			if by_node.has(node):
				street_for_edge[i] = by_node[node]


func _add_arm(index: int, line: PackedVector3Array, entrance: Vector3, axis: Vector3) -> void:
	var available := RoadGeometry.length_of(line)
	var depth := (entrance - line[0]).dot(axis)
	if available < SETBACK or depth < BOOTH_STRAIGHT + MIN_TURN_DEPTH - 0.001:
		short_arms.append(index)
		return
	var distance := 0.0
	for i in range(1, line.size()):
		var delta := line[i] - line[i - 1]
		var span := Vector2(delta.x, delta.z).length()
		if span < 0.001:
			continue
		if distance + span < SETBACK:
			distance += span
			continue
		var toward := -delta / span
		var center := line[i - 1].lerp(line[i], (SETBACK - distance) / span)
		var side := toward.cross(Vector3.UP) * Layout.EXIT_V
		var lateral := Vector3.UP.cross(axis)
		for lane in range(EXIT, Layout.TICKET_LANES.size()):
			var departure := lane == EXIT
			var start := center - side if departure else center + side
			var v: float = (
				Layout.EXIT_V + PLAZA_OFFSET
				if departure
				else Layout.TICKET_LANES[lane] - PLAZA_OFFSET
			)
			var target := entrance + lateral * v
			var points := _transition(start, toward, target, axis, BOOTH_STRAIGHT)
			if departure:
				points.reverse()
			movements.append(Movement.new(index, lane, points))
		return


static func _transition(
	start: Vector3, toward: Vector3, target: Vector3, axis: Vector3, straight: float
) -> PackedVector3Array:
	var finish := target - axis * straight
	var handle := minf(start.distance_to(finish) * 0.45, SETBACK * 0.75)
	var a := start + toward * handle
	var b := finish - axis * handle
	var points := PackedVector3Array()
	for step in SAMPLES + 1:
		points.append(start.bezier_interpolate(a, b, finish, float(step) / SAMPLES))
	points.append(target)
	return points
