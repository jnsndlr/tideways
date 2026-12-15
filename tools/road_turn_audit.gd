extends RefCounted
## Report heading changes over 120 degrees within one rigid vehicle turn
## radius. The approach and exit legs can be long. Only the distance between
## the first and last change of heading counts against the radius.


class Bend:
	var index: int
	var distance: float
	var angle: float

	func _init(point: int, travelled: float, change: float) -> void:
		index = point
		distance = travelled
		angle = change


static func reversals(path: PackedVector3Array) -> Array[int]:
	var sites: Array[int] = []
	var distance := 0.0
	var heading := Vector2.ZERO
	var pivot := 0
	var bends: Array[Bend] = []
	for i in range(1, path.size()):
		var delta := path[i] - path[pivot]
		var leg := Vector2(delta.x, delta.z)
		if leg.length() <= .001:
			continue
		if heading != Vector2.ZERO:
			var angle := heading.angle_to(leg)
			if absf(angle) > .00001:
				bends.append(Bend.new(pivot, distance, angle))
		heading = leg
		distance += leg.length()
		pivot = i
	var previous_end := -1
	var peak := 0.0
	for start in bends.size():
		var sweep := 0.0
		var end := start
		for j in range(start, bends.size()):
			if (
				bends[j].distance - bends[start].distance > Vehicle.TURN_RADIUS
				or sweep * bends[j].angle < 0
			):
				break
			sweep += bends[j].angle
			end = j
		if absf(sweep) <= deg_to_rad(120.) + .00001:
			continue
		# Overlapping windows describe one bend. Locate its steepest
		# window by the waypoint at half the accumulated heading change.
		if start > previous_end:
			sites.append(-1)
			peak = 0.
		previous_end = end
		if absf(sweep) > peak:
			peak = absf(sweep)
			for j in range(start, end + 1):
				sweep -= bends[j].angle
				if absf(sweep) <= peak * .5:
					sites[-1] = bends[j].index
					break
	return sites
