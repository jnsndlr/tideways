class_name BoothAisleReservations
extends RefCounted
## Opposing turns that share a strip of the aisle take it in arrival order.
## A turn across another exit also holds that exit. Each simulation owns
## one queue. Instance IDs are only local lookup keys, never saved.


class Request:
	var order: int
	var turn: Vector3
	var destination: Vector3

	func _init(index: int, start: Vector3, end: Vector3) -> void:
		order = index
		turn = start
		destination = end

	func conflicts(other: Request, clearance: float) -> bool:
		if (other.destination - other.turn).dot(destination - turn) >= 0.0:
			# At a short reader turn, the waiting bumper can reach an earlier
			# driver's aisle even when the two turn points are well apart.
			if (
				clearance > 0.
				and turn.distance_to(destination) < clearance * 2. - Vehicle.FOLLOW_GAP
			):
				var point := Geometry3D.get_closest_point_to_segment(
					destination, other.turn, other.destination
				)
				if point.distance_to(destination) < clearance + Vehicle.FOLLOW_WIDTH:
					return true
			# Two adjacent readers can release into the same aisle in
			# one step. Wait for the earlier car's rear to clear the bend.
			if clearance > 0.:
				var axis := turn.direction_to(destination)
				var offset := other.turn - turn
				var along := offset.dot(axis)
				if (
					along > Vehicle.FOLLOW_WIDTH
					and along < clearance + Vehicle.FOLLOW_GAP
					and along < turn.distance_to(destination)
					and (offset - axis * along).length() < Vehicle.FOLLOW_WIDTH
				):
					return true
			# A prior car turning the same way can still cross our exit.
			# Hold before entering, while there is room for its full width.
			var nearest := Geometry3D.get_closest_point_to_segment(
				turn, other.turn, other.destination
			)
			return (
				(turn - other.turn).dot(other.destination - other.turn) > 0.0
				and nearest.distance_squared_to(turn) < Vehicle.FOLLOW_WIDTH * Vehicle.FOLLOW_WIDTH
			)
		var pair := Geometry3D.get_closest_points_between_segments(
			turn, destination, other.turn, other.destination
		)
		return pair[0].distance_squared_to(pair[1]) < Vehicle.FOLLOW_WIDTH * Vehicle.FOLLOW_WIDTH


var _requests: Dictionary[int, Request] = {}
var _next := 0


## Limit a rigid vehicle's last approach to the aisle it is reserving.
func entry_step(car: Vehicle, step: float, queued: bool, exit_check: Callable) -> float:
	var turn := car.path[-2] if car.path.size() > 1 else car.position
	var to_gate := (
		car.position.distance_to(turn)
		- car.length * 0.5
		- car.center_offset
		- Vehicle.FOLLOW_WIDTH
		- Vehicle.FOLLOW_GAP
	)
	if to_gate > step:
		return step
	var frame := car.get_parent_node_3d()
	var pivot := frame.to_global(turn)
	var destination := frame.to_global(car.path[-1])
	# The last rounded step can put the bumper into the departing stream.
	if exit_check.is_valid() and car.path.size() > 1 and to_gate >= -.01:
		if is_finite(exit_check.call(pivot, pivot.direction_to(destination))):
			step = minf(step, maxf(0., to_gate))
	var allowed := allows(
		car.get_instance_id(),
		pivot,
		destination,
		(
			car.length * .5 + car.center_offset + Vehicle.FOLLOW_GAP
			if queued and car.path.size() > 1
			else 0.
		)
	)
	# A vehicle already inside must clear the aisle. Allow a centimetre of
	# roundoff when a waiting car stops on the line at world coordinates.
	if allowed or to_gate < -0.01:
		return step
	return minf(step, maxf(0.0, to_gate))


func allows(car: int, turn: Vector3, destination: Vector3, clearance := 0.) -> bool:
	if not _requests.has(car):
		_requests[car] = Request.new(_next, turn, destination)
		_next += 1
	var request := _requests[car]
	# After the turn only the remaining part of the aisle is occupied.
	request.turn = turn
	for id: int in _requests:
		var prior := _requests[id]
		if prior.order < request.order and request.conflicts(prior, clearance):
			return false
	return true


func has_request(car: int) -> bool:
	return _requests.has(car)


func release(car: int) -> void:
	_requests.erase(car)


func capture(car: int) -> Dictionary:
	if not _requests.has(car):
		return {}
	var request := _requests[car]
	return {"order": request.order, "turn": request.turn, "destination": request.destination}


## Restore validated requests independently of the order their lanes were read.
func restore(car: int, record: Dictionary) -> void:
	_requests[car] = Request.new(record.order, record.turn, record.destination)
	_next = maxi(_next, int(record.order) + 1)


## At a conventional booth the last leg crosses the exit lane. Wait short
## of it until the departing stream clears. Once committed, finish the turn.
static func exit_room(
	car: Vehicle,
	nose: Vector3,
	heading: Vector3,
	front: Vector3,
	tail: Vector3,
	axis: Vector3,
	exit_speed: float,
	shared := false
) -> float:
	if absf(heading.dot(axis)) > .4:
		return INF
	var side := axis.cross(Vector3.UP)
	var distance := (front - nose).dot(side) / heading.dot(side)
	# A straightening cab can shift the projected stop line past a waiting
	# bumper. Only a bumper inside the crossing is committed.
	if (
		distance < Vehicle.FOLLOW_WIDTH
		or distance > nose.distance_to(car.get_parent_node_3d().to_global(car.path[-1]))
	):
		return INF
	var point := nose + heading * distance
	if (
		absf(point.y - front.y) > Vehicle.FOLLOW_WIDTH
		or (tail - point).dot(axis) > Vehicle.FOLLOW_WIDTH
	):
		return INF
	var travel := (point - front).dot(axis)
	if shared and not car.trailer and next_gap(distance, travel):
		return INF
	var clearance := distance + car.length + Vehicle.FOLLOW_WIDTH + Vehicle.FOLLOW_GAP
	if travel > clearance * exit_speed / car.speed + Vehicle.FOLLOW_GAP:
		return INF
	return maxf(0, distance - Vehicle.FOLLOW_WIDTH - Vehicle.FOLLOW_GAP)


## Clip a crossing vehicle or trailer segment to the strip ahead of our bumper.
static func crossing_room(
	front: Vector3,
	heading: Vector3,
	tail_world: Vector3,
	nose_world: Vector3,
	half_width := Vehicle.FOLLOW_WIDTH
) -> float:
	var tail := tail_world - front
	var nose := nose_world - front
	if absf(tail.y) > Vehicle.FOLLOW_WIDTH:
		return INF
	var right := heading.cross(Vector3.UP)
	var x0 := tail.dot(right)
	var x1 := nose.dot(right)
	if minf(x0, x1) > half_width or maxf(x0, x1) < -half_width:
		return INF
	var z0 := tail.dot(heading)
	var z1 := nose.dot(heading)
	if not is_equal_approx(x0, x1):
		var t0 := (-half_width - x0) / (x1 - x0)
		var t1 := (half_width - x0) / (x1 - x0)
		var near_z := lerpf(z0, z1, clampf(minf(t0, t1), 0.0, 1.0))
		z1 = lerpf(z0, z1, clampf(maxf(t0, t1), 0.0, 1.0))
		z0 = near_z
	if maxf(z0, z1) <= 0.0:
		return INF
	return maxf(0.0, minf(z0, z1) - Vehicle.FOLLOW_GAP)


## A short reader curve can consume the entire approach in one tick.
## Wait before steering if the departing vehicle already occupies the turn.
static func before_turn(car: Vehicle, front: Vector3, tail: Vector3, axis: Vector3) -> float:
	var turn := car.path[-2]
	var remaining := car.position.distance_to(turn)
	if remaining > 2. * Vehicle.TURN_RADIUS:
		return INF
	var parent := car.get_parent_node_3d()
	var corner := parent.to_global(turn)
	var direction := corner.direction_to(parent.to_global(car.path[-1]))
	var side := axis.cross(Vector3.UP)
	if absf(direction.dot(axis)) > .4 or absf(car.global_basis.z.normalized().dot(axis)) <= .4:
		return INF
	var distance := (front - corner).dot(side) / direction.dot(side)
	# A long rigid body can reach the exit from the second reader
	# as it straightens, even with the turn well outside the exit.
	var bumper := car.length * .5 + car.center_offset
	var reach := bumper + Vehicle.FOLLOW_WIDTH + Vehicle.FOLLOW_GAP
	if car.trailer:
		# Turning away swings the hitch toward the neighbouring exit.
		var hitch := absf(VehicleData.VARIANTS[car.model].hitch.z * car.scale.z)
		var swing := hitch + Vehicle.FOLLOW_WIDTH
		if distance >= 0. or -distance > swing + Vehicle.FOLLOW_GAP or remaining > hitch:
			return INF
		if absf(corner.y - front.y) > Vehicle.FOLLOW_WIDTH or (corner - front).dot(axis) > 0.:
			return INF
		return 0. if (tail - corner).dot(axis) <= swing else INF
	if distance < 0. or distance > reach:
		return INF
	var point := corner + direction * distance
	if (
		absf(point.y - front.y) > Vehicle.FOLLOW_WIDTH
		or (tail - point).dot(axis) > Vehicle.FOLLOW_WIDTH
	):
		return INF
	var travel := (point - front).dot(axis)
	if distance > 2. * Vehicle.FOLLOW_WIDTH:
		# The second reader leaves enough space to wait on the bend.
		# Include the following gap before swinging the nose into the exit.
		if travel < Vehicle.FOLLOW_WIDTH + Vehicle.FOLLOW_GAP:
			return maxf(0., remaining - Vehicle.FOLLOW_WIDTH)
		return INF
	if travel >= Vehicle.FOLLOW_WIDTH:
		return INF
	return maxf(0., remaining - Vehicle.FOLLOW_WIDTH - Vehicle.FOLLOW_GAP - bumper)


## At the stop line let an already committed departure through and hold
## the next one clear. Both parties use the same intersection distances.
static func next_gap(distance: float, travel: float) -> bool:
	return (
		distance <= Vehicle.FOLLOW_WIDTH + Vehicle.FOLLOW_GAP + .01
		and travel >= 2. * Vehicle.TURN_RADIUS
	)


## A rigid car on its last leg has priority once its nose passes the
## centre of the outbound lane. Earlier it must yield under exit_room.
static func committed_car(
	front: Vector3, heading: Vector3, nose: Vector3, tail: Vector3, forward: Vector3
) -> float:
	var side := heading.cross(Vector3.UP)
	if absf(nose.y - front.y) > Vehicle.FOLLOW_WIDTH or absf(heading.dot(forward)) > .4:
		return INF
	var distance := (front - nose).dot(side) / forward.dot(side)
	if distance >= Vehicle.FOLLOW_WIDTH:
		var travel := (nose + forward * distance - front).dot(heading)
		if next_gap(distance, travel):
			return travel - 2. * Vehicle.TURN_RADIUS

		return INF
	var gap := (tail - front).dot(heading)
	if gap <= 0. or gap >= 2. * Vehicle.TURN_RADIUS:
		return INF
	var room := crossing_room(front, heading, tail, nose, Vehicle.FOLLOW_WIDTH + 1.)
	# Keep the rear corner clear until the tail reaches the lane centre.
	if (tail - front).dot(side) * forward.dot(side) <= 0.:
		return maxf(0., room - .4)
	return room


## Only give way once the cab has crossed the exit. Waiting sooner can
## deadlock with exit_room. The trailer may still cut across behind the cab.
static func committed_turn(
	front: Vector3,
	heading: Vector3,
	nose: Vector3,
	forward: Vector3,
	pin: Vector3,
	trailer_room: float
) -> float:
	var side := heading.cross(Vector3.UP)
	if absf(heading.dot(forward)) > .55 or (nose - front).dot(side) * forward.dot(side) < 0.:
		return INF
	var ahead := (pin - front).dot(heading)
	# As the hitch swings out, the trailer corner can still span our
	# bumper between two clear poses. Wait until the hitch passes it.
	if (
		ahead > 0.
		and ahead < Vehicle.FOLLOW_GAP
		and absf((pin - front).dot(side)) < 2. * Vehicle.FOLLOW_WIDTH
	):
		return 0.
	if ahead < 1. or minf(crossing_room(front, heading, pin, nose, 3.6), trailer_room) >= 30.:
		return INF
	return maxf(0., ahead - Vehicle.TURN_RADIUS)


## Follow the actual bend into the common exit lane. A straight projection
## loses the leader as it turns away from the follower’s bumper.
static func follower_room(
	car: Vehicle,
	leader: Vehicle,
	frame: Transform3D,
	front: Vector3,
	heading: Vector3,
	leader_front: Vector3,
	leader_tail: Vector3,
	leader_heading: Vector3
) -> float:
	var nose := frame * front
	if nose.z < Layout.LOT_BACK and not car.trailer and not leader.trailer:
		if heading.dot(leader_heading) < .95 and leader.length > Vehicle.StreetPriority.LONG_RIGID:
			return crossing_room(
				front, heading, leader_tail, leader_front, Vehicle.FOLLOW_WIDTH + 1.
			)
	if nose.z <= Layout.LANE_HEAD or nose.z >= Layout.LOT_FRONT + Vehicle.TURN_RADIUS:
		return INF
	var tail := frame * leader_tail
	if (
		tail.z >= Layout.LANE_HEAD + 10.
		or absf(tail.x - Layout.EXIT_V) >= 10.
		or absf(nose.x - Layout.EXIT_V) >= 14.
	):
		return INF
	var distance := _to_exit(car, frame) - _to_exit(leader, frame)
	if distance > 0. and distance < 40.:
		return maxf(0., distance - (car.length + leader.length + Vehicle.FOLLOW_GAP) * .5)
	return INF


## Project the first waypoint on the straight back to the same lot boundary.
static func _to_exit(car: Vehicle, frame: Transform3D) -> float:
	var last := car.global_position
	var total := 0.
	for waypoint in car.path:
		var point := car.get_parent_node_3d().to_global(waypoint)
		total += last.distance_to(point)
		if (frame * point).z < Layout.LANE_HEAD - 25.:
			return total + (frame * point).z - Layout.LOT_BACK
		last = point
	return INF


## Check the nose at the end of the reader curve. A vehicle turning into
## parking can still sweep across it after releasing its aisle reservation.
static func reader_limit(car: Vehicle, other: Vehicle, step: float) -> float:
	if step <= 0.:
		return step
	var turn := car.path[-2]
	var reach := car.length * .5 + car.center_offset
	var distance := car.position.distance_to(turn)
	# The rear of a long truck pivots into the approach when it switches
	# from crossing the aisle to parking. Keep that space until it aligns.
	if (
		not other.entering_lot
		and other.length > Vehicle.StreetPriority.LONG_RIGID
		and not other.path.is_empty()
	):
		var parking := other.position.direction_to(other.path[0])
		if parking.dot(other.basis.z.normalized()) < Vehicle.SAME_WAY:
			var rear_point := other.position - parking * (other.length * .5 - other.center_offset)
			var offset := rear_point - car.position
			var forward := car.basis.z.normalized()
			var depth := offset.dot(forward)
			if depth > 0. and absf(offset.dot(forward.cross(Vector3.UP))) < Vehicle.FOLLOW_WIDTH:
				return minf(step, maxf(0., depth - reach - Vehicle.FOLLOW_GAP))
	if distance >= Vehicle.TURN_RADIUS or distance > step + reach:
		return step
	var axis := turn.direction_to(car.path[-1])
	var nose := turn + axis * reach
	var heading := other.basis.z.normalized()
	var relative := other.position - nose
	var along := relative.dot(heading)
	if along < 0. or absf(relative.dot(heading.cross(Vector3.UP))) > Vehicle.FOLLOW_WIDTH:
		return step
	var rear := along - other.length * .5
	if absf(heading.dot(axis)) < Vehicle.SAME_WAY:
		if distance > reach or rear > Vehicle.FOLLOW_GAP:
			return step
	else:
		# Parallel traffic is already covered by ordinary following. Only
		# guard a rear corner cutting diagonally across the turning nose.
		var swing := absf(heading.cross(axis).y) * other.length
		if rear > 0. or swing < Vehicle.FOLLOW_WIDTH * .25:
			return step
	return step * .5


## At the aisle exit the nose still points sideways. Reserve the bumper
## gap along the lane before turning into the queue.
static func parking_gap(car: Vehicle, leader: Vehicle, yaw: float) -> float:
	var axis := Vector3(sin(yaw), 0, cos(yaw))
	var tail := car.get_parent_node_3d().to_local(leader.tail_position())
	var gap := (tail - car.position).dot(axis)
	return maxf(0., gap - car.length * .5 - car.center_offset - Vehicle.FOLLOW_GAP)
