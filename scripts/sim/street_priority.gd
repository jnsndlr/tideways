extends RefCounted
## Between a terminal and town, the inbound stream clears first when a
## departing vehicle would cross it or meet the overhang of a turning truck.
## Use the surviving route and poses so Continue needs no extra reservations.
const HALF := RoadGeometry.HALF_WIDTH
const LOOK_AHEAD := 16.0
const MAX_RISE := 3.0


static func room(car: Vehicle, other: Vehicle, forward: Vector3, other_heading: Vector3) -> float:
	if car.road_site != other.road_site or car.trailer or other.trailer or car.path.size() < 2:
		return INF
	var rel := other.global_position - car.global_position
	var ahead := rel.dot(forward)
	if ahead <= 0 or ahead > 2 * LOOK_AHEAD or absf(rel.y) > MAX_RISE:
		return INF
	var left := -forward.cross(Vector3.UP)
	var lateral := left.dot(rel)
	var facing := forward.dot(other_heading)
	var nose := car.length * .5 + car.center_offset
	if facing < -.96 and lateral > 3 and lateral < 6:
		# Stop before turning left across an occupied through lane.
		for point in car.path:
			var to := point - car.position
			if to.dot(forward) > LOOK_AHEAD + HALF:
				break
			if to.dot(left) >= lateral and car.plaza.street_center(point).is_finite():
				return maxf(0, to.dot(forward) - nose - 2 * HALF - Vehicle.FOLLOW_GAP)
	# A long rigid body joining from the side can sweep over the centre
	# line. A departing vehicle already inside the junction must finish.
	if ahead <= nose + 4 or other.length < 2 * HALF or facing >= -.3 or facing <= -.9:
		return INF
	if lateral <= HALF or lateral >= 22 or other_heading.dot(left) >= -.5:
		return INF
	for point in other.path:
		var to := point - other.position
		if to.length_squared() > 22.0 * 22.0:
			break
		var offset := rel + to
		if offset.dot(left) < HALF and offset.dot(forward) > 0:
			var center: Vector3 = car.plaza.street_center(point)
			if not center.is_finite():
				continue
			var gap: float = (center - car.global_position).dot(forward) - nose
			if gap < HALF + Vehicle.FOLLOW_GAP:
				return INF
			return maxf(
				0, offset.dot(forward) - nose - other.length * .5 - Vehicle.FOLLOW_GAP - 1.5
			)
	return INF
