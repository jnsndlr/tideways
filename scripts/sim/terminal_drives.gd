extends RefCounted
## Build approach and exit paths from the same street arms as the road surface.
const StreetTurn = preload("res://scripts/sim/street_turn.gd")
## How far a driven road path may stray from the road's points every couple of
## metres: few enough points that Vehicle rounds the town's corners, enough that
## cars keep to the road's rise and fall.
const ROAD_TOLERANCE := 0.06

var turn_distance: Dictionary[int, float] = {}
var rigid: Dictionary = {}
var town: MapData.Town
var _inbound: Array[PackedVector3Array]
var _outbound: Array[PackedVector3Array]


## Out of lane `from_v` and home along the exit lane.
static func leave_path(
	port: Terminal, from_v: float, road: PackedVector3Array
) -> PackedVector3Array:
	var path := PackedVector3Array(
		[
			port.lot_point(from_v, Layout.LANE_HEAD + 6.0),
			port.lot_point(Layout.EXIT_V, Layout.LANE_HEAD + 6.0),
			port.lot_point(Layout.EXIT_V, Layout.LOT_BACK + 1.5),
		]
	)
	if (
		port.town.plaza
		and not port.town.plaza.compact
		and not port.town.plaza.square_only
		and road.size() > 34
	):
		path.remove_at(path.size() - 1)
	path.append_array(road)
	return path


func rebuild(
	site: MapData.Town, arrivals: Array[PackedVector3Array], exits: Array[PackedVector3Array]
) -> int:
	town = site
	rigid = {}
	turn_distance.clear()
	_inbound = arrivals
	_outbound = exits
	_inbound.clear()
	_outbound.clear()
	for branch in _streets(site):
		_add_drive(branch)
	var street_count := arrivals.size()
	for drive in _stores(site):
		var before := exits.size()
		_add_drive(drive)
		if site.trial_store_access and exits.size() > before:
			var box: Vector3 = VehicleData.VARIANTS.truck_box.size
			fit_aisle(exits[-1], box.z * Units.VEHICLE_MODEL_SCALE, false)
	if arrivals.is_empty():
		_add_drive(_fallback(site))
	if site.exit_connector:
		for i in exits.size():
			exits[i] = site.exit_connector.redirect(exits[i])
	return street_count if site.trial_store_access else -1


static func branches_for(site: MapData.Town) -> Array[PackedVector3Array]:
	var branches := _streets(site)
	branches.append_array(_stores(site))
	if branches.is_empty():
		branches.append(_fallback(site))
	return branches


static func _fallback(site: MapData.Town) -> PackedVector3Array:
	return PackedVector3Array([site.road_main_a[-1]])


static func _streets(site: MapData.Town) -> Array[PackedVector3Array]:
	var branches: Array[PackedVector3Array] = []
	if site.road_main_b.size() > 1:
		branches.append(site.road_main_b)
	branches.append_array(site.road_cross)
	if site.street_plan != null:
		branches.append_array(site.street_plan.drives_from_square(10, site.street_built))
	return branches


static func _stores(site: MapData.Town) -> Array[PackedVector3Array]:
	var branches: Array[PackedVector3Array] = []
	for lot in site.growth_lots:
		if lot.kind == MapData.TownLot.Kind.BIG_BOX and lot.completed:
			var d := lot.store_drive
			if d.size() > 1:
				branches.append(d)
	return branches


## Between the nominal parking point and storefront are 3.5 m of
## aisle, half a metre of pad and a 1 m walk. Reserve 35 cm at the bumper.
## Exits are shared and must fit the largest box truck. Incoming vehicles
## have their own copy so smaller cars retain their start and travel time.
static func fit_aisle(line: PackedVector3Array, length: float, inbound: bool) -> void:
	var extra := length * .5 + .35 - 5.0
	if extra > 0 and line.size() >= 3:
		var i := 0 if inbound else -1
		line[i] = line[i].move_toward(line[1 if inbound else -2], extra)


## Build a single store approach without changing the terminal's exit paths.
func arrivals_for_drive(
	site: MapData.Town, branch: PackedVector3Array
) -> Array[PackedVector3Array]:
	town = site
	_inbound = []
	_outbound = []
	_add_drive(branch)
	return _inbound


## Adds a drive (a street polyline out from the square) that town cars come from
## and go home along, to and from the ferry lot.
func _add_drive(b: PackedVector3Array) -> void:
	if b.size() < 1 or town.road_main_a.size() < 1:
		return
	if town.plaza and _plaza_drive(town.plaza.departure(b)):
		return
	var to_lot := town.road_main_a.duplicate()
	to_lot.reverse()
	var inbound := b.duplicate()
	inbound.reverse()
	inbound.append_array(to_lot)
	var road_path := StreetTurn.keep_right(inbound)
	var entrance := to_lot[-1]
	var length := (entrance - to_lot[0]).dot(town.dock_dir)
	var gates: PackedFloat32Array = (
		town.plaza.gates if town.plaza else PackedFloat32Array(Layout.TICKET_LANES)
	)
	for v: float in gates:
		var ticket_path := road_path.duplicate()
		for j in to_lot.size():
			var inland := (entrance - to_lot[j]).dot(town.dock_dir)
			ticket_path[b.size() + j] += (
				town.lateral() * (v + Layout.EXIT_V) * Layout.ticket_spread(inland, length)
			)
		var route := _simplify(ticket_path, ROAD_TOLERANCE)
		_inbound.append(StreetTurn.trim(route) if town.trial_trim_approach else route)
	_outbound.append(_outbound_path(town, b))


static func _outbound_path(site: MapData.Town, branch: PackedVector3Array) -> PackedVector3Array:
	var path := site.road_main_a.duplicate()
	path.append_array(branch)
	# Continue past the fork on the same paved arm as arriving freight.
	# Ending the trip here removed departing cars in the middle of a turn.
	var feed := site.freight_feed
	var through := (
		not feed.is_empty() and not path.is_empty() and path[-1].distance_to(feed[0]) < .1
	)
	if through:
		path.append_array(feed.slice(1))
	var centre := _simplify(path, ROAD_TOLERANCE)
	var lane := StreetTurn.keep_right(centre)
	if through:
		MapData.Town.Fork.align_turn(centre, lane, feed[0])
	lane = StreetTurn.trim(lane)
	if site.trial_exit_fold:
		StreetTurn.trim_exit_spur(lane)
	if site.trial_ticket_curve:
		StreetTurn.join_exit(lane)
	return lane


## Before town placement no streets are marked built. Reserve space using
## the full graph. Actual traffic still selects its usual developed destinations.
static func plan_exit(site: MapData.Town) -> RefCounted:
	if not site.street_plan or site.road_main_a.size() < 2:
		return null
	var routes: Array[PackedVector3Array] = []
	for branch in site.street_plan.drives_from_square(site.street_plan.nodes.size()):
		routes.append(_outbound_path(site, branch))
	return preload("res://scripts/map/exit_connector.gd").plan(site, routes)


func _plaza_drive(branch: PackedVector3Array) -> bool:
	var turns: Array = town.plaza.turns(branch)
	if turns.size() != town.plaza.gates.size() + 1:
		return false
	if town.plaza.square_only or branch.size() == 1:
		for m in turns:
			if m.booth < 0:
				_outbound.append(m.line)
			else:
				_inbound.append(m.line)
		return true
	if branch.size() < 2:
		return false
	var i := 1
	var distance := 0.0
	var setback: float = town.plaza.setbacks[turns[0].street]
	while i < branch.size() and distance < setback + 2.0:
		distance += branch[i - 1].distance_to(branch[i])
		i += 1
	var outward := branch.slice(i)
	for m in turns:
		if m.booth < 0:
			var exit: PackedVector3Array = m.line.duplicate()
			if outward.size() > 1:
				exit.append_array(
					StreetTurn.trim(StreetTurn.keep_right(_simplify(outward, ROAD_TOLERANCE)))
				)
			_outbound.append(exit)
		else:
			var approach := outward.duplicate()
			approach.reverse()
			var path := PackedVector3Array()
			if approach.size() > 1:
				path = _simplify(StreetTurn.keep_right(approach), ROAD_TOLERANCE)
				if town.trial_trim_approach:
					var trimmed := StreetTurn.trim(path)
					if trimmed != path:
						if town.plaza.trial_approach:
							StreetTurn.ease_join(path, trimmed)
						turn_distance[_inbound.size()] = (
							RoadGeometry.length_of(path) - RoadGeometry.length_of(trimmed)
						)
						path = trimmed
			var key := Vector2i(m.street, m.booth)
			if town.plaza.rigid.has(key):
				var alt := path.duplicate()
				alt.append_array(town.plaza.rigid[key])
				rigid[_inbound.size()] = alt
			path.append_array(m.line)
			_inbound.append(path)
	return true


## Douglas-Peucker: the fewest of `pts` (ends kept) that stay within `tol` of the rest.
static func _simplify(pts: PackedVector3Array, tol: float) -> PackedVector3Array:
	if pts.size() < 3:
		return pts
	var keep := PackedByteArray()
	keep.resize(pts.size())
	keep[0] = 1
	keep[pts.size() - 1] = 1
	var stack: Array[Vector2i] = [Vector2i(0, pts.size() - 1)]
	while not stack.is_empty():
		var span: Vector2i = stack.pop_back()
		var a := pts[span.x]
		var ab := pts[span.y] - a
		var len2 := maxf(ab.length_squared(), 1e-9)
		var worst := -1
		var far := tol
		for i in range(span.x + 1, span.y):
			var t := clampf((pts[i] - a).dot(ab) / len2, 0.0, 1.0)
			var d := pts[i].distance_to(a + ab * t)
			if d > far:
				far = d
				worst = i
		if worst >= 0:
			keep[worst] = 1
			stack.append(Vector2i(span.x, worst))
			stack.append(Vector2i(worst, span.y))
	var out := PackedVector3Array()
	for i in pts.size():
		if keep[i]:
			out.append(pts[i])
	return out


## Bring freight from the far side of the cross street, leaving room for the
## trailer behind the cab. Short feeds use the existing near approach.
static func freight_approach(
	feed: PackedVector3Array, path: PackedVector3Array
) -> PackedVector3Array:
	if feed.is_empty() or path.size() < 2 or path[0].distance_to(feed[0]) >= 3.:
		return path
	var points := PackedVector3Array()
	var start := RoadGeometry.length_of(feed) - 32.
	while start > 36.:
		points.append(RoadGeometry.point_along(feed, false, start))
		start -= 6.
	for distance in [32., 26., 20., 12., 6.]:
		points.append(RoadGeometry.point_along(feed, false, distance))
	points.append(feed[0])
	points.append(path[1])
	var entry := StreetTurn.keep_right(points)
	entry.resize(entry.size() - 1)
	entry.append_array(path.slice(1))
	return entry
