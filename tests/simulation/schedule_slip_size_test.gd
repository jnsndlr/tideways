extends SceneTree
## A multi-stop schedule needs a suitable slip on every leg, including after the first.


class CountingSimulation:
	extends Simulation

	var lookups := 0

	func route_between(a: int, b: int) -> MapData.Route:
		lookups += 1
		return super.route_between(a, b)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var region := TinyRegion.build(3)
	var company := Scenario.from_network(region.map, ["Test ferry"], [4, 2, 2])
	var service := company.schedules[0]
	for island in region.map.towns:
		for slip in island.slips:
			slip.size = 2
	service.stops = [region.map.towns[0].key, region.map.towns[1].key, region.map.towns[2].key]
	service.departures = [390, 1085]
	var last := region.map.towns[2]
	# The 1 -> 2 leg is after the first and has a different berth from the 2 -> 0 leg.
	var berth := last.slips[last.slip_index(region.map.routes[2].id)]
	berth.size = 1
	var sim := CountingSimulation.new(VehicleFactory.create)
	root.add_child(sim)
	sim.setup(region.map, region.terrain, company)
	var rejected := sim.ferries.size() == 2
	for ferry in sim.ferries:
		rejected = rejected and ferry.fleet_key != service.boat
	sim.free()
	berth.size = 2
	sim = CountingSimulation.new(VehicleFactory.create)
	root.add_child(sim)
	sim.setup(region.map, region.terrain, company)
	var accepted := sim.ferries.size() == 3 and sim.ferries[0].fleet_key == service.boat
	if accepted:
		var ferry := sim.ferries[0]
		var ids: Array[int] = [0, 1, 2]
		accepted = ferry.timetable == service.departures and _check_choices(sim, ferry)
		accepted = accepted and not sim.reschedule(ferry, ids, [-1]) and not sim.reschedule(ferry, ids, [1440])
		# Another slip at the town that fits is used instead (TID-329)...
		berth.size = 1
		accepted = accepted and sim.stops_problem(ferry, ids) == ""
		# ...but with none big enough there, she's refused.
		for slip in last.slips:
			slip.size = 1
		var reason := "%s has no slip big enough for her" % last.name
		accepted = accepted and sim.stops_problem(ferry, ids) == reason
	sim.free()
	if not rejected or not accepted:
		push_error("Schedule spawn/edit failed to enforce both berths, preserve authored departures, or reject invalid inputs.")
		quit(1)
		return
	print("TEST PASSED")
	quit(0)


func _check_choices(sim: CountingSimulation, ferry: Ferry) -> bool:
	var origin := ferry.here().town
	var dest := sim.map.towns[(origin.id + 1) % 3]
	var via := sim.map.towns[(origin.id + 2) % 3]
	var targets: Array[int] = [dest.id]
	var route := sim.route_between(origin.id, dest.id)
	var terminal: Terminal = sim.terminals[dest.id]
	sim.terminals.erase(dest.id)
	var unknown := sim.leg_problem(ferry, -1, dest.id)
	var unopened := sim.leg_problem(ferry, dest.id, dest.id)
	sim.terminals[dest.id] = terminal
	var repeated := sim.leg_problem(ferry, dest.id, dest.id)
	var slip := dest.slips[dest.slip_index(route.id)]
	slip.routes.erase(route.id)
	var missing := sim.leg_problem(ferry, origin.id, dest.id)
	slip.routes.append(route.id)
	var index := sim.map.routes.find(route)
	sim.map.routes.remove_at(index)
	var unreachable := sim.leg_problem(ferry, origin.id, dest.id)
	var direct := sim.positioning_stop(ferry, targets)
	var hop := sim.positioning_hop(ferry, targets)
	sim.map.routes.insert(index, route)
	sim.lookups = 0
	var restored := sim.positioning_stop(ferry, targets)
	if sim.lookups != 1:
		push_error("Expected one positioning lookup, got %d" % sim.lookups)
		return false
	return (
		unknown == "Unknown stop"
		and unopened == "%s has no terminal yet" % dest.name
		and repeated == "%s is listed twice in a row" % dest.name
		and missing == "%s has no slip for this route" % dest.name
		and unreachable == "No route between %s and %s" % [origin.name, dest.name]
		and direct == -1
		and hop == via.id
		and restored == dest.id
	)
