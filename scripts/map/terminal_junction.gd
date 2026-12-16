extends RefCounted
## A square's street arms, booth approaches and departures. The source graph
## remains the authority for growth and frontage. Never edit its points here.

const MIN_TURN_DEPTH := 10.0
const SETBACK := 28.0
const BOOTH_STRAIGHT := 16.0
const TRAILER_RUNOUT := 8.0
const SAMPLES := 32
const HALF_LANE := Layout.EXIT_V
## Centre the approach between the island and the adjacent canopy support.
const PLAZA_OFFSET := 0.45
const EXIT := -1
const BYPASS := 8.85
const STOP := 18.0
const Apron = preload("res://scripts/map/terminal_apron.gd")
var apron: Apron
var trial_approach := false
var trial_bend_following := false
var truck_corner: StreetPlan.TruckCorner
var square_frame: Transform3D
var depth: float
var compact: bool
var square_only := false
var gates := standard_gates()
var setbacks: Dictionary[int,float] = {}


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


var rigid: Dictionary = {}
var movements: Array[Movement] = []
var street_for_edge: Dictionary[int,int] = {}
var short_arms: Array[int] = []
var _street_junctions := PackedVector3Array()
var _square_turns: Array[Movement] = []


static func standard_gates() -> PackedFloat32Array:
	var result := PackedFloat32Array()
	for v: float in Layout.TICKET_LANES:
		result.append(v - PLAZA_OFFSET)
	return result


## Ticket readers align with the innermost usable lane of each service.
## Fixed posts must stay outside this envelope, even as the readers change.
static func service_gates(groups: Array, closed: Array) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	for group: Array in groups:
		var best := INF
		for lane in group:
			if lane not in closed and absf(lane.v) < absf(best):
				best = lane.v
		if is_finite(best):
			result.append(best)
	result.sort()
	return result


## Where generation couldn't fit a grid, use the same graded roads as
## Terminal.refresh_road_paths. A square-only origin has no street turn.
func build_for_town(town: MapData.Town, readers: PackedFloat32Array = standard_gates()) -> void:
	trial_bend_following = town.trial_bend_following
	var square := town.road_main_a[-1]
	var entrance := town.road_main_a[0]
	var joined := StreetJunctionPlan.for_town(town)
	var raw := town.street_plan if town.street_plan != null else StreetPlan.new()
	build(
		raw,
		joined if joined != null else raw,
		square,
		entrance,
		town.dock_dir,
		readers,
		town.lot_half_width
	)
	if trial_approach and not movements.is_empty() and short_arms.is_empty():
		var turns := movements.duplicate()
		if gates != standard_gates():
			var standard = new()
			standard.build_for_town(town)
			turns.append_array(standard.movements)
		preload("res://scripts/map/uphill_apron.gd").fit(self, turns, town.lot_half_width)
	# A future street may already have turns but no built frontage.
	# Retain those turns for growth and also serve the square itself.
	if town.road_cross.is_empty() and town.road_main_b.size() < 2:
		_build_square_turns(square, entrance, town.lateral())
	if (
		not movements.is_empty()
		or not short_arms.is_empty()
		or not raw.drives_from_square(1, town.street_built).is_empty()
	):
		return
	var roads := town.road_cross.duplicate()
	if town.road_main_b.size() > 1:
		roads.append(town.road_main_b)
	for i in roads.size():
		_add_arm(i, roads[i], entrance, town.dock_dir)
	if not roads.is_empty():
		return
	square_only = true
	movements.assign(_square_turns)


func _build_square_turns(square: Vector3, entrance: Vector3, lateral: Vector3) -> void:
	for i in range(EXIT, gates.size()):
		var offset := lateral * (Layout.EXIT_V if i == EXIT else gates[i])
		var path := PackedVector3Array([square + offset, entrance + offset])
		if i == EXIT:
			path.reverse()
		_square_turns.append(Movement.new(-1, i, path))


func _from_square(path: PackedVector3Array) -> bool:
	for turn in _square_turns:
		if turn.booth != EXIT and turn.line[0] == path[0] and turn.line[1] == path[1]:
			return true
	return false


## At a square without a feeder street, the entire vehicle must start on
## the apron. Skip points behind its nose-facing origin so it never backs up.
func place_square_arrival(
	path: PackedVector3Array, length: float, center_offset: float
) -> PackedVector3Array:
	if path.size() < 2 or not _from_square(path):
		return path
	var origin := path[0]
	var axis := (path[1] - origin).normalized()
	var reach := length * .5 - center_offset + .25
	var result := PackedVector3Array([origin + axis * reach])
	for point in path:
		if (point - origin).dot(axis) > reach + .01:
			result.append(point)
	return result


## Feed the joined plan, retaining the original edge indices even for a
## suppressed arm. Internal links wholly inside the square have no movement.
func build(
	raw: StreetPlan,
	joined: StreetPlan,
	square: Vector3,
	entrance: Vector3,
	axis: Vector3,
	readers: PackedFloat32Array = standard_gates(),
	half_width: float = 36.0
) -> void:
	trial_approach = raw.trial_approach
	rigid.clear()
	truck_corner = raw.truck_corner
	square_only = false
	_square_turns.clear()
	gates = readers.duplicate()
	square_frame = (
		Transform3D(Basis(Vector3.UP.cross(axis), Vector3.UP, axis), square).affine_inverse()
	)
	depth = (entrance - square).dot(axis)
	compact = depth < BOOTH_STRAIGHT + MIN_TURN_DEPTH - .001
	for reader in gates:
		if reader > 0:
			compact = true
	apron = Apron.new(depth, half_width, gates, compact)
	_street_junctions.clear()
	var degree: Dictionary[int,int] = {}
	var centers: Dictionary[int,Vector3] = {}
	for edge in joined.edges:
		if edge.pts.size() < 2:
			continue
		for node: int in [edge.a, edge.b]:
			if node < 0 or node >= joined.nodes.size():
				continue
			if not centers.has(node):
				centers[node] = edge.pts[0] if edge.a == node else edge.pts[-1]
			degree[node] = degree.get(node, 0) + 1
			if degree[node] == 3 and not centers[node].is_equal_approx(square):
				_street_junctions.append(centers[node])
	setbacks.clear()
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
	var available := 0.0
	for i in range(1, line.size()):
		var v := line[i] - line[i - 1]
		available += Vector2(v.x, v.z).length()
	if available < MIN_TURN_DEPTH or depth < MIN_TURN_DEPTH + 1:
		short_arms.append(index)
		return
	var setback := minf(SETBACK, available)
	setbacks[index] = setback
	var distance := 0.0
	for i in range(1, line.size()):
		var delta := line[i] - line[i - 1]
		var span := Vector2(delta.x, delta.z).length()
		if span < 0.001:
			continue
		if distance + span < setback:
			distance += span
			continue
		var toward := -delta / span
		var center := line[i - 1].lerp(line[i], (setback - distance) / span)
		apron.flare_arrival(square_frame * center)
		var side := toward.cross(Vector3.UP) * Layout.EXIT_V
		var lateral := Vector3.UP.cross(axis)
		for lane in range(EXIT, gates.size()):
			var departure := lane == EXIT
			var start := center - side if departure else center + side
			var points: PackedVector3Array
			if departure and compact:
				# Stay in the central aisle on short sites. The two streams
				# must take turns at the mouth instead of weaving in the lot.
				points = _transition(
					start, toward, entrance + lateral * Layout.EXIT_V, axis, depth - MIN_TURN_DEPTH
				)
				points.reverse()
			elif departure:
				# Leave the central aisle before reaching the canopy. Return to the
				# street along a separate arc with room to stop before the crossing.
				points = _transition(start, toward, entrance + lateral * BYPASS, axis, 14)
				points.reverse()
				points.remove_at(0)
				for d in range(-12, 11, 2):
					var x := lerpf(BYPASS, Layout.EXIT_V, smoothstep(-8, 10, d))
					points.insert(0, entrance + axis * d + lateral * x)
			else:
				var target: Vector3 = entrance + lateral * gates[lane]
				var straight := minf(BOOTH_STRAIGHT, depth - MIN_TURN_DEPTH)
				# A street approaching from inside the square has already used
				# some turn depth. Align earlier so a long tail clears the queue.
				if (target - start).dot(axis) < MIN_TURN_DEPTH:
					straight = maxf(straight, TRAILER_RUNOUT)
				var delay := 0.
				if trial_approach and (square_frame * start).x < 0 and (square_frame * start).z < 0:
					rigid[Vector2i(index, lane)] = _transition(
						start, toward, target, axis, straight
					)
					delay = 12.
				var lead := start + toward * delay
				if delay > 0:
					lead += toward.cross(Vector3.UP) * -Layout.EXIT_V
					straight = 6.
				points = _transition(lead, toward, target, axis, straight)
				if delay > 0:
					points.insert(0, start - toward.cross(Vector3.UP) * .85)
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


## A generated street can double back through the paved square.
## Keep the final departure and its destination, leaving the source graph intact.
func departure(branch: PackedVector3Array) -> PackedVector3Array:
	if square_only or branch.size() < 3:
		return branch
	var origin := branch[0]
	var last := 0
	var outside := false
	for i in range(1, branch.size()):
		var d := origin.distance_to(branch[i])
		if d >= SETBACK:
			outside = true
		elif outside and d <= RoadGeometry.HALF_WIDTH:
			last = i
	if last == 0 or last == branch.size() - 1:
		return branch
	var result := branch.slice(last)
	result[0] = origin
	return result


## Match the actual approach at the setback. A short connector inside
## the square can initially point opposite to the street it joins.
static func _sample(branch: PackedVector3Array, distance: float) -> Vector3:
	for i in range(1, branch.size()):
		var delta := branch[i] - branch[i - 1]
		var span := Vector2(delta.x, delta.z).length()
		if span > 0 and span >= distance:
			return branch[i - 1].lerp(branch[i], distance / span)
		distance -= span
	return branch[-1]


func turns(branch: PackedVector3Array) -> Array[Movement]:
	var result: Array[Movement] = []
	if square_only:
		return movements
	if branch.size() == 1 and not _square_turns.is_empty():
		if branch[0].is_equal_approx(square_frame.affine_inverse().origin):
			return _square_turns
	if branch.size() < 2:
		return result
	var best := INF
	var arm := -1
	for m in movements:
		if m.booth != 0:
			continue
		var d := m.line[0].distance_to(_sample(branch, setbacks[m.street]))
		if d < best:
			arm = m.street
			best = d
	if best > RoadGeometry.HALF_WIDTH * 2:
		return result
	for m in movements:
		if m.street == arm:
			result.append(m)
	return result


## Only real branch points qualify. The ferry square has its own stop lines.
func street_center(point: Vector3) -> Vector3:
	const REACH := 2.0 * RoadGeometry.HALF_WIDTH
	var nearest := Vector3.INF
	var best := REACH * REACH
	for center in _street_junctions:
		var distance := point.distance_squared_to(center)
		if distance < best:
			nearest = center
			best = distance
	return nearest
