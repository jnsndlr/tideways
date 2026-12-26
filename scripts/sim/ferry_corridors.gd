class_name FerryCorridors
extends RefCounted
## Finds the water ferries must take turns in (MarineTraffic.Corridor), for the lines
## the fleet sails now.

## The least water between two hulls passing on different lines of one route. More
## than this and lines that run side by side would hold one boat back all the way.
const PASSING_ROOM := 10.0

var traffic: MarineTraffic
var corridors := {}  # line id -> Array of the Corridors along it
var shared := {}  # route id -> true if two or more boats sail it (each keeps to her own lane)
var _lines_found := ""  # the lines in use when the corridors were last found


func _init(owner: MarineTraffic) -> void:
	traffic = owner


## Finds the corridors again if a boat has changed line since. True if one had.
func refresh_lines() -> bool:
	if _lines_in_use() == _lines_found:
		return false
	traffic.refresh_corridors()
	return true


func _lines_in_use() -> String:
	var keys := PackedStringArray()
	for f in traffic.sim.ferries:
		if not f.assigned:
			continue
		for r: MapData.Route in f.legs + [f.route]:
			for line in _lines_of(f, r):
				keys.append(line.key)
	return ",".join(keys)


## The lines of `r` that `f` sails: the one she is on, and her next captain's.
func _lines_of(f: Ferry, r: MapData.Route) -> Array[MapData.Line]:
	var lines: Array[MapData.Line] = [r.line_for(f.next_captain.shore_clearance)]
	if f.route == r and f.line not in lines:
		lines.append(f.line)
	return lines


## The lines of `r` in use.
func lines_on(r: MapData.Route) -> Array[MapData.Line]:
	var out: Array[MapData.Line] = []
	for f in traffic.boats_on(r):
		for line in _lines_of(f, r):
			if line not in out:
				out.append(line)
	return out


func find() -> void:
	corridors.clear()
	shared.clear()
	_lines_found = _lines_in_use()
	var routes := traffic.sim.map.routes
	var lines := {}  # route id -> its lines in use
	for r in routes:
		corridors[r.id] = []
		for line in r.close_lines:
			corridors[line.id] = []
		lines[r.id] = lines_on(r)
		if traffic.boats_on(r).size() > 1:
			shared[r.id] = true
			for line: MapData.Line in lines[r.id]:
				FerryLanes.find_narrows(
					line,
					traffic.sim.map,
					traffic.sim.terrain,
					Ferry.lane_width(traffic.sim.launch_settings.hulls)
				)
	for i in routes.size():
		for j in range(i + 1, routes.size()):
			for l1: MapData.Line in lines[routes[i].id]:
				for l2: MapData.Line in lines[routes[j].id]:
					_find_crossing(routes[i], l1, routes[j], l2)
	for r in routes:
		if traffic.shared(r):
			_find_shared_water(r, lines[r.id])


## The one stretch where line `l1` of `r1` and line `l2` of `r2` are in each other's way.
func _find_crossing(
	r1: MapData.Route, l1: MapData.Line, r2: MapData.Route, l2: MapData.Line
) -> void:
	var f1 := traffic.biggest_on(r1)
	var f2 := traffic.biggest_on(r2)
	var w1 := _in_the_way(f1, r1, l1, f2, r2, l2)
	var w2 := _in_the_way(f2, r2, l2, f1, r1, l1)
	var span1: Vector2 = w1[0]
	var span2: Vector2 = w2[0]
	if span1.x > span1.y or span2.x > span2.y:
		return
	var line_keys := [l1.key, l2.key]
	line_keys.sort()
	var c := _open_corridor(["crossing", line_keys], traffic.boats_on(r1) + traffic.boats_on(r2))
	_add_passage(c, l1, span1, w1[1])
	_add_passage(c, l2, span2, w2[1])


func _open_corridor(key: Array, boats: Array[Ferry]) -> MarineTraffic.Corridor:
	var c := MarineTraffic.Corridor.new()
	c.key = JSON.stringify(key)
	c.boats = boats
	return c


func _add_passage(
	c: MarineTraffic.Corridor, line: MapData.Line, span: Vector2, docked := Vector2i.ZERO
) -> void:
	c.span[line.id] = span
	c.docked[line.id] = docked
	corridors[line.id].append(c)


## Two boats on one route pass on their own lanes, but come in and go out of each
## slip on the centreline: one at a time there, from the slip out to where she is on
## her lane. One at a time too where a line is too narrow for lanes, and where the
## lines of a skilled captain and another meet.
func _find_shared_water(r: MapData.Route, lines: Array[MapData.Line]) -> void:
	var boats := traffic.boats_on(r)
	for end_a: bool in [true, false]:
		var c := _open_corridor(
			["approach", r.key, traffic.sim.map.towns[r.a if end_a else r.b].key], boats
		)
		for line in lines:
			# Keep the opposite ferry clear until the departing hull's stern is on its lane.
			var reach := minf(
				Ferry.LANE_OUT + Ferry.lane_ease(line.length) + FerryHullDimensions.MAX_HALF_LENGTH,
				line.length * 0.5
			)
			var point := line.curve.sample_baked(reach if end_a else line.length - reach)
			c.holding_points.append(Vector2(point.x, point.z))
			_add_passage(
				c,
				line,
				(
					Vector2(-60.0, reach)
					if end_a
					else Vector2(line.length - reach, line.length + 60.0)
				),
				Vector2i(1, 0) if end_a else Vector2i(0, 1)
			)
	for line in lines:
		for k in line.narrows.size():
			var c := _open_corridor(["narrows", line.key, k], boats)
			_add_passage(c, line, FerryLanes.reserved(line.narrows[k]))
	var f := traffic.biggest_on(r)
	var poses := {}
	for line in lines if lines.size() > 1 else []:
		poses[line.id] = [_route_poses(f, line, true, 1.0), _route_poses(f, line, false, 1.0)]
	var gap := 2.0 * f.hull_radius + PASSING_ROOM
	for i in lines.size():
		for j in range(i + 1, lines.size()):
			var l1 := lines[i]
			var l2 := lines[j]
			if l1.key > l2.key:
				l1 = lines[j]
				l2 = lines[i]
			var meetings := LineMeetings.find(
				poses[l1.id],
				poses[l2.id],
				gap,
				f.half_seg,
				MarineTraffic.POSE_STEP,
				-f.dock_inset()
			)
			for k in meetings.size():
				var c := _open_corridor(["lines", l1.key, l2.key, k], boats)
				_add_passage(c, l1, meetings[k].first)
				_add_passage(c, l2, meetings[k].second)


## [the stretch of `f`'s `line` (first to last curve offset, padded a little) over
## which its hull comes within reach of `other`'s hull anywhere along its line
## (empty, x > y, if none), whether `f` docked at its A / B end is (x / y)].
func _in_the_way(
	f: Ferry,
	r: MapData.Route,
	line: MapData.Line,
	other: Ferry,
	other_r: MapData.Route,
	other_line: MapData.Line
) -> Array:
	var ta := PackedVector2Array()
	var tb := PackedVector2Array()
	for way in _ways(other_r):
		var poses := _route_poses(other, other_line, way[0], way[1])
		ta.append_array(poses[0])
		tb.append_array(poses[1])
	var theirs := [ta, tb]
	var gap := f.hull_radius + other.hull_radius + MarineTraffic.CORRIDOR_CLEAR
	# Their poses bucketed by where they are; two hulls that close are within a
	# bucket of each other.
	var cell := maxf(f.half_seg, other.half_seg) * 2.0 + gap
	var buckets := {}
	for j in theirs[0].size():
		var m: Vector2 = (theirs[0][j] + theirs[1][j]) * 0.5
		var key := Vector2i(floori(m.x / cell), floori(m.y / cell))
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(j)
	var lo := INF
	var hi := -INF
	var ends := Vector2i.ZERO
	var s0 := -f.dock_inset()
	for way in _ways(r):
		var mine := _route_poses(f, line, way[0], way[1])
		var last: int = mine[0].size() - 1
		for k in mine[0].size():
			var a: Vector2 = mine[0][k]
			var b: Vector2 = mine[1][k]
			var mid := (a + b) * 0.5
			var near := []
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					near.append_array(
						buckets.get(
							Vector2i(floori(mid.x / cell) + dx, floori(mid.y / cell) + dy), []
						)
					)
			for j in near:
				if MarineClearance.segment_distance(a, b, theirs[0][j], theirs[1][j]) < gap:
					lo = minf(lo, s0 + k * MarineTraffic.POSE_STEP)
					hi = maxf(hi, s0 + k * MarineTraffic.POSE_STEP)
					if k == 0:
						ends.x = 1
					if k == last:
						ends.y = 1
					break
	if lo > hi:
		return [Vector2(1, 0), ends]
	return [Vector2(maxf(lo - 12.0, s0), minf(hi + 12.0, line.length - s0)), ends]


## The ways a hull goes along `r`, as [toward B, how far out on her lane]: the
## centreline, and on a shared route each lane (and the centreline, for a boat
## still moving over).
func _ways(r: MapData.Route) -> Array:
	if not traffic.shared(r):
		return [[true, 0.0]]
	return [[true, 0.0], [true, 1.0], [false, 1.0]]


## `f`'s hull every POSE_STEP along her crossing, dock to dock, `k` out on
## her lane A → B (`toward_b`) or B → A, as [ends a, ends b].
func _route_poses(f: Ferry, r: MapData.Line, toward_b: bool, k: float) -> Array:
	var ea := PackedVector2Array()
	var eb := PackedVector2Array()
	var half := f.half_seg
	var s := -f.dock_inset()
	var end := r.length + f.dock_inset()
	while s <= end + 0.03:
		var p := f.lane_pose_on(r, s, toward_b, k)
		var t2 := Vector2(sin(p.w), cos(p.w)) * half
		ea.append(Vector2(p.x, p.z) - t2)
		eb.append(Vector2(p.x, p.z) + t2)
		s += MarineTraffic.POSE_STEP
	return [ea, eb]
