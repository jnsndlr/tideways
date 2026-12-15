extends "res://tests/support/company_snapshot_case.gd"
const Plan = preload("res://scripts/map/terminal_junction.gd")


func _initialize() -> void:
	_run.call_deferred()


func _network() -> Simulation:
	return _build_network(0)


func _build_network(open_lanes: int) -> Simulation:
	var region := TinyRegion.build(3)
	var town := region.map.towns[0]
	town.open_lanes = open_lanes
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
	_shared_arrival(false)
	_shared_arrival(true)
	_shared_arrival(true, false)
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


## Fill East's lane. A visiting articulated truck can reserve North's lane
## while the next ferry serves both destinations.
func _shared_network() -> Simulation:
	return _build_network(2)


func _shared_arrival(withdraw: bool, truck := true) -> void:
	var sim := _shared_network()
	_empty_queues(sim)
	var port: Terminal = sim.terminals[0]
	_step(sim.ferries[0])
	var circuit: Array[int] = [0, 1, 2]
	check(sim.reschedule(sim.ferries[0], circuit, []), "Serve both destinations")
	for i in port.slots_per_lane:
		_enqueue(port, 0)
	var rig := (
		VehicleFactory.from_parts(true, "tractor_day", 2, "trailer_container", 5)
		if truck
		else VehicleFactory.from_parts(false, "sedan_modern", 0)
	)
	sim.traffic.add_child(rig)
	rig.road_traffic = sim.road_traffic
	rig.dest = 1
	check(port.admissions.request(port, rig, 0), "Accept an overflow vehicle")
	var lane: TerminalLane = port.lanes[2][0]
	check(lane.approaching.has(rig.get_instance_id()), "Reserve North for East")
	check(lane.enroute == rig.slots, "Reserve the entire vehicle")
	rig.advance_service(DT)
	if withdraw:
		var alternate: Array[int] = [0, 2]
		check(sim.reschedule(sim.ferries[0], alternate, []), "Withdraw East during approach")
	var data := _save(sim)
	check(not data.is_empty(), "Capture the borrowed reservation")
	var copy := CompanySnapshot.restore(data, _shared_network, VehicleFactory.from_parts)
	check(copy != null, "Continue with a moving guest")
	if copy:
		check(_save(copy) == data, "Recover the same approach")
		var tick := _resolve_guest(sim, lane.v, withdraw, truck)
		var resumed := _resolve_guest(copy, lane.v, withdraw, truck)
		check(tick >= 0 and resumed == tick, "Resolve the reservation on the same tick")
		if not withdraw:
			var boarded := _load_shared_lane(sim)
			check(boarded >= 0 and _load_shared_lane(copy) == boarded, "Board on the same tick")
		var result := _save(sim)
		check(
			not result.is_empty() and _save(copy) == result,
			"Match the uninterrupted company and ledger"
		)
		if withdraw:
			var leaving := CompanySnapshot.restore(
				result, _shared_network, VehicleFactory.from_parts
			)
			check(leaving != null, "Continue after the vehicle turns back")
			if leaving:
				var reopened: Terminal = leaving.terminals[0]
				reopened.sort_overflow()
				check(reopened.admissions.left_today == int(truck), "Keep the truck loss count")
				check(leaving.ledger.revenue_total == 0, "No fare for the returning vehicle")
				leaving.free()
		copy.free()
	sim.free()


func _resolve_guest(sim: Simulation, offset: float, withdraw: bool, truck: bool) -> int:
	var port: Terminal = sim.terminals[0]
	var lane := port.lane_at_offset(offset)
	if not lane or lane.approaching.size() != 1:
		return -1
	var rig := instance_from_id(lane.approaching.keys()[0]) as Vehicle
	var losses := port.turned_recent
	check(port.admissions.left_today == 0, "No loss while the reservation is live")
	check((rig.trailer != null) == truck and rig.dest == 1, "Keep the vehicle and its destination")
	for tick in 1200:
		rig.advance_service(DT)
		if not lane.approaching.is_empty():
			continue
		check(lane.enroute == 0, "Release the reservation once")
		check(sim.ledger.cars_total == 0 and sim.ledger.revenue_total == 0, "No fare on arrival")
		check(
			port.admissions.left_today == int(withdraw and truck), "Count only the returning truck"
		)
		if withdraw:
			check(lane.queue.is_empty() and rig.is_leaving_terminal(), "No wrong ferry")
			check(port.turned_recent == losses + 1.0, "Report the lost vehicle once")
			return tick
		check(
			lane.queue.size() == 1 and lane.queue.front().vehicle_id == rig.get_instance_id(),
			"Queue the guest once"
		)
		return tick
	return -1


func _load_shared_lane(sim: Simulation) -> int:
	var port: Terminal = sim.terminals[0]
	var lane: TerminalLane = port.lanes[2][0]
	if lane.queue.size() != 1:
		return -1
	var rig := instance_from_id(lane.queue.front().vehicle_id) as Vehicle
	var boat := sim.ferries[0]
	for tick in 1500:
		_step(boat)
		if boat.aboard.size() == 8 and boat.boarding.count == 0:
			check(boat.aboard.count(rig) == 1 and rig.dest == 1, "Board the guest once for East")
			check(
				sim.ledger.cars_total == 8 and sim.ledger.revenue_total == 180,
				"Seven cars at $18 and one truck at $54"
			)
			return tick
	return -1
