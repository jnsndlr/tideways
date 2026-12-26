class_name FerryLanes
extends RefCounted
## The passing lanes of a line two or more boats share. Each keeps to starboard of
## the line, leaving and coming in on its centre. Where the lanes would run too near
## land or a pier, both come back to the centre and one boat goes through at a time.

const HULL_ROOM := 18.0  # water a hull needs either side of her centre
const STEP := 9.0
## Metres over which she eases in to the centre before a narrow stretch, and out after.
const EASE := Ferry.LANE_EASE


## How far off the line's centre her lane lies at `s`, and its rate per metre of s.
static func offset(line: MapData.Line, s: float, width: float) -> Vector2:
	var out := _open_offset(line.length, s, width)
	if out.x == 0.0 or line.narrows == null:
		return out
	for narrow: Vector2 in line.narrows:
		var off := maxf(narrow.x - s, s - narrow.y)
		if off >= EASE:
			continue
		var x := clampf(off / EASE, 0.0, 1.0)
		var share := x * x * (3.0 - 2.0 * x)
		var rate := 6.0 * x * (1.0 - x) / EASE * (1.0 if s > narrow.y else -1.0)
		out = Vector2(out.x * share, out.y * share + out.x * rate)
	return out


static func _open_offset(length: float, s: float, width: float) -> Vector2:
	var ease := Ferry.lane_ease(length)
	if ease < 1.0:
		return Vector2.ZERO
	var w := minf(width, ease * 0.3)
	var u := minf(s, length - s)
	var x := clampf((u - Ferry.LANE_OUT) / ease, 0.0, 1.0)
	var slope := w * 6.0 * x * (1.0 - x) / ease
	return Vector2(w * x * x * (3.0 - 2.0 * x), slope if s < length * 0.5 else -slope)


## Finds the stretches of `line` too narrow for lanes, once for each shape it takes.
static func find_narrows(line: MapData.Line, map: MapData, terrain: Terrain, width: float) -> void:
	if line.narrows != null:
		return
	var found: Array[Vector2] = []
	var piers := _piers_near(line, map, width)
	var s := 0.0
	while s <= line.length:
		var lane := _open_offset(line.length, s, width).x
		if lane > 1.0 and not _lanes_clear(line, s, lane, terrain, piers):
			# She couldn't get back out to her lane before the next, if that is close.
			var again := 2.0 * (EASE + FerryHullDimensions.MAX_HALF_LENGTH)
			if not found.is_empty() and s - found[-1].y < again:
				found[-1].y = s
			else:
				found.append(Vector2(s, s))
		s += STEP
	line.narrows = found


## The water one boat holds to herself round a narrow stretch: until her whole hull is
## back out on her lane.
static func reserved(narrow: Vector2) -> Vector2:
	var room := EASE + FerryHullDimensions.MAX_HALF_LENGTH
	return Vector2(narrow.x - room, narrow.y + room)


static func _lanes_clear(
	line: MapData.Line, s: float, lane: float, terrain: Terrain, piers: Array[Pier]
) -> bool:
	var p := line.curve.sample_baked(s)
	var along := line.curve.sample_baked(minf(s + 3.0, line.length))
	along -= line.curve.sample_baked(maxf(s - 3.0, 0.0))
	var side := Vector3.UP.cross(along.normalized())
	var out := HULL_ROOM
	while out < lane + HULL_ROOM + STEP:
		var reach := minf(out, lane + HULL_ROOM)
		for q: Vector3 in [p + side * reach, p - side * reach]:
			if terrain.height_v(q) > RoutePlanner.LAND_DEPTH:
				return false
			for pier in piers:
				if pier.covers(q):
					return false
		out += STEP
	return true


## A marina or wharf, as the box its berths and boats fill.
class Pier:
	var origin: Vector3
	var out: Vector3
	var across: Vector3
	var reach: float
	var half: float

	func _init(harbour: MapData.Harbour, length: float, half_width: float) -> void:
		origin = harbour.at(0.0, 0.0)
		out = harbour.at(1.0, 0.0) - origin
		across = harbour.at(0.0, 1.0) - origin
		reach = length
		half = half_width

	func covers(p: Vector3) -> bool:
		var rel := p - origin
		var u := rel.dot(out)
		return u > 0.0 and u < reach and absf(rel.dot(across)) < half


static func piers_of(map: MapData) -> Array[Pier]:
	var piers: Array[Pier] = []
	for m in map.marinas:
		piers.append(Pier.new(m, Layout.MARINA_REACH, Layout.MARINA_REACH * 0.5))
	for q in map.wharves():
		piers.append(Pier.new(q, Layout.QUAY_LANE_U, Layout.QUAY_RUN))
	return piers


static func _piers_near(line: MapData.Line, map: MapData, width: float) -> Array[Pier]:
	var pts := line.curve.get_baked_points()
	return piers_of(map).filter(
		func(pier: Pier) -> bool:
			var room := width + HULL_ROOM + pier.reach + pier.half
			for i in range(0, pts.size(), 8):
				if pts[i].distance_to(pier.origin) < room + 24.0:
					return true
			return false
	)
