class_name FerryFreeSailingSnapshot
extends RefCounted
## The route-independent steering order and the timetable to resume after it.
## The parent crossing record still owns the visible pose, cargo and accounts.


static func capture(f: Ferry) -> Dictionary:
	var plan := f.itinerary.suspended
	if plan == null or not f.manual or f.berth != FerryLayUp.Berth.FREE:
		return {}
	var join := {}
	if f.free_course.dock_join != null:
		var leg: MapData.Route = f.free_course.dock_join.route
		join = {
			"route": leg.key,
			"distance": f.free_course.dock_join.distance,
			"from": f.sim.map.towns[f.free_course.dock_join.from_town].key,
			"to": f.sim.map.towns[f.free_course.dock_join.to_town].key,
			"slip": f.free_course.dock_join.slip,
		}
	var path := []
	for point in f.free_course.path:
		path.append([point.x, point.y])
	return {
		"target": SnapshotVector3.encode(f.free_course.target),
		"path": path,
		"waypoint": f.free_course.waypoint,
		"yaw": f.free_course.yaw,
		"stuck": f.free_course.stuck,
		"join": join,
		"resume": f.manual_orders.resume_due,
		"stops": plan.stops.map(func(id): return f.sim.map.towns[id].key),
		"departures": plan.times.duplicate(),
		"stranded_cars": f.stranded_cars,
		"stranded_walkers": f.stranded_walk_ons,
		"refunds": f.stranded_refunds,
	}


## Set up the diverted service before terminal lanes are rebuilt in the private world.
static func prepare(r: Variant, service: Variant, f: Ferry) -> bool:
	if not r is Dictionary or not service is Dictionary or service.get("departures") != []:
		return false
	var stops := FerryCircuitSnapshot.read_stops(service.get("stops"), f)
	var original := FerryCircuitSnapshot.read_stops(r.get("stops"), f)
	if stops.is_empty() or original.is_empty() or not r.get("departures") is Array:
		return false
	var times: Array[int] = []
	for minute in r.departures:
		if not CompanySnapshot._integer_in(minute, 0, Timetable.DAY - 1):
			return false
		times.append(int(minute))
	var legs := FerryCircuitSnapshot.resolve_legs(original, f)
	var active_legs := FerryCircuitSnapshot.resolve_legs(stops, f)
	if legs.is_empty() or active_legs.is_empty():
		return false
	if not _restore_navigation(r, f):
		return false
	f.itinerary.suspended = FerryItinerary.Plan.new(original, legs, times)
	f.itinerary.set_circuit(stops, active_legs)
	f.manual_orders.manual = true
	f.free_sail = true
	return true


static func _restore_navigation(r: Dictionary, f: Ferry) -> bool:
	if not (
		SnapshotVector3.valid(r.get("target"))
		and r.target[1] == 0
		and r.get("path") is Array
		and r.path.size() >= 2
		and CompanySnapshot._integer_in(r.get("waypoint"), 1, r.path.size() - 1)
		and FerryCrossingSnapshot._number(r.get("yaw"))
		and FerryCrossingSnapshot._number(r.get("stuck"))
		and r.stuck >= 0
		and CompanySnapshot._integer_in(r.get("stranded_cars"), 0, 9007199254740991)
		and CompanySnapshot._integer_in(r.get("stranded_walkers"), 0, 9007199254740991)
		and FerryCrossingSnapshot._number(r.get("refunds"))
		and r.refunds >= 0
		and r.get("join") is Dictionary
		and r.get("resume") is bool
	):
		return false
	var path := PackedVector2Array()
	for p in r.path:
		if not p is Array or p.size() != 2 or not SnapshotVector3.valid([p[0], 0, p[1]]):
			return false
		path.append(Vector2(p[0], p[1]))
	var target := SnapshotVector3.decode(r.target)
	var dock_join: FerryFreeCourse.DockJoin
	if not r.join.is_empty():
		dock_join = _read_join(r.join, f, target)
		if dock_join == null:
			return false
	f.free_course.target = target
	f.free_course.dock_join = dock_join
	if dock_join:
		f.manual_orders.manual_target = dock_join.to_town
		f.manual_orders.manual_slip = dock_join.slip
	f.free_course.path = path
	f.free_course.waypoint = int(r.waypoint)
	f.free_course.yaw = r.yaw
	f.free_course.stuck = r.stuck
	f.manual_orders.resume_due = r.resume
	f.manual_orders.stranded_cars = int(r.stranded_cars)
	f.manual_orders.stranded_walk_ons = int(r.stranded_walkers)
	f.manual_orders.stranded_refunds = r.refunds
	return true


static func _read_join(join: Dictionary, f: Ferry, target: Vector3) -> FerryFreeCourse.DockJoin:
	if not join.get("from") is String or not join.get("to") is String:
		return null
	var from := f.sim.map.town_by_key(join.from)
	var to := f.sim.map.town_by_key(join.to)
	if from == null or to == null or from == to or not f.sim.terminals.has(to.id):
		return null
	var route := f.sim.route_between(from.id, to.id)
	if (
		route == null
		or join.get("route") != route.key
		or not (
			FerryCrossingSnapshot._number(join.get("distance"))
			and join.distance >= 0
			and join.distance <= route.length
			and FerryLayUpSnapshot._slip(join.get("slip"), f.sim.terminals[to.id], f)
		)
	):
		return null
	var approach := route.curve.sample_baked(join.distance)
	if not Vector2(approach.x, approach.z).is_equal_approx(Vector2(target.x, target.z)):
		return null
	return FerryFreeCourse.DockJoin.new(route, join.distance, from.id, to.id, int(join.slip))
