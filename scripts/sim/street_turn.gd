extends RefCounted
## A sharp turn at the square can make the right lane cross itself.
## Splice out only a short loop at street level, keeping both endpoints.

const LANE_OFFSET := MapData.Town.Fork.LANE_OFFSET
const MAX_LOOP := 30.0
const HEIGHT_TOLERANCE := 1.0


## Offsets a centre-line path onto the right-hand lane.
static func keep_right(pts: PackedVector3Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	var last_dir := Vector3.FORWARD
	for i in pts.size():
		var d := pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]
		d.y = 0.0
		if d.length_squared() > 0.0001:
			last_dir = d.normalized()
		out.append(pts[i] + last_dir.cross(Vector3.UP) * LANE_OFFSET)
	return out


## On the folded approach shift long bodies up to 84 cm right, tapering
## back to the reader alignment at the square. Ease the first bend only.
static func allow_truck_swing(line: PackedVector3Array, square: Vector3) -> void:
	const TAPER_END := 32.
	var offset := keep_right(line)
	for i in range(1, line.size() - 1):
		var reach := line[i].distance_to(square)
		line[i] += (offset[i] - line[i]) * .35 * smoothstep(16., TAPER_END, reach)
	var source := line.duplicate()
	for i in range(1, source.size() - 1):
		var reach := source[i].distance_to(square)
		if reach <= TAPER_END or reach >= StreetPlan.BLOCK_DEEP:
			continue
		var before := _turn_sample(source, i, -1)
		var after := _turn_sample(source, i, 1)
		var middle := before.lerp(after, .5)
		# Ease the pivot without pushing the inside rear wheel off the gravel.
		var curve := smoothstep(0., 2., source[i].distance_to(middle))
		line[i] = source[i].lerp(middle, .23) - (offset[i] - source[i]) * .22 * curve


## Dense waypoints around a splice need the same steering distance as a long street.
static func _turn_sample(line: PackedVector3Array, i: int, direction: int) -> Vector3:
	var j := i + direction
	while j > 0 and j < line.size() - 1 and line[i].distance_to(line[j]) < Vehicle.TURN_RADIUS:
		j += direction
	return line[i].move_toward(line[j], Vehicle.TURN_RADIUS)


static func trim(path: PackedVector3Array) -> PackedVector3Array:
	var result := PackedVector3Array()
	for point in path:
		if result.size() >= 3:
			_join_turn(result, point)
		result.append(point)
	return result


static func _join_turn(path: PackedVector3Array, point: Vector3) -> void:
	var start := path[-1]
	var distance := 0.0
	for j in range(path.size() - 2, 0, -1):
		var end := path[j]
		var previous := path[j - 1]
		distance += end.distance_to(path[j + 1])
		if distance >= MAX_LOOP:
			return
		var hit = Geometry2D.segment_intersects_segment(
			_xz(start), _xz(point), _xz(previous), _xz(end)
		)
		if hit == null:
			continue
		var join := _at_height(start, point, hit)
		var approach := _at_height(previous, end, hit)
		if absf(join.y - approach.y) > HEIGHT_TOLERANCE:
			continue
		if distance + join.distance_to(start) + approach.distance_to(end) > MAX_LOOP:
			continue
		path.resize(j)
		if not previous.is_equal_approx(join) and not point.is_equal_approx(join):
			path.append(join)
		return


static func _xz(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


static func _at_height(a: Vector3, b: Vector3, hit: Vector2) -> Vector3:
	var fraction := _xz(a).distance_to(hit) / _xz(a).distance_to(_xz(b))
	return a.lerp(b, fraction)


## Leave room for the rear overhang on the outside of an acute turn.
## Move only newly spliced corners a little toward the inside of the lane.
static func ease_join(original: PackedVector3Array, line: PackedVector3Array) -> void:
	for i in range(1, line.size() - 1):
		if original.has(line[i]):
			continue
		var a := line[i - 1] - line[i]
		var b := line[i + 1] - line[i]
		if a.normalized().dot(b.normalized()) <= 0.:
			continue
		var inside := (a.normalized() + b.normalized()).normalized()
		line[i] += inside * minf(.8, minf(a.length(), b.length()) * .25)


## A right-lane offset can fold across itself inside a single car width.
## Check the two short links at the splice, leaving other turns alone.
static func trim_fold(line: PackedVector3Array) -> PackedVector3Array:
	for i in range(1, line.size() - 3):
		if line[i].distance_to(line[i + 1]) >= 1. or line[i + 1].distance_to(line[i + 2]) >= 1.:
			continue
		var bend := trim(line.slice(i - 1, i + 4))
		if bend.size() == 3 and bend[0] == line[i - 1] and bend[-1] == line[i + 3]:
			return line.slice(0, i - 1) + bend + line.slice(i + 4)
	return line


## The waypoints with each corner (the start included) eased into a curve, so the
## vehicle steers round it instead of pivoting on the spot. The end point is kept.
static func rounded(
	position: Vector3, points: PackedVector3Array, radius: float
) -> PackedVector3Array:
	var pts := PackedVector3Array([position])
	for p in points:
		if p.distance_squared_to(pts[pts.size() - 1]) > 1e-6:
			pts.append(p)
	var out := PackedVector3Array()
	for i in range(1, pts.size()):
		var p := pts[i]
		if i == pts.size() - 1:
			out.append(p)
			break
		var a := pts[i - 1] - p
		var b := pts[i + 1] - p
		var la := a.length()
		var lb := b.length()
		a /= la
		b /= lb
		var turn := PI - a.angle_to(b)
		var r := minf(radius, minf(la, lb) * 0.5)
		if turn < 0.05 or r < 0.1:
			out.append(p)
			continue
		# A quadratic Bezier from one leg to the other with the corner as its control.
		var p0 := p + a * r
		var p2 := p + b * r
		var n := maxi(2, ceili(turn / (PI / 16.0)))
		for k in range(n + 1):
			var t := float(k) / n
			out.append(p0.lerp(p, t).lerp(p.lerp(p2, t), t))
	if out.is_empty() and not points.is_empty():
		out.append(points[points.size() - 1])  # (already there: still arrive)
	return out


## Preserve the driving time of a removed loop using the actual rounded paths.
static func allowance(
	original: PackedVector3Array, corrected: PackedVector3Array, car: Vehicle
) -> float:
	var radius := maxf(Vehicle.TURN_RADIUS, car.length * .5)
	var before := rounded(car.position, original, radius)
	var after := rounded(car.position, corrected, radius)
	return maxf(0., RoadGeometry.length_of(before) - RoadGeometry.length_of(after)) / car.speed


## A short offset link at an acute junction can send the driver past
## the outgoing street and back across the following car.
static func trim_exit_spur(line: PackedVector3Array) -> void:
	for i in range(line.size() - 3, 0, -1):
		var link := line[i + 1] - line[i]
		var incoming := line[i] - line[i - 1]
		if (
			link.length() < RoadGeometry.HALF_WIDTH
			and incoming.normalized().dot(link.normalized()) < -.9
		):
			line.remove_at(i)


## The lane offset can leave a short backwards link at the end of the apron.
## Meet the two straight runs once so the usual turn radius spans the corner.
static func join_exit(lane: PackedVector3Array) -> void:
	if lane.size() < 4 or lane[1].distance_to(lane[2]) > RoadGeometry.HALF_WIDTH:
		return
	var incoming := _xz(lane[1]) - _xz(lane[0])
	var outgoing := _xz(lane[3]) - _xz(lane[2])
	if incoming.dot(_xz(lane[2]) - _xz(lane[1])) >= 0.:
		return
	var join = Geometry2D.segment_intersects_segment(
		_xz(lane[0]),
		_xz(lane[1]),
		_xz(lane[2]) - outgoing.normalized() * RoadGeometry.HALF_WIDTH,
		_xz(lane[2])
	)
	if join == null or join.distance_to(_xz(lane[1])) > RoadGeometry.HALF_WIDTH:
		return
	lane[1] = _at_height(lane[0], lane[1], join)
	lane.remove_at(2)
