extends RefCounted
## One departure can share a queue only among stops reached before returning here.
## Keep live lane ordering and the timetable preview on the same allocation rule.

var destinations: Array[int] = []
var _calls: Array[Array] = []


func _init(
	map: MapData,
	town: MapData.Town,
	fleet: Array[Ferry],
	edit: Ferry = null,
	draft: Array[int] = []
) -> void:
	var served: Array[int] = []
	for ferry in fleet:
		if ferry != edit and (not ferry.assigned or ferry.manual):
			continue
		var stops := ferry.stops
		if edit != null:
			stops = draft if ferry == edit else ferry.itinerary.planned_stops()
		for i in stops.size():
			if stops[i] != town.id:
				continue
			var call := FerryItinerary.before_return(stops, i)
			_calls.append(call)
			for dest in call:
				if dest not in served:
					served.append(dest)
	# Direct routes in slip order, then through destinations in fleet order.
	for rid in town.route_ids():
		var route := map.routes[rid]
		var other := route.b if route.a == town.id else route.a
		if other in served and other not in destinations:
			destinations.append(other)
	for dest in served:
		if dest not in destinations:
			destinations.append(dest)


func stranded(term: Terminal) -> int:
	# relane retains the actual groups when no reallocation is needed. Otherwise
	# it distributes paved lanes left to right, including temporary closures.
	var hosts: Array[int] = []
	if TerminalLane.keep_groups(term.lanes, destinations):
		for dest in destinations:
			if not term.lanes[dest].is_empty():
				hosts.append(dest)
	else:
		var paved := 0
		for group in term.lanes.values():
			paved += group.size()
		hosts = destinations.slice(0, paved)
	for dest in destinations:
		if dest not in hosts and not _shares_departure(dest, hosts):
			return dest
	return MapData.NO_ROUTE


func _shares_departure(dest: int, hosts: Array[int]) -> bool:
	for call in _calls:
		if dest in call and hosts.any(func(host: int) -> bool: return host in call):
			return true
	return false
