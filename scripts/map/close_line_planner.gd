extends RefCounted
## Plans the shorter lines a skilled captain may sail (Captain.shore_clearance).
## Runs once the map is finished, so the lines keep off the islets, marinas and
## wharves placed since the ordinary routes were planned, and none of those move.

## The clearances off land a close line can keep. Any captain sails the ordinary one.
const CLEARANCES: Array[float] = [100.0, 50.0]
## A line has to save this share of the ordinary one to be worth sailing.
const LEAST_SAVING := 0.02
## Extra metres to ask the planner for, in turn, until a line keeps its clearance.
const SPARE: Array[float] = [0.0, 10.0, 20.0, 30.0]
## Bump when this file changes what it plans, so saved lines are planned again.
const VERSION := 1

const RouteMemo := preload("res://scripts/map/route_memo.gd")

var gen: MapGenerator
var _memo: RouteMemo


func _init(generator: MapGenerator, memo: RouteMemo) -> void:
	gen = generator
	_memo = memo


func plan() -> void:
	var map := gen.map
	var charted := false
	for r in map.routes:
		r.close_lines.clear()
		var a := map.towns[r.a]
		var b := map.towns[r.b]
		var pa := a.dock_center(r.id)
		var pb := b.dock_center(r.id)
		for i in CLEARANCES.size():
			if gen.is_cancelled():
				return
			var key := "%s|close %d v%d" % [_ends(r), roundi(CLEARANCES[i]), VERSION]
			if not _memo.routes.has(key):
				if not charted:
					gen.chart_structures(_structures(map))
					charted = true
				var found := _nearest_line(r, pa, a.dock_dir, pb, b.dock_dir, CLEARANCES[i])
				if gen.is_cancelled():
					return
				if found and found.get_baked_length() > r.length * (1.0 - LEAST_SAVING):
					found = null
				_memo.remember(key, RouteCurves.points_of(found))
			var curve := RouteCurves.from_points(_memo.routes[key])
			if curve == null:
				continue
			var line := MapData.Line.new()
			line.id = map.routes.size() * (i + 1) + r.id
			line.key = "%s@%d" % [r.key, roundi(CLEARANCES[i])]
			line.clearance = CLEARANCES[i]
			line.reshape(curve)
			r.close_lines.append(line)


## The shortest line that truly keeps `clearance`. The planning grid is coarse, so a
## line can come out nearer land than it was asked to: more room is asked for then.
func _nearest_line(
	r: MapData.Route, pa: Vector3, na: Vector3, pb: Vector3, nb: Vector3, clearance: float
) -> Curve3D:
	for spare: float in SPARE:
		if gen.is_cancelled():
			return null
		var share := (clearance + spare) / MapGenerator.LAND_CLEARANCE
		var found := _shortest(
			gen.lines_between(pa, na, pb, nb, r.id, share).filter(
				func(c: Curve3D) -> bool: return c != null and _keeps(c, clearance)
			)
		)
		if found:
			return found
	return null


## Whether every point of `c` lies `clearance` off land, tapering in at the docks.
func _keeps(c: Curve3D, clearance: float) -> bool:
	const BEARINGS := 16
	var pts := c.get_baked_points()
	var a := Vector2(pts[0].x, pts[0].z)
	var b := Vector2(pts[pts.size() - 1].x, pts[pts.size() - 1].z)
	for i in range(0, pts.size(), 4):
		var p := Vector2(pts[i].x, pts[i].z)
		var need := RoutePlanner.need_at(
			p, a, b, clearance, MapGenerator.CLEARANCE_TAPER_FROM, MapGenerator.CLEARANCE_SLOPE
		)
		if need < clearance:
			continue  # coming in to a dock, as every route does
		for k in BEARINGS:
			var out := Vector2.from_angle(k * TAU / BEARINGS)
			for reach: float in [clearance * 0.5, clearance]:
				var q := p + out * reach
				if gen.terrain.height_at(q.x, q.y) > RoutePlanner.LAND_DEPTH:
					return false
	return true


## The curve a line has to fit, so a line saved for other docks is never used.
static func _ends(r: MapData.Route) -> String:
	var pts := r.curve.get_baked_points()
	var a := pts[0]
	var b := pts[pts.size() - 1]
	return "%s|%.1f,%.1f|%.1f,%.1f|%.1f" % [r.key, a.x, a.z, b.x, b.z, r.length]


static func _shortest(curves: Array) -> Curve3D:
	var best: Curve3D = null
	for c: Curve3D in curves:
		if best == null or c.get_baked_length() < best.get_baked_length():
			best = c
	return best


## Points over the piers, berths and wharves, which count as land (as for ships,
## NavGrid).
static func _structures(map: MapData) -> PackedVector2Array:
	const STEP := 12.0
	var out := PackedVector2Array()
	var cover := func(at: Callable, out_to: float, half_width: float) -> void:
		var u := 0.0
		while u <= out_to:
			var v := -half_width
			while v <= half_width:
				var p: Vector3 = at.call(u, v)
				out.append(Vector2(p.x, p.z))
				v += STEP
			u += STEP
	for m in map.marinas:
		cover.call(m.at, Layout.MARINA_REACH, Layout.MARINA_REACH * 0.5)
	for q in map.wharves():
		cover.call(q.at, Layout.QUAY_LANE_U, Layout.QUAY_RUN)
	return out
