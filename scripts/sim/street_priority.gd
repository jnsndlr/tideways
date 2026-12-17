extends RefCounted
## Between a terminal and town, the inbound stream clears first when a
## departing vehicle would cross it or meet the overhang of a turning truck.
## Use the surviving route and poses so Continue needs no extra reservations.
const HALF := RoadGeometry.HALF_WIDTH
# Above this length bend_room gives the arriving truck priority.
const LONG_RIGID := 10.0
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


## The cab can turn away while its trailer cuts across an oncoming car.
## Leave one turn radius until the opposing vehicle has passed the cab.
static func rig_turn_room(
	car: Vehicle, other: Vehicle, front: Vector3, forward: Vector3, heading: Vector3
) -> float:
	if forward.dot(heading) >= -.9:
		return INF
	var delta := other.global_position - car.global_position
	var oncoming := delta.dot(forward)
	if absf(delta.y) > MAX_RISE or oncoming <= -other.length or oncoming >= LOOK_AHEAD:
		return INF
	if absf(delta.dot(forward.cross(Vector3.UP))) >= Vehicle.TURN_RADIUS:
		return INF
	var bend: Vector3 = car.plaza.street_center(front)
	if not bend.is_finite():
		return INF
	var approach := (bend - car.global_position).dot(forward)
	if approach <= 0 or not _turns_across(car, forward):
		return INF
	return maxf(0., approach - Vehicle.TURN_RADIUS)


## Two inbound approaches can merge before the normal following check
## sees aligned headings. Leave the crossing clear for the nearer driver.
static func merge_room(car: Vehicle, other: Vehicle, forward: Vector3, heading: Vector3) -> float:
	if car.plaza != other.plaza or car.trailer or other.trailer:
		return INF
	var facing := forward.dot(heading)
	if (
		car.plaza.trial_approach
		and car.length >= LONG_RIGID
		and other.length >= LONG_RIGID
		and facing >= -.25
		and facing < .5
	):
		return _turning_room(car, other, forward, heading)
	# Northpoint also has sharper merges where the first driver turns
	# across the nose of the second. Still require the same outgoing leg.
	var minimum := .25 if car.plaza.trial_bend_following else .5
	if facing < minimum or facing >= Vehicle.SAME_WAY:
		return INF
	var offset := other.global_position - car.global_position
	if offset.length_squared() > 4 * LOOK_AHEAD * LOOK_AHEAD or absf(offset.y) > MAX_RISE:
		return INF
	var cross := forward.cross(heading).y
	var ahead := offset.cross(heading).y / cross
	var to_cross := offset.cross(forward).y / cross
	if ahead < 0 or ahead > LOOK_AHEAD or to_cross < -other.length * .5 - Vehicle.FOLLOW_GAP:
		return INF
	# Break simultaneous arrivals by approach side, independent of object IDs.
	if is_equal_approx(ahead, to_cross):
		if cross > 0:
			return INF
	elif ahead < to_cross:
		return INF
	var meeting := car.global_position + ahead * forward
	if not car.plaza.street_center(meeting).is_finite():
		return INF
	var exit := _exit_axis(car, meeting, forward)
	var other_exit := _exit_axis(other, meeting, heading)
	if exit.dot(other_exit) < .98 or maxf(exit.dot(forward), other_exit.dot(heading)) < .98:
		return INF
	if facing < .5 and exit.dot(forward) < .98:
		return INF
	var crossing := HALF if facing >= .5 else other.length * .5
	return maxf(0, ahead - car.length * .5 - car.center_offset - crossing - Vehicle.FOLLOW_GAP)


## At a sharp uphill merge, a truck already entering clears first. The assigned
## booth can change the remaining route length well beyond this junction.
static func _turning_room(
	car: Vehicle, other: Vehicle, forward: Vector3, heading: Vector3
) -> float:
	var offset := other.global_position - car.global_position
	if offset.length_squared() > 24. * 24. or absf(offset.y) > MAX_RISE:
		return INF
	var center: Vector3 = car.plaza.street_center(car.global_position + offset * .5)
	if not center.is_finite() or (center - car.global_position).dot(forward) <= 0:
		return INF
	var exit := _outgoing(car, center)
	if exit.dot(_outgoing(other, center)) < .98:
		return INF
	var cross := forward.cross(heading).y
	var ahead := offset.cross(heading).y / cross
	var theirs := offset.cross(forward).y / cross
	# The through lane wins a close call. Once the turn has a full
	# bumper gap of lead, keep the through truck short of the bend.
	if exit.dot(forward) >= .9:
		if ahead > theirs + Vehicle.FOLLOW_GAP:
			return maxf(0., ahead - car.length * .5 - HALF - Vehicle.FOLLOW_GAP)
		return INF
	if exit.dot(heading) < .9 or theirs > ahead + Vehicle.FOLLOW_GAP:
		return INF
	return _path_room(car, other.position, other.length * .5 + Vehicle.FOLLOW_WIDTH * .5)


static func _outgoing(car: Vehicle, center: Vector3) -> Vector3:
	var parent := car.get_parent_node_3d()
	var inside := false
	for point in car.path:
		var offset := parent.to_global(point) - center
		offset.y = 0
		if offset.length_squared() < 4 * HALF * HALF:
			inside = true
		elif inside:
			return offset.normalized()
	return Vector3.ZERO


## Check that the two approaches actually join the same through street.
## Rounded paths have different sample points even along the shared leg.
static func _exit_axis(car: Vehicle, meeting: Vector3, approach: Vector3) -> Vector3:
	var parent := car.get_parent_node_3d()
	for point in car.path:
		var offset := parent.to_global(point) - meeting
		offset.y = 0
		if offset.dot(approach) > 0 and offset.length_squared() >= 4 * HALF * HALF:
			return offset.normalized()
	return Vector3.ZERO


## A driver who already turned through the shared uphill junction must clear
## it before new arrivals enter. On approach, leave room for the tail swing
## of a long rigid truck. The caller measures stopping distance to its body.
static func yield_at_bend(
	inbound: bool, front: Vector3, forward: Vector3, other: Vehicle, heading: Vector3
) -> bool:
	const REACH := 18.
	if not inbound and (other.length <= LONG_RIGID or other.trailer):
		return false
	var center: Vector3 = other.plaza.street_center(other.global_position)
	if not center.is_finite() or front.distance_to(center) >= REACH:
		return false
	var facing := forward.dot(heading)
	if inbound:
		return absf(facing) < .85 and (center - other.global_position).dot(heading) < 0
	return (center - front).dot(forward) > 0. and facing < -.3


## The front of a long rigid can already be entering while its centre
## is still outside the junction. Stop short of its swept turn until the
## tail follows it into the opposing lane.
static func bend_room(
	front: Vector3, forward: Vector3, truck: Vehicle, nose: Vector3, heading: Vector3
) -> float:
	if truck.trailer or truck.length <= LONG_RIGID:
		return INF
	var facing := forward.dot(heading)
	if facing >= -.3 or facing <= -.95:
		return INF
	var center: Vector3 = truck.plaza.street_center(nose)
	if not center.is_finite() or center.distance_to(front) >= 18.:
		return INF
	var ahead := (center - front).dot(forward)
	if ahead <= 0 or (nose - center).dot(heading) > truck.length:
		return INF
	return maxf(0., ahead - HALF)


## A rigid vehicle's nose can leave the junction before its rear clears the
## incoming lane. Hold the arrival at the near edge until the tail passes.
## Long arrivals use bend_room instead so both drivers never wait for each other.
static func tail_room(
	front: Vector3,
	forward: Vector3,
	truck: Vehicle,
	nose: Vector3,
	tail: Vector3,
	heading: Vector3,
	incoming_length := INF
) -> float:
	var facing := forward.dot(heading)
	if truck.trailer or facing >= -.3:
		return INF
	# A short departure can cross the incoming lane obliquely before
	# its centre reaches the junction. Leave the bumper gap on entry.
	if truck.length <= Vehicle.TURN_RADIUS * 2.:
		if incoming_length > LONG_RIGID or truck.length > LONG_RIGID or facing <= -.85:
			return INF
		var crossing: Vector3 = truck.plaza.street_center(front)
		if not crossing.is_finite():
			return INF
		var gap := (crossing - front).dot(forward)
		var reach := HALF + Vehicle.FOLLOW_GAP
		if (
			gap < HALF
			or (front - crossing).dot(heading) < 3.
			or (crossing - nose).dot(heading) > reach
		):
			return INF
		# The two cars move in the same tick. Allow the rear to clear
		# the gap before releasing the approaching driver.
		if (
			(tail - crossing).dot(heading) > reach + Vehicle.FOLLOW_GAP
			or tail.distance_to(crossing) > 18.
		):
			return INF
		return maxf(0., gap - reach)
	var center: Vector3 = truck.plaza.street_center(nose)
	if not center.is_finite():
		return INF
	var ahead := (center - front).dot(forward)
	if ahead <= 0. or ahead >= 13. or (center - tail).dot(heading) <= -3.:
		return INF
	return maxf(0., ahead - HALF - Vehicle.FOLLOW_GAP)


## For approaches to the same terminal, compare distance left to the booth.
## A car already rounding a short bend can be across the follower's route
## before their headings align. Trace the route instead of the current tangent.
static func inbound_room(car: Vehicle, other: Vehicle) -> float:
	if car.trailer and not other.trailer and car.road_traffic.signals.has(car.road_site):
		return _committed_merge(car, other)
	if car.trailer or other.trailer or car.path.size() < 3 or other.path.size() < 3:
		return INF
	if car.position.distance_squared_to(other.position) > 24. * 24.:
		return INF
	var fwd := car.transform.basis.z.normalized()
	var other_fwd := other.transform.basis.z.normalized()
	if fwd.dot(other_fwd) >= Vehicle.SAME_WAY:
		# A short bend can point a turning truck down the follower's
		# lane for one step, before it clears the merge sideways.
		if other.length < LONG_RIGID or not _turns_across(other, fwd):
			return INF
	# Different reader routes can have different lengths beyond the same bend.
	# A driver still approaching the leader's segment must stay behind it.
	if car.uphill_queue and other.uphill_queue and car.road_site == other.road_site:
		if _follows_segment(other, car):
			return INF
		if _follows_segment(car, other):
			return _path_room(car, other.position, other.length * .5 + Vehicle.FOLLOW_GAP)
	var mine := _remaining(car)
	var theirs := _remaining(other)
	if mine < theirs or (mine == theirs and car.position < other.position):
		return INF
	var margin := Vehicle.FOLLOW_WIDTH * .5
	# Opposing front corners sweep a wider arc than the bumper centre.
	if fwd.dot(other_fwd) < 0. and not car.model.is_empty():
		var width: float = VehicleData.VARIANTS[car.model].size.x * car.scale.x
		margin += (Vector2(car.length, width).length() - car.length) * .5
		if (
			other.length > Vehicle.TURN_RADIUS
			and car.length > Vehicle.TURN_RADIUS
			and not other.model.is_empty()
		):
			var adjacent: float = VehicleData.VARIANTS[other.model].size.x * other.scale.x
			margin += adjacent * .5
		if car.trial_opposing_gap:
			margin += Vehicle.FOLLOW_GAP
	# Once the truck straightens across the approach its normal body clearance
	# is enough. Reserving another half-length can hold a follower past boarding.
	if (
		other.length >= LONG_RIGID
		and fwd.dot(other_fwd) < 0.
		and (not car.trial_turn_clearance or _turns_across(other, other_fwd))
	):
		# Leave space for the opposing cab to swing across the lane before the truck turns.
		margin += other.length * .5
	return _path_room(car, other.position, other.length * .5 + margin)


static func _follows_segment(car: Vehicle, ahead: Vehicle) -> bool:
	var index := car.path.find(ahead.path[0], 1)
	return index > 0 and index + 1 < car.path.size() and car.path[index + 1] == ahead.path[1]


## A side street driver who already crossed the edge of the lane
## must finish the turn before the approaching tractor passes.
static func _committed_merge(rig: Vehicle, car: Vehicle) -> float:
	var axis := rig.transform.basis.z.normalized()
	var heading := car.transform.basis.z.normalized()
	if (
		rig.uphill_queue
		and car.uphill_queue
		and 0. < axis.dot(heading)
		and axis.dot(heading) < Vehicle.SAME_WAY
	):
		var clearance := _queued_tail(rig, car, axis, heading)
		if clearance < INF:
			return clearance
	if absf(axis.dot(heading)) >= Vehicle.SAME_WAY:
		return INF
	var nose := car.position + heading * (car.length * .5 + car.center_offset)
	var front := rig.position + axis * (rig.length * .5 + rig.center_offset)
	var delta := nose - front
	var along := delta.dot(axis)
	if along <= 0. or along > 2. * LOOK_AHEAD or absf(delta.y) > MAX_RISE:
		return INF
	var right := axis.cross(Vector3.UP)
	var a := delta.dot(right)
	var b := (delta - heading * car.length).dot(right)
	if minf(a, b) > Vehicle.FOLLOW_WIDTH or maxf(a, b) < -Vehicle.FOLLOW_WIDTH:
		return INF
	return maxf(0., along - Vehicle.TURN_RADIUS)


## After the trailer clears the current heading its tail can still
## occupy the street the following truck is about to turn onto.
static func trailer_room(car: Vehicle, rig: Vehicle) -> float:
	if (
		car.length < LONG_RIGID
		and not car.uphill_queue
		and not car.road_traffic.signals.has(car.road_site)
	):
		return INF
	if car.path.size() < 3 or rig.path.size() < 3:
		return INF
	var tail := car.get_parent_node_3d().to_local(rig.tail_position())
	if (
		minf(tail.distance_squared_to(car.position), rig.position.distance_squared_to(car.position))
		> 4 * LOOK_AHEAD * LOOK_AHEAD
	):
		return INF
	if car.road_traffic.signals.has(car.road_site):
		if _committed_merge(rig, car) < INF:
			return INF
		var axis := rig.transform.basis.z.normalized()
		var front := rig.position + axis * (rig.length * .5 + rig.center_offset)
		var to_car := car.position - front
		if to_car.dot(axis) > -rig.length and absf(to_car.y) <= MAX_RISE:
			if car.uphill_queue and rig.uphill_queue:
				var limit := _turning_rig_limit(car, rig, axis, front)
				if limit < INF:
					return limit
			var lead := front + axis * Vehicle.TURN_RADIUS
			var gap := Vehicle.FOLLOW_WIDTH + Vehicle.FOLLOW_GAP
			var crossing := _path_room(car, lead, gap)
			if (
				crossing < INF
				and absf(axis.dot(car.transform.basis.z.normalized())) < Vehicle.SAME_WAY
			):
				return minf(crossing, _path_room(car, front, gap))
	if _remaining(car) <= _remaining(rig):
		return INF
	var margin := Vehicle.FOLLOW_WIDTH + Vehicle.FOLLOW_GAP
	return minf(_path_room(car, tail, margin), _path_room(car, rig.position, rig.length * .5))


static func _path_room(car: Vehicle, obstacle: Vector3, radius: float) -> float:
	var gap := car.length * .5 + radius
	var from := car.position
	var distance := 0.
	for to in car.path:
		var nearest := Geometry3D.get_closest_point_to_segment(obstacle, from, to)
		var clearance := gap * gap - nearest.distance_squared_to(obstacle)
		if clearance > 0.:
			return maxf(0., distance + from.distance_to(nearest) - sqrt(clearance))
		distance += from.distance_to(to)
		if distance > 22.:
			break
		from = to
	return INF


static func _remaining(car: Vehicle) -> float:
	var prev := car.position
	var remaining := 0.
	for i in car.path.size() - 2:
		remaining += prev.distance_to(car.path[i])
		prev = car.path[i]
	return remaining


## A long body swings its tail into the opposing lane as it turns.
## Let a car already alongside clear the rear before steering across.
static func wait_for_passing_car(
	truck: Vehicle, car: Vehicle, forward: Vector3, heading: Vector3
) -> bool:
	if truck.trailer or car.trailer or truck.length <= LONG_RIGID or forward.dot(heading) >= -.85:
		return false
	var offset := car.global_position - truck.global_position
	if offset.length_squared() >= truck.length * truck.length or absf(offset.y) > MAX_RISE:
		return false
	return offset.dot(forward) > -truck.length * .5 and _turns_across(truck, forward)


static func _turns_across(truck: Vehicle, forward: Vector3) -> bool:
	for point in truck.path:
		var delta := point - truck.position
		delta.y = 0
		if delta.length_squared() >= truck.length * truck.length * .25:
			return delta.normalized().dot(forward) < Vehicle.SAME_WAY
	return false


## A turn can hide the leading vehicle from straight-line following.
## Locate it on the same approach before the paths split at the booths.
static func follow_room(car: Vehicle, other: Vehicle, departing := false) -> float:
	if departing and car.road_site != other.road_site:
		return INF
	if (
		not departing
		and car.trailer
		and not other.trailer
		and car.road_traffic.signals.has(car.road_site)
	):
		return _committed_merge(car, other)
	if car.trailer or other.trailer or car.path.size() < 3 or other.path.size() < 3:
		return INF
	if car.position.distance_squared_to(other.position) > 24. * 24.:
		return INF
	if not departing and not car.plaza.street_center(other.global_position).is_finite():
		return INF
	var axis := other.basis.z.normalized()
	var alignment := car.basis.z.normalized().dot(axis)
	if alignment > .95:
		return INF
	# Different exits can split just after a common street. Leave room for the
	# rear corner while the leading car turns back across the follower's path.
	if departing and alignment < 0.:
		var passed := other.position - car.path[0]
		if (
			passed.dot(axis) > 0.
			and passed.length() < other.length + Vehicle.FOLLOW_GAP
			and passed.cross(axis).length() < Vehicle.FOLLOW_WIDTH
		):
			return _path_room(car, other.position, other.length * .5)
	var from := car.position
	var distance := 0.
	for point in car.path:
		var nearest := Geometry3D.get_closest_point_to_segment(other.position, from, point)
		if point == other.path[0] and nearest.distance_squared_to(other.position) < .01:
			var ahead := distance + from.distance_to(nearest)
			if ahead <= 0.:
				return INF
			return maxf(0., ahead - (car.length + other.length) * .5 - Vehicle.FOLLOW_GAP)
		distance += from.distance_to(point)
		if distance > 24.:
			break
		from = point
	return INF


## When two cars leave different lanes, the one farther from the turn yields.
## Preserve the existing priority for long trucks and articulated rigs.
static func exit_width(car: Vehicle, other: Vehicle, forward: Vector3, heading: Vector3) -> float:
	if car.trailer or other.trailer:
		return 0.
	# The shorter exit can end alongside a turn taken by a different convoy.
	# Let the turning vehicle clear the final approach before driving past.
	if (
		car.bend_site
		and car.bend_site == other.bend_site
		and not car.path.is_empty()
		and car.position.distance_to(car.path[-1]) < LOOK_AHEAD
		and absf(forward.dot(heading)) < .55
		and (other.position - car.position).dot(forward) > 0.
	):
		return Vehicle.FOLLOW_WIDTH + 1.
	if (
		car.exit_site
		and car.exit_site == other.exit_site
		and maxf(car.length, other.length) < LONG_RIGID
		and absf(forward.dot(heading)) < .55
	):
		var offset := other.position - car.position
		if offset.dot(forward) > maxf(0., -offset.dot(heading)):
			return Vehicle.FOLLOW_WIDTH + 1.
	if car.length >= other.length:
		return 0.
	if car.exit_site and car.exit_site == other.exit_site and other.length >= LONG_RIGID:
		if not other.model.is_empty():
			var size: Vector3 = VehicleData.VARIANTS[other.model].size
			return Vehicle.FOLLOW_WIDTH + size.x * other.scale.x * .5
		return Vehicle.FOLLOW_WIDTH + 1.
	if car.trial_merge and other.trial_merge and other.length > Vehicle.TURN_RADIUS * 2.:
		return Vehicle.FOLLOW_WIDTH + 1.
	return 0.


## A departing driver can cross the inbound lane before the other driver is in
## front of its bumper. Hold outside the crossing while both approach it.
static func crossing_room(car: Vehicle, other: Vehicle) -> float:
	# Allow for both bodies and the sweep of their corners through the turn.
	const SWEEP := 3.5
	if not car.bend_site and (not car.exit_site or not car.exit_site.trial_inbound_merge):
		return INF
	if (
		car.bend_site
		and car.trailer
		and other.trial_opposing_gap
		and car.road_site == other.road_site
	):
		return 0. if _wait_before_turn(car, other) else INF
	if car.trailer or other.trailer or car.road_site != other.road_site:
		return INF
	var offset := other.position - car.position
	if offset.length_squared() > 4 * LOOK_AHEAD * LOOK_AHEAD or absf(offset.y) > MAX_RISE:
		return INF
	var plan := (car.bend_site if car.bend_site else car.exit_site).street_plan
	var near_lane := (
		car.bend_site
		and not other.path.is_empty()
		and (other.path.size() == 1 or other.position.distance_to(other.path[-2]) <= LOOK_AHEAD)
	)
	if not plan or (not _near_crossing(plan, car.position) and not near_lane):
		return INF
	# The box truck's corners sweep beyond the centre line of its lane.
	var wide := car.bend_site != null and car.length >= LONG_RIGID
	var reach := Vehicle.FOLLOW_WIDTH + Vehicle.FOLLOW_GAP if wide else SWEEP
	var start := car.position
	var travelled := 0.
	for point in car.path:
		var from := other.position
		var distance := 0.
		for to in other.path:
			var near := Geometry3D.get_closest_points_between_segments(start, point, from, to)
			if near[0].distance_squared_to(near[1]) < reach * reach:
				var here := travelled + start.distance_to(near[0])
				var there := distance + from.distance_to(near[1])
				var gap := (car.length + other.length) * .5 + Vehicle.FOLLOW_GAP
				var at_square := (
					car.bend_site
					and not car.bend_site.road_main_a.is_empty()
					and car.position.distance_to(car.bend_site.road_main_a[-1]) < LOOK_AHEAD
				)
				var folded := car.exit_site != null and car.exit_site.trial_exit_fold
				if folded:
					gap += Vehicle.FOLLOW_WIDTH + Vehicle.FOLLOW_GAP
				elif at_square or wide:
					gap += Vehicle.FOLLOW_GAP
				if here > car.length * .5 and there <= here + gap:
					var stop := car.length * .5 + Vehicle.FOLLOW_GAP + Vehicle.FOLLOW_WIDTH
					if at_square or folded:
						stop += Vehicle.FOLLOW_GAP
					return maxf(0., here - stop)
				return INF
			distance += from.distance_to(to)
			if distance > LOOK_AHEAD:
				break
			from = to
		travelled += start.distance_to(point)
		if travelled > LOOK_AHEAD:
			break
		start = point
	return INF


static func _near_crossing(plan: StreetPlan, pos: Vector3) -> bool:
	for center in plan.nodes:
		if center.distance_squared_to(pos) <= LOOK_AHEAD * LOOK_AHEAD:
			return true
	return false


## A short departure waits outside the swept rear corner of a turning rigid.
## Release once the lanes run parallel. Trucks use the existing crossing order.
static func rigid_turn_room(
	car: Vehicle, truck: Vehicle, forward: Vector3, heading: Vector3
) -> float:
	if (
		car.trailer
		or truck.trailer
		or car.road_site != truck.road_site
		or truck.length < LONG_RIGID
		or car.length >= LONG_RIGID
	):
		return INF
	var facing := forward.dot(heading)
	var offset := truck.position - car.position
	var ahead := offset.dot(forward)
	# Include the distance to the approaching bumper before the two centres
	# enter the bend. One more full tick can put a stopped SUV in its sweep.
	var reach := 30. + truck.length * .5
	if facing <= -.97 or facing >= .5 or ahead <= 0. or offset.length_squared() >= reach * reach:
		return INF
	# Add 15% of body length for overhang as the truck pivots.
	return maxf(0., ahead - truck.length * .65 - car.length * .5 - Vehicle.FOLLOW_GAP)


## Inbound rigid trucks must leave room for a departing trailer cutting inside.
static func meets_trailer(car: Vehicle, rig: Vehicle, forward: Vector3, heading: Vector3) -> bool:
	return (
		rig.exit_site != null
		and rig.exit_site.trial_exit_fold
		and not car.trailer
		and car.road_site == rig.road_site
		and car.length >= LONG_RIGID
		and forward.dot(heading) < -.5
	)


## At a compact reader the next driver can reach the swinging rear bumper
## before the parking callback. Reserve the turn on both sides of that callback.
static func parking_room(
	plaza: RefCounted, other: Vehicle, front: Vector3, heading: Vector3, tail: Vector3
) -> float:
	var pivot := (
		other.get_parent_node_3d().to_global(other.path[0])
		if other.entering_lot
		else other.global_position
	)
	var back: Vector3 = pivot - plaza.square_frame.basis.transposed().z * (other.length * .5)
	var room := BoothAisleReservations.crossing_room(
		front, heading, back, pivot, Vehicle.FOLLOW_WIDTH + 1.5
	)
	if (
		other.global_position.distance_squared_to(pivot)
		<= Vehicle.FOLLOW_WIDTH * Vehicle.FOLLOW_WIDTH
	):
		room = minf(
			room,
			BoothAisleReservations.crossing_room(
				front, heading, tail, back, Vehicle.FOLLOW_WIDTH + 1.5
			)
		)
	return room


## Extend the rear edge along the reader aisle as the trailer straightens.
static func parking_sweep(
	car: Vehicle, rig: Vehicle, front: Vector3, heading: Vector3, tail: Vector3, parking: bool
) -> float:
	if not parking and not (rig.entering_lot and rig.path.size() == 1):
		return INF
	var axis := heading
	if car.path.size() > 1:
		axis = (car.get_parent_node_3d().global_basis * (car.path[-1] - car.path[-2])).normalized()
	var pivot := (
		rig.get_parent_node_3d().to_global(rig.path[0]) if rig.entering_lot else rig.global_position
	)
	var sweep := tail + axis * (pivot - tail).dot(axis)
	return maxf(
		0., BoothAisleReservations.crossing_room(front, heading, tail, sweep) - Vehicle.FOLLOW_WIDTH
	)


## Only hold before the first of two reversing bends. A driver inside
## the narrow connector must be free to finish the second turn.
static func connector_room(car: Vehicle, rig: Vehicle) -> float:
	if (
		car.path.size() < 4
		or rig.path.size() < 4
		or car.position.distance_squared_to(rig.position) > 60. * 60.
	):
		return INF
	var forward := car.basis.z.normalized()
	var previous := car.position
	var travel := 0.
	for i in car.path.size():
		var point := car.path[i]
		var span := previous.distance_to(point)
		if travel > 2. * LOOK_AHEAD:
			break
		var direction := previous.direction_to(point)
		if (
			span > .1
			and direction.dot(forward) < -.45
			and _returns_after_bend(car.path, i, forward)
		):
			if _shares_connector(rig, previous, direction):
				return maxf(
					0., travel - car.length * .5 - 2. * Vehicle.TURN_RADIUS - Vehicle.FOLLOW_GAP
				)
		travel += span
		previous = point
	return INF


static func _shares_connector(rig: Vehicle, start: Vector3, direction: Vector3) -> bool:
	var end := start + direction * (LOOK_AHEAD + Vehicle.TURN_RADIUS)
	var tail := rig.get_parent_node_3d().to_local(rig.tail_position())
	var overlap := Geometry3D.get_closest_points_between_segments(start, end, tail, rig.position)
	if overlap[0].distance_to(overlap[1]) < 7.:
		return true
	var from := rig.position
	var distance := 0.
	for to in rig.path:
		if distance > 60.:
			break
		if from.distance_to(to) > 2. and from.direction_to(to).dot(direction) < -.94:
			var pair := Geometry3D.get_closest_points_between_segments(start, end, from, to)
			if pair[0].distance_to(pair[1]) < Vehicle.TURN_RADIUS:
				return true
		distance += from.distance_to(to)
		from = to
	return false


static func _returns_after_bend(path: PackedVector3Array, i: int, forward: Vector3) -> bool:
	if i == 0:
		return false
	var start := path[i - 1]
	for j in range(i, path.size()):
		var previous := path[j - 1]
		if previous.distance_squared_to(start) > 40. * 40.:
			break
		if previous.distance_to(path[j]) > 2. and previous.direction_to(path[j]).dot(forward) > .95:
			return true
	return false


## A vehicle turning across its follower can leave the forward bumper check.
## Prevent body overlap without increasing the usual straight-road gap.
static func bend_gap(car: Vehicle, ahead: Vehicle, forward: Vector3, heading: Vector3) -> float:
	if car.trailer or ahead.trailer or forward.dot(heading) >= Vehicle.SAME_WAY:
		return INF
	var gap := (car.length + ahead.length) * .5
	# Leave space for the outside corner of the leader as its rear swings across.
	if car.bend_site and car.bend_site.trial_ticket_curve:
		gap += Vehicle.FOLLOW_GAP * .5
	return maxf(0., car.position.distance_to(ahead.position) - gap)


## Before committing a trailer to a tight bend, let oncoming traffic clear
## the inside lane. Look along the departing road, not behind the tractor.
static func _wait_before_turn(rig: Vehicle, incoming: Vehicle) -> bool:
	const APPROACH := 55.
	const CORNER := 10.
	if incoming.trailer or rig.path.size() < 2 or rig.position.distance_to(rig.path[0]) >= CORNER:
		return false
	var forward := rig.basis.z.normalized()
	var turn := rig.path[0]
	var offset := incoming.position - turn
	var along := offset.dot(forward)
	if along <= -8. or along >= 2. * CORNER or offset.length() >= APPROACH:
		return false
	for point in rig.path:
		var direction := point - turn
		if direction.length() < CORNER:
			continue
		return (
			direction.normalized().dot(forward) < .5
			# The opposite turn sweeps away from the oncoming lane.
			and forward.cross(direction).y > 0.
			and offset.dot(direction) > 0.
			and _path_room(incoming, turn, CORNER * .5) < APPROACH
		)
	return false


## Booth routes can round the same bend with different waypoints. Only
## the car on the straight yields. A longer vehicle can swing back across
## its approach even before the two centerlines meet.
static func approaching_turn(
	car: Vehicle, other: Vehicle, forward: Vector3, heading: Vector3
) -> bool:
	var approach := car.path[1] - car.path[0]
	if (
		approach.length() < Vehicle.TURN_RADIUS
		or approach.normalized().dot(forward) < Vehicle.SAME_WAY
	):
		return false
	var remaining := car.position.distance_to(car.path[0])
	if remaining > Vehicle.TURN_RADIUS:
		return false
	var distance := car.path[1].distance_to(other.position)
	if (
		distance < Vehicle.FOLLOW_WIDTH
		and other.path[0].distance_to(other.position) > Vehicle.TURN_RADIUS
	):
		return true
	if other.length > Vehicle.TURN_RADIUS * 2.0 and remaining < Vehicle.FOLLOW_GAP:
		return distance <= other.length
	return (
		distance <= Vehicle.TURN_RADIUS and other.length > car.length and forward.dot(heading) < 0.0
	)


## Different booth destinations change the remaining waypoint count.
## Look for the leader doubling back over the end of our next straight,
## while we still have space to yield before the rounded part of the turn.
static func approaching_shared_bend(
	car: Vehicle, other: Vehicle, forward: Vector3, heading: Vector3
) -> bool:
	return (
		forward.dot(heading) < 0.0
		and car.position.distance_to(car.path[0]) <= Vehicle.TURN_RADIUS
		and car.path[0].distance_to(car.path[1]) >= Vehicle.TURN_RADIUS
		and car.path[1].distance_to(other.path[0]) <= Vehicle.TURN_RADIUS
		and car.path.find(other.path[0], 1) > 0
	)


## A tractor leaving the span must wait for the full width of a turning leader.
static func on_span_exit(
	site: MapData.Town, other: MapData.Town, front: Vector3, heading: Vector3
) -> bool:
	if not site or other != site:
		return false
	var along := (front - site.shore).dot(site.dock_dir)
	return (
		absf(along - Layout.RAMP_HINGE_U) <= 2. * Vehicle.TURN_RADIUS
		and heading.dot(site.dock_dir) < -.95
	)


## The lanes converge at the transfer span. Keep the dispatch gap along
## the slip axis even while the next driver is still pointing diagonally.
static func ramp_room(site: MapData.Town, front: Vector3, tail: Vector3) -> float:
	var along := (front - site.shore).dot(site.dock_dir)
	if along < SlipRamp.TIP_U or along > SlipRamp.TOE_U + 2. * Vehicle.TURN_RADIUS:
		return INF
	# Trial only the outer slip whose deck lanes converge here.
	var across := (front - site.shore).dot(site.lateral())
	if absf(across + Layout.SLIP_SPACING) >= Layout.SLIP_SPACING * .5:
		return INF
	var gap := front - tail
	if absf(gap.dot(site.lateral())) >= Layout.SLIP_SPACING * .5:
		return INF
	return maxf(0., gap.dot(site.dock_dir) - Vehicle.FOLLOW_GAP)


## Check the next turn radius along the road in the same frame as the bumpers.
static func straight_ahead(car: Vehicle, forward: Vector3) -> bool:
	var last := car.global_position
	var distance := 0.0
	var parent := car.get_parent_node_3d()
	var frame := parent.global_transform if parent else Transform3D.IDENTITY
	for point in car.path:
		var target := frame * point
		var d := target - last
		if d.normalized().dot(forward) < 0.95:
			return false
		distance += d.length()
		if distance >= Vehicle.TURN_RADIUS:
			return true
		last = target
	return false


## Ease through the shortened apron before joining the uphill queue.
static func approach_step(site: MapData.Town, at: Vector3, step: float) -> float:
	if site and site.trial_ticket_curve and not site.road_main_a.is_empty():
		if (
			at.distance_squared_to(site.road_main_a[-1])
			< 4. * Vehicle.TURN_RADIUS * Vehicle.TURN_RADIUS
		):
			return step * .8
	return step


## A long trailer cuts across the inside of a merge before its wheels straighten.
## Reserve the bend when the cab is turning onto the approaching driver's road.
static func _turning_rig_limit(car: Vehicle, rig: Vehicle, axis: Vector3, front: Vector3) -> float:
	var heading := car.basis.z.normalized()
	if absf(heading.dot(axis)) >= Vehicle.SAME_WAY:
		return INF
	var previous := rig.position
	for point in rig.path:
		if (previous - front).dot(axis) > LOOK_AHEAD:
			break
		if previous.direction_to(point).dot(heading) > .98:
			var delta := previous - car.position
			if (
				delta.dot(heading) > 0.
				and absf(delta.dot(heading.cross(Vector3.UP))) < Vehicle.FOLLOW_WIDTH
			):
				return _path_room(car, previous, Vehicle.TURN_RADIUS + Vehicle.FOLLOW_GAP)
		previous = point
	return INF


## On the curved approach, check the car's rear bumper against the cab's next
## turn, even when the current straight tangent misses it.
static func _queued_tail(rig: Vehicle, car: Vehicle, axis: Vector3, heading: Vector3) -> float:
	var rear := car.position - heading * (car.length * .5 - car.center_offset)
	var delta := rear - rig.position
	if delta.dot(axis) <= 0. or delta.length_squared() > LOOK_AHEAD * LOOK_AHEAD:
		return INF
	var previous := rig.position
	var distance := 0.
	for point in rig.path:
		var nearest := Geometry3D.get_closest_point_to_segment(rear, previous, point)
		if nearest.distance_squared_to(rear) < Vehicle.FOLLOW_WIDTH * Vehicle.FOLLOW_WIDTH:
			var nose := rig.length * .5 + rig.center_offset
			return maxf(0., distance + previous.distance_to(nearest) - nose - Vehicle.FOLLOW_GAP)
		distance += previous.distance_to(point)
		if distance > LOOK_AHEAD:
			break
		previous = point
	return INF
