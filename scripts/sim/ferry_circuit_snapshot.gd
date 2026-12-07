class_name FerryCircuitSnapshot
extends RefCounted
## Rebuild the active and pending calls before terminal queues and the paid voyage.


static func capture(ferry: Ferry) -> Dictionary:
	return {
		"slips": ferry.voyage.end_slips.duplicate(),
		"pending": ferry.next_stops.map(func(id: int): return ferry.sim.map.towns[id].key),
		"departures": ferry.itinerary.pending.times.duplicate(),
	}


static func prepare(ferry: Ferry, route: MapData.Route, voyage: Dictionary) -> bool:
	var circuit = voyage.circuit
	var service = voyage.get("service")
	if (
		not circuit is Dictionary
		or not service is Dictionary
		or service.get("route") != route.key
		or not service.get("departures") is Array
	):
		return false
	var stops := read_stops(service.get("stops"), ferry)
	var legs := resolve_legs(stops, ferry)
	if legs.is_empty() or not CompanySnapshot._integer_in(voyage.get("call"), 0, stops.size() - 1):
		return false
	if voyage.get("phase") == "crossing":
		var previous := posmod(int(voyage.call) - 1, stops.size())
		if (
			legs[previous] != route
			or ferry.sim.map.towns[stops[previous]].key != voyage.get("from")
		):
			return false
	var slips = circuit.get("slips")
	if not slips is Array or slips.size() != 2:
		return false
	for end in 2:
		var town := ferry.sim.map.towns[route.a if end == 0 else route.b]
		if not CompanySnapshot._integer_in(slips[end], -1, town.slips.size() - 1):
			return false
	var pending = circuit.get("pending")
	var times = circuit.get("departures")
	if not pending is Array or not times is Array:
		return false
	var clock: Array[int] = []
	for minute in times:
		if not CompanySnapshot._integer_in(minute, 0, Timetable.DAY - 1):
			return false
		clock.append(int(minute))
	if not pending.is_empty():
		var ids := read_stops(pending, ferry)
		var next := resolve_legs(ids, ferry)
		if next.is_empty():
			return false
		ferry.itinerary.plan_circuit(ids, next, clock)
	elif not times.is_empty():
		return false
	ferry.itinerary.edited = true
	ferry.itinerary.set_circuit(stops, legs, int(voyage.call))
	ferry.route = route
	ferry.term_a = ferry.sim.terminals[route.a]
	ferry.term_b = ferry.sim.terminals[route.b]
	ferry.voyage.end_slips.assign(slips)
	ferry._build_yaws()
	for minute in service.departures:
		if not CompanySnapshot._integer_in(minute, 0, Timetable.DAY - 1):
			return false
	if ferry.schedule:
		ferry.schedule.stops.assign(service.stops if pending.is_empty() else pending)
		ferry.schedule.departures.assign(service.departures if pending.is_empty() else times)
	return true


static func read_stops(values: Variant, f: Ferry) -> Array[int]:
	var out: Array[int] = []
	if not values is Array or values.size() < 2:
		return out
	for key in values:
		if not key is String:
			return []
		var town := f.sim.map.town_by_key(key)
		if town == null or not f.sim.terminals.has(town.id):
			return []
		out.append(town.id)
	return out


static func resolve_legs(stops: Array[int], f: Ferry) -> Array[MapData.Route]:
	var routes: Array[MapData.Route] = []
	for i in stops.size():
		var route := f.sim.route_between(stops[i], stops[(i + 1) % stops.size()])
		if route == null:
			return []
		routes.append(route)
	return routes
