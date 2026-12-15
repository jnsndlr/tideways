extends "res://tests/support/company_snapshot_case.gd"
const Plan = preload("res://scripts/map/terminal_junction.gd")


func _initialize() -> void:
	_run.call_deferred()


func _network() -> Simulation:
	var region := TinyRegion.build(3)
	var town := region.map.towns[0]
	town.plaza = Plan.new()
	town.plaza.build_for_town(town)
	var scenario := Scenario.from_network(region.map, ["Circuit ferry"], [2, 2, 2])
	scenario.fleet.resize(1)
	scenario.schedules.resize(1)
	var sim := Simulation.new(VehicleFactory.create, true)
	root.add_child(sim)
	sim.setup(region.map, region.terrain, scenario)
	return sim


func _run() -> void:
	var sim := _network()
	_empty_queues(sim)
	var port: Terminal = sim.terminals[0]
	var ferry := sim.ferries[0]
	# Settle the initial working ramp before editing the opening schedule.
	_step(ferry)
	for model: String in ["truck_box", "truck_step"]:
		var truck := VehicleFactory.from_parts(true, model, 1)
		sim.traffic.add_child(truck)
		truck.road_traffic = sim.road_traffic
		truck.dest = 1
		check(port.admissions.request(port, truck, 0), "Request " + model)
	var alternate: Array[int] = [0, 2]
	check(sim.reschedule(ferry, alternate, []), "Temporarily withdraw East Landing")
	port.admissions.retry(port)
	_check_suspension(port)
	var restored := _reopen(sim)
	if restored:
		_check_suspension(restored.terminals[0])
		var first := _resume(sim)
		var resumed := _resume(restored)
		check(first >= 0 and first == resumed, "Dispatch on the same tick")
		check(_save(sim) == _save(restored), "Same company after first payment")
		var paid := _reopen(restored)
		if paid:
			var last := _board_both(sim)
			var continued := _board_both(paid)
			check(last >= 0 and last == continued, "Finish boarding on the same tick")
			check(
				sim.ledger.snapshot(sim.map.routes) == paid.ledger.snapshot(paid.map.routes),
				"Same posted ledger"
			)
			paid.free()
		restored.free()
	sim.free()
	finish()


func _reopen(sim: Simulation) -> Simulation:
	var data := _save(sim)
	check(not data.is_empty(), "Capture company between dispatches")
	var copy := CompanySnapshot.restore(data, _network, VehicleFactory.from_parts)
	check(copy != null, "Continue the same service")
	if copy:
		check(_save(copy) == data, "Exact snapshot round trip")
	return copy


func _check_suspension(port: Terminal) -> void:
	check(port.lane_keys() == [2], "Only North Landing remains in service")
	check(port.admissions.waiting.size() == 1, "Retain one pending truck")
	for pending: Vehicle in port.admissions.waiting:
		check(
			pending.model == "truck_step" and pending.dest == 1, "Retain the requested destination"
		)
	var reservations := 0
	for group: Array in port.lanes.values():
		for lane: TerminalLane in group:
			for id: int in lane.approaching:
				var truck := instance_from_id(id) as Vehicle
				check(
					truck.model == "truck_box" and truck.dest == 1 and truck.entering_lot,
					"Keep the moving truck"
				)
				check(lane.enroute == truck.slots, "Reserve its full length once")
				reservations += 1
	check(reservations == 1, "Exactly one live reservation")


func _resume(sim: Simulation) -> int:
	var port: Terminal = sim.terminals[0]
	var circuit: Array[int] = [0, 1, 2]
	check(sim.reschedule(sim.ferries[0], circuit, []), "Resume on a shared circuit")
	check(port.lane_keys() == [1, 2], "Both destinations have lanes")
	for tick in 600:
		port.admissions.retry(port)
		_step(sim.ferries[0])
		if sim.ferries[0].boarding.count > 0:
			check(port.admissions.waiting.is_empty(), "Release the second truck")
			check(
				sim.ledger.cars_total == 1 and sim.ledger.revenue_total == 36, "First payment only"
			)
			return tick
	return -1


func _board_both(sim: Simulation) -> int:
	var boat := sim.ferries[0]
	var port: Terminal = sim.terminals[0]
	for tick in 800:
		_step(boat)
		if boat.aboard.size() == 2 and boat.boarding.count == 0:
			check(
				boat.aboard[0].model == "truck_box" and boat.aboard[1].model == "truck_step",
				"Board in order"
			)
			check(
				sim.ledger.cars_total == 2 and sim.ledger.revenue_total == 72,
				"Two fares exactly once"
			)
			check(
				port.turned_recent == 0 and port.total_queued() == 0, "No lost or duplicate trucks"
			)
			for group: Array in port.lanes.values():
				for lane: TerminalLane in group:
					check(lane.approaching.is_empty() and lane.enroute == 0, "Release reservations")
			return tick
	return -1
