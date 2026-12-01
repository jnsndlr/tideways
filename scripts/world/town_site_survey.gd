class_name TownSiteSurvey
extends RefCounted
## Surveys street-front and back lots before building placement.
## The caller reserves occupied ground and owns the seeded town generation sequence.

## Grid lots fill in behind the streets only after every street-front lot.
const GRID_AFTER := 400.0
## Back lots stay within this of a street centreline (a second row behind the frontage).
const GRID_REACH := 90.0
## Street-front lots: centre this far from the road's centreline, and this far apart
## along it (closer near the square, where shops and terraces go).
const FRONTAGE_OFFSET := 13.0
const FRONTAGE_CORE := 120.0

var _terrain: Terrain
var _frames: BuildFrameBudget
var _rng: RandomNumberGenerator


func _init(ground: Terrain, frames: BuildFrameBudget, town_rng: RandomNumberGenerator) -> void:
	_terrain = ground
	_frames = frames
	_rng = town_rng


## Lots facing each street both sides, ranked by how far along the streets they are
## from the square, so a town fills out from its square along the front street,
## then up the main street and the lanes.
func street_fronts(isl: MapData.Town, blocked_off_road: Callable) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not isl.has_dock or isl.road_main_a.is_empty():
		return out
	var all_lines: Array[PackedVector3Array] = [isl.road_main_a]
	var streets: Array = []  # [line, metres from the square at its start]
	if isl.road_main_b.size() > 1:
		streets.append([isl.road_main_b, 0.0])
	for line in isl.road_cross:
		streets.append([line, 0.0])
	for line in isl.road_lanes:
		# A lane starts where it leaves the front street: rank it by that distance.
		var base := 0.0
		for front in isl.road_cross:
			for i in front.size():
				if front[i].distance_to(line[0]) < 0.5:
					base = i * MapGenerator.ROAD_STEP
		streets.append([line, base + 40.0])
	for st: Array in streets:
		all_lines.append(st[0])
	for st: Array in streets:
		if not await _frames.can_continue():
			return out
		var line: PackedVector3Array = st[0]
		var base: float = st[1]
		var s := 10.0
		var total := RoadGeometry.length_of(line)
		while s < total - 4.0:
			var i := clampi(int(s / MapGenerator.ROAD_STEP), 1, line.size() - 2)
			var d := line[i + 1] - line[i - 1]
			d.y = 0.0
			var lat := d.normalized().cross(Vector3.UP)
			var core := base + s < FRONTAGE_CORE
			for side: float in [-1.0, 1.0]:
				var p := line[i] + lat * side * (FRONTAGE_OFFSET + _rng.randf_range(-0.8, 1.2))
				var away := lat * side
				if (
					blocked_off_road.call(p.x + away.x * 6.0, p.z + away.z * 6.0)
					or blocked_off_road.call(p.x, p.z)
				):
					continue
				var h := _terrain.height_v(p)
				if h < 3.0 or h > 55.0:
					continue
				var hmin := h
				var hmax := h
				for o: Vector3 in [
					away * 5.0, -away * 4.0, d.normalized() * 4.8, -d.normalized() * 4.8
				]:
					var hh := _terrain.height_v(p + o)
					hmin = minf(hmin, hh)
					hmax = maxf(hmax, hh)
				if hmax - hmin > 4.2 or hmin < 2.4:
					continue
				if _near_road(all_lines, p, FRONTAGE_OFFSET - 2.5) or _near_candidate(out, p, 9.0):
					continue
				var front := -away
				var r := base + s
				(
					out
					. append(
						{
							"p": p,
							"yaw": atan2(front.x, front.z) + _rng.randf_range(-0.04, 0.04),
							"r": r,
							"sort_r": r + _rng.randf_range(-6.0, 6.0),
							"drop": hmax - hmin,
							"h": h,
						}
					)
				)
			s += 10.0 if core else 14.0
	return out


## Add back lots behind the streets for towns without a StreetPlan.
func add_grid(isl: MapData.Town, candidates: Array[Dictionary], blocked: Callable) -> void:
	var tc := isl.town_center
	var t := isl.town_axis
	var inland := Vector3.UP.cross(t)  # perpendicular to the cross street
	if isl.has_dock:
		inland = -isl.dock_dir
	var spacing := 16.5
	var town_lines: Array[PackedVector3Array] = [isl.road_main_a, isl.road_main_b]
	town_lines.append_array(isl.road_cross)
	town_lines.append_array(isl.road_lanes)
	for b in range(-12, 13):
		if not await _frames.can_continue():
			return
		for a in range(-12, 13):
			var p := tc + t * (a * spacing) + inland * (b * spacing)
			p += Vector3(_rng.randf_range(-2.2, 2.2), 0, _rng.randf_range(-2.2, 2.2))
			if (
				isl.has_dock
				and (p - isl.shore).dot(isl.dock_dir) > Layout.LOT_BACK - isl.lot_shift() - 12.0
			):
				continue
			if blocked.call(p.x, p.z):
				continue
			var h := _terrain.height_v(p)
			if h < 4.2 or h > 55.0:
				continue
			var hmin := h
			var hmax := h
			for o: Vector3 in [t * 4.8, -t * 4.8, inland * 5.7, -inland * 5.7]:
				var hh := _terrain.height_v(p + o)
				hmin = minf(hmin, hh)
				hmax = maxf(hmax, hh)
			if hmax - hmin > 4.2 or hmin < 2.4:
				continue
			var front := -inland * signf(b) if absi(b) <= absi(a) or a == 0 else -t * signf(a)
			if not isl.has_dock:
				front = -inland
			var yaw := atan2(front.x, front.z) + _rng.randf_range(-0.05, 0.05)
			var r := Vector2(a, b).length() * spacing
			if isl.has_dock and _near_candidate(candidates, p, 11.0):
				continue  # a frontage lot already
			if isl.has_dock and not _near_road(town_lines, p, GRID_REACH):
				continue  # back lots stay within a short walk of a street
			(
				candidates
				. append(
					{
						"p": p,
						"yaw": yaw,
						"r": r,
						"sort_r":
						r + _rng.randf_range(-9.0, 9.0) + (GRID_AFTER if isl.has_dock else 0.0),
						"drop": hmax - hmin,
						"h": h,
					}
				)
			)


static func _near_road(lines: Array[PackedVector3Array], p: Vector3, r: float) -> bool:
	var r2 := r * r
	for line in lines:
		for i in range(0, line.size(), 2):
			var q := line[i]
			if (q.x - p.x) * (q.x - p.x) + (q.z - p.z) * (q.z - p.z) < r2:
				return true
	return false


static func _near_candidate(list: Array[Dictionary], p: Vector3, r: float) -> bool:
	var r2 := r * r
	for c in list:
		var q: Vector3 = c["p"]
		if (q.x - p.x) * (q.x - p.x) + (q.z - p.z) * (q.z - p.z) < r2:
			return true
	return false
