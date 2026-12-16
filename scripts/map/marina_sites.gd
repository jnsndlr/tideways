extends RefCounted
## Reserve the nearest suitable shore for each town before quays and beaches
## are placed. Only resurvey a reservation if later grading filled its water.

const RouteSampleGrid := preload("res://scripts/map/route_sample_grid.gd")
const TOWN_REACH := 520.0

var map: MapData
var terrain: Terrain
var _shore_routes: RouteSampleGrid
var _anchors: Array[Vector3] = []
var _starts: Array[float] = []


func _init(region: MapData, ground: Terrain, routes: RouteSampleGrid) -> void:
	map = region
	terrain = ground
	_shore_routes = routes


func reserve(should_stop: Callable) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = map.map_seed * 17 + 3
	for town in map.towns:
		if should_stop.call():
			return
		var isl := map.islands[town.island]
		if isl.is_mainland:
			continue
		var anchor: Vector3 = (
			town.shore if town.has_dock else Vector3(town.center.x, 0.0, town.center.y)
		)
		var start := r.randf() * TAU
		var m := MapData.Marina.new()
		m.id = map.marinas.size()
		m.island = isl.id
		if _place(m, anchor, start):
			map.marinas.append(m)
			_anchors.append(anchor)
			_starts.append(start)


func confirm() -> void:
	for m in map.marinas.duplicate():
		if HarborTerrainSurvey.visitor_tracks_clear(terrain, m.shore, m.dir):
			continue
		var previous := MarinaDockLayout.new(map, terrain, m)
		m.visitors_only = previous.sides[0].count == 0 and previous.sides[1].count == 0
		if not _place(m, _anchors[m.id], _starts[m.id]):
			map.marinas.erase(m)
	# No traffic or haul-out references exist yet.
	for i in map.marinas.size():
		map.marinas[i].id = i


func _place(m: MapData.Marina, anchor: Vector3, start: float) -> bool:
	var best_d := TOWN_REACH
	for k in 96:
		var ang := start + TAU * k / 96.0
		var direction := Vector3(cos(ang), 0.0, sin(ang))
		var shore := _marina_site(m, direction)
		if shore == Vector3.INF:
			continue
		var d := Vector2(shore.x - anchor.x, shore.z - anchor.z).length()
		if d < best_d:
			best_d = d
			m.shore = shore
			m.dir = direction
	return best_d < TOWN_REACH


## Respect the other sites already reserved when grading forces a move.
func _available(marina: MapData.Marina, shore: Vector3, reach: Vector3) -> bool:
	for m in map.marinas:
		if m != marina and shore.distance_to(m.shore) < 200.0:
			return false
	for q in map.wharves():
		if (
			shore.distance_to(q.shore) < 180.0
			or reach.distance_to(q.at(Layout.QUAY_LANE_U, 0.0)) < 165.0
		):
			return false
	for beach in map.beaches:
		var gap := Layout.MARINA_HEAD_HALF + 30.0 + beach.half_width if beach.beside else 170.0
		if shore.distance_to(beach.shore) < gap:
			return false
	return true


func _marina_site(marina: MapData.Marina, n3: Vector3) -> Vector3:
	var s3 := HarborTerrainSurvey.marina_shore(terrain, map.islands[marina.island], n3)
	if s3 == Vector3.INF:
		return Vector3.INF
	var lat := Vector3.UP.cross(n3)
	var reach := s3 + n3 * Layout.MARINA_APPROACH_U
	for o in map.islands:
		for sp in ShoreClearance.dock_spots(map, o):
			if s3.distance_to(sp[0]) < 130.0 or reach.distance_to(sp[0] + sp[1] * 120.0) < 150.0:
				return Vector3.INF
	# The pier and T-head (branches are trimmed at build time) stay out of every
	# terminal's full approach, bought slips included.
	for u: float in [0.0, 25.0, 50.0, 75.0, 100.0]:
		for v: float in [-42.0, 0.0, 42.0]:
			if Layout.in_slip_approach(map, s3 + n3 * u + lat * v):
				return Vector3.INF
	if not _available(marina, s3, reach):
		return Vector3.INF
	for u: float in [0.0, 45.0, 90.0, 135.0]:
		var q := s3 + n3 * u
		# Baked about 3 m apart; every few is plenty at this distance.
		if _shore_routes.near(Vector2(q.x, q.z), 102.0):
			return Vector3.INF
	return s3
