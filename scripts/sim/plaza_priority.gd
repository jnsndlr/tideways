extends RefCounted
## Crossing rights in the terminal square's local frame. A vehicle that
## already passed the stop line clears first, including its rear overhang.
const EPSILON := .01
const RADIUS := 25.0
const RIGHT_STOP := 21.0


static func stop_gap(plan: RefCounted, inbound: bool, nose: Vector3, heading: Vector3) -> float:
	if plan.compact:
		if not inbound:
			return nose.z - plan.apron.stop
		if nose.z >= plan.depth:
			return INF
		return Vector2(nose.x, nose.z).length() - RADIUS
	if absf(nose.x) > 24 or absf(nose.z) > 22:
		return INF
	if inbound and (nose.z > 3 or heading.x > -.5):
		return INF
	return nose.x - RIGHT_STOP if inbound else nose.z - plan.apron.stop


static func occupied(
	plan: RefCounted, inbound: bool, front: Vector3, tail: Vector3, ready: bool
) -> bool:
	if inbound:
		# Only a live exit at the line wins a tie. Delayed departures
		# outside the crossing are not yet competing for it.
		var gap: float = front.z - plan.apron.stop
		if gap > EPSILON or (gap >= -EPSILON and not ready):
			return false
		if plan.compact:
			return absf(tail.x) < RADIUS and tail.z > -RADIUS
		return tail.z > -6 and absf(tail.x) < 23
	if plan.compact:
		return (
			tail.z < plan.apron.stop
			and (Vector2(front.x, front.z).length() < RADIUS - EPSILON or front.z >= plan.depth)
		)
	return front.x < RIGHT_STOP - EPSILON and tail.x > 3 and absf(tail.z) < 10 and tail.x < 55


## The straight into one reader is shared. On the bend an approaching
## driver's current tangent may miss the tail ahead. Decide against the
## same target for both drivers, regardless of their final holding lanes.
static func reader_room(car: Vehicle, other: Vehicle, forward: Vector3) -> float:
	if car.plaza != other.plaza or car.trailer or other.trailer:
		return INF
	if car.path.size() < 2 or other.path.size() < 2:
		return INF
	var delta := other.position - car.position
	if delta.length_squared() > 400 or delta.dot(forward) <= 0:
		return INF
	# Rounding shifts the last point before the holding lane by up to
	# half the 2.4 m run beyond the reader, to either side.
	var end := car.path[-2]
	var other_end := other.path[-2]
	if end.distance_squared_to(other_end) > 4 * Vehicle.FOLLOW_WIDTH * Vehicle.FOLLOW_WIDTH:
		return INF
	if car.position.distance_squared_to(end) > car.plaza.SETBACK * car.plaza.SETBACK:
		return INF
	var gate := _reader(car.plaza, end)
	if gate < 0 or gate != _reader(car.plaza, other_end):
		return INF
	var target: Vector3 = (end + other_end) * .5
	if car.position.distance_squared_to(target) <= other.position.distance_squared_to(target):
		return INF
	return maxf(0, delta.length() - (other.length + car.length) * .5 - Vehicle.FOLLOW_GAP)


static func _reader(plan: RefCounted, point: Vector3) -> int:
	var local: Vector3 = plan.square_frame * point
	var closest := -1
	var distance := Vehicle.FOLLOW_WIDTH
	for i in plan.gates.size():
		var gap := absf(local.x - plan.gates[i])
		if gap < distance:
			distance = gap
			closest = i
	return closest


## A rigid truck's rear swings toward the adjacent reader as its
## nose turns away. Hold it on the straight until the trailer passes.
static func swing_room(car: Vehicle, rig: Vehicle) -> float:
	if car.trailer or car.path.size() < 2 or car.length <= Vehicle.TURN_RADIUS * 2:
		return INF
	var frame: Transform3D = car.plaza.square_frame
	var turn := frame * car.get_parent_node_3d().to_global(car.path[-2])
	var destination := frame * car.get_parent_node_3d().to_global(car.path[-1])
	var sideways := destination.x - turn.x
	var here := frame * car.global_position
	var adjacent := frame * rig.global_position
	if (
		here.z < car.plaza.depth - car.length
		or adjacent.z <= here.z
		or absf(here.y - adjacent.y) > Vehicle.FOLLOW_WIDTH
	):
		return INF
	if absf(sideways) < car.length or (adjacent.x - here.x) * sideways >= 0:
		return INF
	var tail := frame * rig.tail_position()
	if (
		tail.z > turn.z + Vehicle.FOLLOW_WIDTH
		or absf(adjacent.x - here.x) > car.length * .5 + Vehicle.FOLLOW_WIDTH
	):
		return INF
	var gap := turn.z - here.z - car.length * .5 - car.center_offset
	return maxf(0, gap) if gap >= -EPSILON else INF


## The driver crossing from the far side of the square yields to the
## near-side turn until its rear has cleared the approach.
static func opposing_turn(
	plan: RefCounted, nose: Vector3, heading: Vector3, tail: Vector3, other: Vector3
) -> bool:
	var frame: Transform3D = plan.square_frame
	var approach := frame.basis * heading
	var turn := frame.basis * other
	if approach.x >= 0 or turn.x <= 0 or approach.z <= 0 or turn.z <= 0:
		return false
	var front := frame * nose
	var rear := frame * tail
	return (
		absf(front.x) < RADIUS
		and absf(front.z) < Vehicle.TURN_RADIUS
		and absf(rear.z) < Vehicle.TURN_RADIUS
		and front.z < rear.z
	)


## At a compact uphill square, admit the next arrival when the previous
## vehicle has cleared the turn or committed to its holding lane.
static func turning_in(front: Vector3, tail: Vector3, remaining: int) -> bool:
	return remaining > 1 and tail.z < 2. and Vector2(front.x, front.z).length() < RADIUS - EPSILON


## A long rigid truck may traverse the whole reader bend in a single tick.
## Its average heading keeps the rear from snapping across the adjacent lane.
static func reader_heading(car: Vehicle, start: Vector3, tangent: Vector3) -> Vector3:
	if not car.plaza.trial_bend_following or car.trailer or car.length <= Vehicle.TURN_RADIUS * 2:
		return tangent
	return tangent if car.position.is_equal_approx(start) else car.position - start
