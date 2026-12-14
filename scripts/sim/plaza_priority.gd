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
