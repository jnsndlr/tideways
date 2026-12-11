class_name ShoreClearance
extends RefCounted
## Harbor exclusions for shoreline placement. The generator checks terrain,
## routes and spacing between candidate sites separately.


## [shore, direction, has terminal lot, lot half-width]. Include reserved
## dock sites even before a terminal is built.
static func dock_spots(map: MapData, island: MapData.Island) -> Array:
	var out := []
	var sites := {}
	for id in island.towns:
		var t := map.towns[id]
		if t.has_dock:
			out.append([t.shore, t.dock_dir, true, t.lot_half_width])
			sites[t.site] = true
	for i in island.dock_sites.size():
		if not sites.has(i):
			out.append([island.dock_sites[i].shore, island.dock_sites[i].dir, false, 0.0])
	return out


## A beach deliberately beside a terminal or marina can sit closer to it.
static func allows_beach(map: MapData, shore: Vector3, half_w: float, beside: bool) -> bool:
	for o in map.islands:
		for sp in dock_spots(map, o):
			if shore.distance_to(sp[0]) < (sp[3] + 24.0 + half_w if beside and sp[2] else 260.0):
				return false
	for m in map.marinas:
		var gap := Layout.MARINA_HEAD_HALF + 30.0 + half_w if beside else 170.0
		if shore.distance_to(m.shore) < gap:
			return false
	for q in map.wharves():
		if shore.distance_to(q.shore) < Layout.QUAY_HALF + 40.0 + half_w:
			return false
	return true


## Resting animals also need to stay clear of incoming boats offshore.
static func allows_haul_out(map: MapData, p: Vector3) -> bool:
	for o in map.islands:
		for sp in dock_spots(map, o):
			if p.distance_to(sp[0]) < 270.0:
				return false
	for m in map.marinas:
		if (
			p.distance_to(m.shore) < 135.0
			or p.distance_to(m.at(Layout.MARINA_APPROACH_U, 0.0)) < 120.0
		):
			return false
	for q in map.wharves():
		if p.distance_to(q.shore) < 180.0 or p.distance_to(q.at(Layout.QUAY_LANE_U, 0.0)) < 210.0:
			return false
	return true
