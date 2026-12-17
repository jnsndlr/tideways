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
	exit_speed: float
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
	var clearance := distance + car.length + Vehicle.FOLLOW_WIDTH + Vehicle.FOLLOW_GAP
	if travel > clearance * exit_speed / car.speed + Vehicle.FOLLOW_GAP:
		return INF
	return maxf(0, distance - Vehicle.FOLLOW_WIDTH - Vehicle.FOLLOW_GAP)
