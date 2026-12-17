extends "res://tests/support/company_snapshot_case.gd"
## Use real demand and a fixed vehicle factory to exercise a blocked articulated arrival.
const Plan = preload("res://scripts/map/terminal_junction.gd")
var _paired := false


func _initialize() -> void:
	_run.call_deferred()


func _truck(_spec: VehicleSpec, _appearance: RandomNumberGenerator) -> Vehicle:
	return VehicleFactory.from_parts(true, "tractor_day", 2, "trailer_container", 5)


func _network() -> Simulation:
	return _build_network(0)


func _build_network(open_lanes: int) -> Simulation:
	var region := TinyRegion.build(3)
	var town := region.map.towns[0]
	town.open_lanes = open_lanes
	town.trial_signal = _paired
	town.trial_paired_readers = _paired
	town.trial_queue_following = _paired
	town.trial_street_entry = _paired
	town.construction_staging_lanes = 1
	town.lane_extension_price = 2500
	town.plaza = Plan.new()
	town.plaza.build_for_town(town)
	var sim := Simulation.new(_truck, true, true, Passenger.create)
	root.add_child(sim)
	sim.setup(region.map, region.terrain)
	return sim


func _street_queue() -> void:
	var sim := _network()
	_empty_queues(sim)
	var port: Terminal = sim.terminals[0]
	var dest := port.lane_keys()[0]
	var group: Array = port.lanes[dest]
	var lead := VehicleFactory.from_parts(true, "truck_box", 1)
	var following := VehicleFactory.from_parts(true, "truck_step", 1)
	var fresh := VehicleFactory.from_parts(false, "suv_offroad", 1)
	for car: Vehicle in [lead, following, fresh]:
		sim.traffic.add_child(car)
		car.road_traffic = sim.road_traffic
		car.dest = dest
	check(port.admissions.request(port, lead, 0), "Send the first truck")
	check(
		port.admissions.request(port, following, 0) and port.admissions.waiting.has(following),
		"Keep the second truck off the occupied approach"
	)
	check(
		not port.admissions.request(port, fresh, 0),
		"No new car may appear through a dispatched truck"
	)
	fresh.free()
	var first: TerminalLane
	for lane: TerminalLane in group:
		if lane.approaching.has(lead.get_instance_id()):
			first = lane
		else:
			var parked := _truck(null, null)
			sim.traffic.add_child(parked)
			parked.dest = dest
			parked.lane_v = lane.v
			parked.position = port.queue_position(lane.v, 0, parked)
			lane.enqueue(parked.get_instance_id(), parked.slots)
	for tick in 30:
		lead.advance_service(1.0 / 30.0)
	port.admissions.retry(port)
	check(
		(
			first != null
			and following.entering_lot
			and not first.approaching.has(following.get_instance_id())
		),
		"Use an open alternative while the first truck is still en route"
	)
	sim.free()


func _run() -> void:
	_check_stages()
	_street_queue()
	_competing_arrivals()
	_check_waiting_save()
	_paired = true
	_check_last_reservation()
	_check_stages()
	_check_waiting_save()
	finish()


func _check_waiting_save() -> void:
	var sim := _network()
	_empty_queues(sim)
	var port: Terminal = sim.terminals[0]
	check(port.buy_holding_lane(), "Begin staging at a two-destination port")
	for group: Array in port.lanes.values():
		for lane: TerminalLane in group:
			if lane in port.staging_lanes:
				continue
			for i in 5:
				var car := VehicleFactory.from_parts(false, "sedan_compact", 1)
				car.road_traffic = sim.road_traffic
				sim.traffic.add_child(car)
				car.dest = port.lanes.find_key(group)
				car.lane_v = lane.v
				car.lot_arrival = sim.abs_minutes()
				# Match prefill and Continue on lanes set back from paired slips.
				car.position = port.queue_position(lane.parking_v, i, car, lane.stop_line)
				car.rotation.y = atan2(port.town.dock_dir.x, port.town.dock_dir.z)
				car.straighten()
				lane.enqueue(car.get_instance_id(), car.slots)

	var tick := 1440
	while port.admissions.waiting.is_empty() and tick < 1600:
		port.advance_arrivals(tick)
		tick += 1
	if port.admissions.waiting.is_empty():
		check(false, "A truck should wait")
		sim.free()
		return
	var truck: Vehicle = port.admissions.waiting.keys()[0]
	check(truck.trailer != null and not truck.is_queued_for_deletion(), "Keep the blocked rig")
	check(port.turned_recent == 0, "Waiting is not a lost customer")
	check(truck.path.is_empty() and not truck.is_inside_tree(), "No unsafe turn or occupied street")
	_check_readers(port)
	var saved := _save(sim)
	check(not saved.is_empty(), "Capture the company while the rig waits")
	var invalid := saved.duplicate(true)
	invalid.terminals[port.town.key].holding.waiting_trucks[0].approach = -1
	check(
		CompanySnapshot.restore(invalid, _network, VehicleFactory.from_parts) == null,
		"Reject an invalid approach"
	)
	var abandoned := CompanySnapshot.restore(saved, _network, VehicleFactory.from_parts)
	if abandoned:
		var pending: WeakRef = weakref(abandoned.terminals[0].admissions.waiting.keys()[0])
		var site: Terminal = abandoned.terminals[0]
		var routes := site.lane_keys()
		var suspended: Array[int] = []
		site.relane(suspended)
		site.admissions.retry(site, truck.lot_arrival + 1)
		check(site.admissions.waiting.size() == 1, "Keep the truck while service is suspended")
		site.relane(routes)
		abandoned.free()
		check(pending.get_ref() == null, "Release a waiting rig at shutdown")
	else:
		check(false, "Restore before shutdown")
	_check_timeout(saved)
	var copy := CompanySnapshot.restore(saved, _network, VehicleFactory.from_parts)
	check(copy != null, "Continue with a waiting truck")
	if copy:
		var restored: Terminal = copy.terminals[0]
		check(_save(copy) == saved, "Company and all reservations survive reopening")
		check(restored.admissions.waiting.size() == 1, "One pending rig")
		if restored.admissions.waiting.size() == 1:
			var other: Vehicle = restored.admissions.waiting.keys()[0]
			check(
				(
					restored.admissions.waiting[other] == port.admissions.waiting[truck]
					and other.dest == truck.dest
				),
				"Keep the approach"
			)
			check(
				VehiclePartsSnapshot.capture(truck) == VehiclePartsSnapshot.capture(other),
				"Keep the same rig"
			)
			_release(port, truck, tick)
			_release(restored, other, tick)
			check(
				not _save(sim).is_empty() and _save(sim) == _save(copy),
				"Identical queue and ledger after release"
			)
		copy.free()
	sim.free()


func _release(port: Terminal, truck: Vehicle, tick: int) -> void:
	port.advance_arrivals(tick)
	check(port.admissions.waiting.has(truck), "Retry without losing the rig")
	for lane: TerminalLane in port.lanes[truck.dest]:
		if lane not in port.staging_lanes:
			instance_from_id(lane.take_front()).free()
	port.advance_arrivals(tick + 1)
	check(port.admissions.waiting.is_empty(), "Use the first safe opening")
	check(truck.visible and truck.entering_lot, "Enter through the booth")
	port.advance_arrivals(tick + 2)
	var slots := 0
	for lane: TerminalLane in port.lanes[truck.dest]:
		if lane.approaching.has(truck.get_instance_id()):
			check(lane not in port.staging_lanes, "Keep out of the worksite")
			slots += lane.enroute
	check(slots == truck.slots, "Reserve exactly once")
	check(port.sim.ledger.today.purchases == 2500, "Charge the expansion once")
	for step in 3000:
		if truck.path.is_empty():
			break
		truck.advance_service(1.0 / 30.0)
	var parked := port.lane_at_offset(truck.lane_v)
	check(truck.path.is_empty() and parked != null, "Reach the assigned lane")
	if parked:
		check(
			parked.queue.back().vehicle_id == truck.get_instance_id() and parked.enroute == 0,
			"Convert the reservation into one parked truck"
		)


func _check_timeout(saved: Dictionary) -> void:
	var sim := CompanySnapshot.restore(saved, _network, VehicleFactory.from_parts)
	if not sim:
		check(false, "Restore before timeout")
		return
	var term: Terminal = sim.terminals[0]
	var truck: Vehicle = term.admissions.waiting.keys()[0]
	var deadline := truck.lot_arrival + term.admissions.WAIT_MINUTES
	var inspector := TerminalInspectorRows.new(term.town, term, sim, sim.wildlife, true)
	var titles := []
	var losses := []
	inspector.layout_changed.connect(
		func(rows: Array):
			for row in rows:
				titles.append(row[0])
	)
	inspector.value_changed.connect(
		func(i: int, value: String):
			if titles[i] == "Trucks left today":
				losses.append(value)
	)
	inspector.refresh()
	var before := sim.ledger.revenue_total
	term.admissions.retry(term, deadline - .25)
	check(
		term.admissions.waiting.size() == 1 and term.admissions.left_today == 0,
		"Wait through the final tick"
	)
	term.admissions.retry(term, deadline)
	term.admissions.retry(term, deadline + .25)
	check(sim.ledger.revenue_total == before, "An expired truck pays no fare")
	check(
		(
			term.admissions.waiting.is_empty()
			and term.admissions.left_today == 1
			and term.turned_recent == 1.0
		),
		"Count an expired truck once"
	)
	sim.minutes += .25
	inspector.refresh()
	inspector.refresh()
	check(losses == ["1"], "Report the lost truck once in the inspector")
	inspector = null
	var restored := CompanySnapshot.restore(_save(sim), _network, VehicleFactory.from_parts)
	check(restored != null, "Continue after timeout")
	if restored:
		var site: Terminal = restored.terminals[0]
		check(
			site.admissions.left_today == 1 and site.admissions.waiting.is_empty(),
			"No resurrection or second loss"
		)
		restored.minutes = 1439.99
		restored.advance_service(0.02 / Units.MINUTES_PER_SECOND)
		check(site.admissions.left_today == 0, "Reset the daily count at midnight")
		restored.free()
	sim.free()


func _check_stages() -> void:
	var sim := _network()
	_empty_queues(sim)
	var port: Terminal = sim.terminals[0]
	var initial := port.capacity()
	var balance := sim.available_cash
	check(port.buy_holding_lane(), "Begin a staged expansion")
	var rig := _truck(null, null)
	sim.traffic.add_child(rig)
	rig.road_traffic = sim.road_traffic
	rig.dest = port.lane_keys()[0]
	check(port.admissions.request(port, rig, 0) and rig.entering_lot, "Reserve an open lane")
	for stage in [
		Terminal.WorkStage.DRAINING,
		Terminal.WorkStage.ARRIVING,
		Terminal.WorkStage.PAVING,
		Terminal.WorkStage.LEAVING,
		Terminal.WorkStage.OPEN
	]:
		check(port.work_stage == stage, "Expected construction stage %s" % stage)
		var data := _save(sim)
		var copy := CompanySnapshot.restore(data, _network, VehicleFactory.from_parts)
		check(copy != null, "Continue at stage %s" % stage)
		if copy == null:
			break
		var restored: Terminal = copy.terminals[0]
		check(_save(copy) == data, "No lost traffic or construction state")
		check(
			restored.town.plaza.gates == port.town.plaza.gates,
			"Restore the same readers at stage %s" % stage
		)
		check(
			copy.available_cash == balance - 2500 and copy.ledger.today.purchases == 2500,
			"One charge"
		)
		check(restored.work_stage == stage, "Preserve work stage")
		_check_access(restored)
		sim.free()
		sim = copy
		port = restored
		var minutes := Terminal.BUILD_MINUTES
		match stage:
			Terminal.WorkStage.DRAINING:
				minutes = 1
			Terminal.WorkStage.ARRIVING:
				minutes = Terminal.ARRIVAL_MINUTES + 1
			Terminal.WorkStage.PAVING:
				minutes = port.build_remaining - Terminal.DEPARTURE_MINUTES + 1
		port.advance_service(minutes / Units.MINUTES_PER_SECOND)
	check(
		port.capacity() == initial + port.slots_per_lane and port.staging_lanes.is_empty(),
		"Open one lane and release the crew"
	)
	if sim.moving_vehicles.size() == 1:
		rig = sim.moving_vehicles.front()
		for step in 3000:
			if rig.path.is_empty():
				break
			rig.advance_service(1.0 / 30.0)
		var parked := port.lane_at_offset(rig.lane_v)
		check(
			(
				parked != null
				and parked.enroute == 0
				and parked.queue.size() == 1
				and parked.queue.front().vehicle_id == rig.get_instance_id()
			),
			"Park the restored truck once"
		)
	sim.free()


func _check_access(restored: Terminal) -> void:
	var moving := restored.sim.moving_vehicles
	check(moving.size() == 1, "Restore one moving truck")
	if moving.size() != 1:
		return
	var rig: Vehicle = moving.front()
	var reservations := 0
	for lane: TerminalLane in restored.lanes[rig.dest]:
		if lane.approaching.has(rig.get_instance_id()):
			check(
				lane not in restored.staging_lanes and lane.enroute == rig.slots,
				"Reserve outside the closure"
			)
			reservations += 1
	check(reservations == 1, "Keep one reservation")
	_check_readers(restored)


func _check_readers(restored: Terminal) -> void:
	var reader := preload("res://scripts/sim/plaza_attendant.gd").new(restored.town.plaza.gates)
	for group: Array in restored.lanes.values():
		for side in [-1, 1]:
			check(
				reader.supports_destination(group, restored.staging_lanes, side),
				"Retain truck access"
			)


func _two_lanes() -> Simulation:
	return _build_network(2)


func _arrival(port: Terminal, car: Vehicle, destination: int) -> bool:
	port.sim.traffic.add_child(car)
	car.road_traffic = port.sim.road_traffic
	car.dest = destination
	return port.admissions.request(port, car, 0)


## One lane per destination. A fresh sedan fits before the waiting rig does.
func _competing_arrivals() -> void:
	var sim := _two_lanes()
	_empty_queues(sim)
	var port: Terminal = sim.terminals[0]
	var lane: TerminalLane = port.lanes[1][0]
	# Start with one free slot and a settled queue, as Continue restores parked cars.
	for i in range(port.slots_per_lane - 1):
		var parked := _enqueue(port, i % 2)
		parked.position = port.queue_position(lane.parking_v, i, parked, lane.stop_line)
	var rig := _truck(null, null)
	check(_arrival(port, rig, 1), "Keep demand while the rig cannot fit")
	check(port.admissions.waiting.has(rig), "Wait for space in the correct destination")
	var box := VehicleFactory.from_parts(true, "truck_box", 1)
	check(_arrival(port, box, 1) and box.slots == 2, "Queue a shorter truck behind the rig")
	check(rig.slots == 3, "Exercise two partial openings before the rig fits")
	_protect_space(port)
	var copy := CompanySnapshot.restore(_save(sim), _two_lanes, VehicleFactory.from_parts)
	check(copy != null, "Continue while a truck is collecting space")
	if copy:
		check(_save(sim) == _save(copy), "Same pending demand and parked queue")
		_finish_wait(port)
		_finish_wait(copy.terminals[0])
		var after := _save(sim)
		check(not after.is_empty() and after == _save(copy), "Same dispatches and ledger")
		copy.free()
	sim.free()


func _protect_space(port: Terminal) -> void:
	port.admissions.retry(port)
	var car := VehicleFactory.from_parts(false, "sedan_compact", 1)
	check(not _arrival(port, car, 1), "Protect space for the older truck")
	car.free()
	var lane: TerminalLane = port.lanes[1][0]
	check(lane.enroute == 0 and port.admissions.waiting.size() == 2, "No partial reservation")


func _finish_wait(port: Terminal) -> void:
	var lane: TerminalLane = port.lanes[1][0]
	instance_from_id(lane.take_front()).free()
	_protect_space(port)
	var other := VehicleFactory.from_parts(false, "sedan_compact", 1)
	check(_arrival(port, other, 2) and other.entering_lot, "Keep the other destination open")
	var independent: TerminalLane = port.lanes[2][0]
	check(independent.approaching.has(other.get_instance_id()), "Reserve the independent lane")
	if port.admissions.waiting.size() != 2:
		return
	var rig: Vehicle = port.admissions.waiting.keys()[0]
	var box: Vehicle = port.admissions.waiting.keys()[1]
	check(rig.trailer != null and box.model == "truck_box", "Keep dispatch order through Continue")
	instance_from_id(lane.take_front()).free()
	port.admissions.retry(port)
	check(rig.entering_lot and port.admissions.waiting.has(box), "Use the first clear turn")
	check(other.entering_lot and independent.enroute == other.slots, "Both readers stay active")
	port.admissions.retry(port)
	check(lane.approaching.has(rig.get_instance_id()) and lane.enroute == 3, "Reserve once")
	check(lane.queued_slots() + lane.enroute == port.slots_per_lane, "Fill the lane exactly")

	for step in 3000:
		if rig.path.is_empty() and other.path.is_empty():
			break
		if not other.path.is_empty():
			other.advance_service(1.0 / 30.0)
		if not rig.path.is_empty():
			rig.advance_service(1.0 / 30.0)
	check(lane.enroute == 0 and lane.queued_slots() == port.slots_per_lane, "Park the rig first")
	for i in box.slots:
		instance_from_id(lane.take_front()).free()
		port.admissions.retry(port)
	check(box.entering_lot and port.admissions.waiting.is_empty(), "Release the second truck")
	check(
		lane.approaching.has(box.get_instance_id()) and lane.enroute == box.slots,
		"Reserve the next opening once"
	)


## Continue between reserving the final two spaces and reaching the reader.
func _check_last_reservation() -> void:
	var sim := _network()
	_empty_queues(sim)
	var port: Terminal = sim.terminals[0]
	var dest := port.lane_keys()[0]
	var lane: TerminalLane = port.lanes[dest][0]
	lane.stop_line = TerminalLane.MAX_STOP_LINE
	for i in 5:
		var car := _enqueue(port, 0)
		car.position = port.queue_position(lane.v, i, car, lane.stop_line)
	var box := VehicleFactory.from_parts(true, "truck_box", 0)
	box.dest = dest
	box.road_traffic = sim.road_traffic
	sim.traffic.add_child(box)
	var path := PackedVector3Array()
	for u in [-135., -95., -83., -73.]:
		path.append(port.lot_point(lane.v, u))
	lane.reserve_arrival(box.get_instance_id(), box.slots, false)
	port.depart_for_lot(box, lane, path)
	check(lane.stop_line < TerminalLane.MAX_STOP_LINE, "Queue advances before truck arrives")
	var saved := _save(sim)
	var copy := CompanySnapshot.restore(saved, _network, VehicleFactory.from_parts)
	check(copy != null, "Continue with the last spaces reserved")
	if copy:
		var restored: TerminalLane = copy.terminals[0].lanes[dest][0]
		check(restored.queued_slots() == 5 and restored.enroute == 2, "Count reservation once")
		for world: Simulation in [sim, copy]:
			for tick in 240:
				for car: Vehicle in world.traffic.get_children():
					if not car.path.is_empty():
						car.advance_service(1. / 30.)
		check(restored.queued_slots() == 7 and restored.enroute == 0, "Truck joins once")
		check(_save(sim) == _save(copy), "Same parked company after Continue")
		copy.free()
	sim.free()
