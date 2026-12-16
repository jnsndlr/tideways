class_name TownGround
extends RefCounted
## Reservations shared by town placement and the later scenery passes.

const STEPS := 20

var terrain: Terrain
var landings: Dictionary[int, MarinaLanding] = {}
var airports: Dictionary[MapData.Island, AirfieldConstruction] = {}
var station_island := -1
var cells := {}
var _road_cells := {}


func _init(surface: Terrain) -> void:
	terrain = surface


## Where a street's lamps stand: [post, arm direction out over the street], every
## LAMP_GAP, alternating sides, none near the crossing.
static func street_lamp_spots(line: PackedVector3Array, crossing: Vector3) -> Array:
	const LAMP_GAP := 48.0
	var spots: Array = []
	var next := LAMP_GAP * 0.5
	var walked := 0.0
	var side := 1.0
	for i in line.size() - 1:
		var a := line[i]
		var b := line[i + 1]
		var lat := (b - a).cross(Vector3.UP)
		lat.y = 0.0
		var seg := Vector3(b.x - a.x, 0.0, b.z - a.z).length()
		if seg < 0.03:
			continue
		lat = lat.normalized()
		while next <= walked + seg:
			var p := a.lerp(b, (next - walked) / seg) + lat * 6.6 * side
			if Vector2(p.x - crossing.x, p.z - crossing.z).length() < 14.0:
				next += LAMP_GAP * 0.25
				continue
			var grade := Vector2(b.x - a.x, b.z - a.z) * ((b.y - a.y) / (seg * seg))
			spots.append([p, -lat * side, grade])
			side = -side
			next += LAMP_GAP
		walked += seg
	return spots


func reserve(p: Vector3, radius: float) -> void:
	var r := ceili(radius / 6.0)
	var cx := floori(p.x / 6.0)
	var cz := floori(p.z / 6.0)
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			cells[Vector2i(cx + dx, cz + dz)] = true
			_road_cells.erase(Vector2i(cx + dx, cz + dz))


func reserve_road(p: Vector3, radius: float) -> void:
	var r := ceili(radius / 6.0)
	var cx := floori(p.x / 6.0)
	var cz := floori(p.z / 6.0)
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var c := Vector2i(cx + dx, cz + dz)
			if not cells.has(c):
				_road_cells[c] = true
			cells[c] = true


func blocked_off_road(x: float, z: float) -> bool:
	var c := Vector2i(floori(x / 6.0), floori(z / 6.0))
	return cells.has(c) and not _road_cells.has(c)


func blocked(x: float, z: float) -> bool:
	return cells.has(Vector2i(floori(x / 6.0), floori(z / 6.0)))


func _reserve_terminal(isl: MapData.Town) -> void:
	var hw := isl.lot_half_width
	# Keep trees and houses off the lot, piers and building, and off the shore either
	# side where more slips may be bought (Terminal.new_slip_v).
	var t := isl.lateral()
	var spare := (
		(Terminal.MAX_WORKING_SLIPS + Terminal.MAX_TIE_UPS - 1) * Layout.SLIP_SPACING + 12.0
	)
	var bu := Layout.LOT_BACK - isl.lot_shift() - 18.0
	while bu < Layout.PIER_END:
		var bvv := -hw - 9.0
		var far := hw + 36.0
		if bu > Layout.LANE_HEAD:
			bvv = minf(bvv, -spare)
			far = maxf(far, spare)
		while bvv < far:
			reserve(isl.shore + isl.dock_dir * bu + t * bvv, 3.0)
			bvv += 4.5
		bu += 4.5


func _reserve_pier(m: MapData.Marina) -> void:
	# Keep trees and houses off the pier's landing.
	var bu := -24.0
	while bu < 6.0:
		for bv: float in [-9.0, -4.5, 0.0, 4.5, 9.0]:
			reserve(m.at(bu, bv), 3.0)
		bu += 4.5


func _reserve_wharf(q: MapData.Wharf) -> void:
	var face := Layout.QUAY_FACE_U
	var back := Layout.QUAY_JETTY_END - 6.0
	var hh := Layout.QUAY_HALF
	# Keep trees and houses off the wharf and the jetty's landing.
	var bu := -30.0
	while bu < face:
		var half := hh + 4.5 if bu >= back - 3.0 else 13.5
		var bv := -half
		while bv <= half:
			reserve(q.at(bu, bv), 3.0)
			bv += 4.5
		bu += 4.5


static func ticket_edge(isl: MapData.Town) -> PackedVector3Array:
	var lateral := isl.lateral()
	var entrance := isl.road_main_a[0]
	var length := (entrance - isl.road_main_a[-1]).dot(isl.dock_dir)
	var kerb0 := entrance - lateral * RoadMesh.ASPHALT_HALF
	var kerb1 := isl.road_main_a[-1] - lateral * RoadMesh.ASPHALT_HALF
	var corner := kerb0 - lateral * Layout.TICKET_EXTRA_WIDTH
	var bend := corner - isl.dock_dir * length * 0.75
	var lift := Vector3.UP * 0.015
	var edge := PackedVector3Array([corner + lift])
	for k in range(1, STEPS + 1):
		var t := float(k) / STEPS
		var o := corner.lerp(bend, t).lerp(bend.lerp(kerb1, t), t)
		o.y = kerb0.lerp(kerb1, t).y
		edge.append(o + lift)
	return edge


func _reserve_roads(isl: MapData.Town) -> void:
	var edge := ticket_edge(isl)
	for i in range(1, edge.size()):
		reserve(edge[i], 4)
	var main := isl.road_main_a.duplicate()
	if isl.road_main_b.size() > 1:
		main.append_array(isl.road_main_b.slice(1))
	var lines := isl.road_lanes.duplicate()
	if isl.exit_connector:
		lines.append(isl.exit_connector.line)
	lines.append(main)
	lines.append_array(isl.road_cross)
	for line in lines:
		for i in range(0, line.size(), 3):
			reserve_road(line[i], 9.0)


## Keep the reservation order independent of the presence or order of scene nodes.
func prepare(region: MapData, frames: BuildFrameBudget) -> void:
	for town in region.towns:
		if town.has_dock:
			_reserve_terminal(town)
	for marina in region.marinas:
		if not await frames.can_continue():
			return
		var landing := MarinaLanding.new(marina, terrain)
		landing.reserve_office(marina, region, self)
		landings[marina.id] = landing
		_reserve_pier(marina)
	for island in region.islands:
		if island.airstrip:
			var airport := AirfieldConstruction.new()
			airport.plan_ground(island, region, terrain)
			airports[island] = airport
			for point in airport.road_reservations:
				reserve_road(point, 9.0)
			for point in airport.footprint:
				reserve(point, 9.0)
	for quay in region.wharves():
		_reserve_wharf(quay)
	station_island = CoastGuardStation.reserve(region, self)
	for town in region.towns:
		if not await frames.can_continue():
			return
		if not town.road_main_a.is_empty():
			_reserve_roads(town)
