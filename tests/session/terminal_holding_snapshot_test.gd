extends "res://tests/support/terminal_snapshot_case.gd"
## Compare a purchased lane still being paved and already open in fresh simulations.


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var live := _world()
	var port: Terminal = live.terminals[0]
	var initial := port.capacity()
	var cash := live.ledger.cash
	check(port.buy_holding_lane(), "Purchase a holding lane from the real catalogue")
	var charge := live.ledger.today["purchases"] as float
	check(charge == 150 and live.ledger.cash == cash - charge, "Purchase posts exactly once")
	port.advance_service(1.0 / Units.MINUTES_PER_SECOND)
	port.advance_service((Terminal.ARRIVAL_MINUTES + 1) / Units.MINUTES_PER_SECOND)
	check(port.work_stage == Terminal.WorkStage.PAVING, "Capture construction in progress")
	var paving := _record(port)
	port.advance_service(Terminal.BUILD_MINUTES / Units.MINUTES_PER_SECOND)
	check(port.capacity() == initial + port.slots_per_lane, "Paving opens one lane")
	var open := _record(port)
	var expected := _board(port)
	live.free()
	_compare(paving, open, expected, true)
	_compare(open, open, expected, false)
	_check_json_boundaries()
	_check_staging()
	_check_moving_traffic()
	_check_two_arrivals()
	_check_setback()
	_check_overnight_wait()
	finish()


func _check_json_boundaries() -> void:
	var live := _world()
	var port: Terminal = live.terminals[0]
	port.buy_holding_lane()
	port.advance_service(1.0 / Units.MINUTES_PER_SECOND)
	port._spawn_acc = 1.0 - pow(2.0, -53)
	port._pax_spawn_acc = port._spawn_acc
	port.build_remaining = Terminal.BUILD_MINUTES - Terminal.ARRIVAL_MINUTES + pow(2.0, -46)
	for stage in [Terminal.WorkStage.ARRIVING, Terminal.WorkStage.PAVING]:
		var saved := _record(port).holding as Dictionary
		var fresh := _world()
		var target: Terminal = fresh.terminals[0]
		check(
			TerminalHoldingSnapshot.restore(saved, target, VehicleFactory.from_parts),
			"Accept phase and demand boundaries after JSON rounding"
		)
		check(target.work_stage == stage, "Keep the construction phase until its next advance")
		fresh.free()
		if stage == Terminal.WorkStage.ARRIVING:
			port.advance_service(1.0 / Units.MINUTES_PER_SECOND)
			port.build_remaining = Terminal.DEPARTURE_MINUTES + pow(2.0, -48)
	live.free()


func _check_staging() -> void:
	var live := _world(false, true)
	var port: Terminal = live.terminals[0]
	check(port.buy_holding_lane(), "Buy an extension that stages in an existing holding lane")
	var lane := port.staging_lanes[0]
	check(not lane.queue.is_empty(), "Allow waiting traffic while the crew drains the lane")
	var draining := _record(port).holding as Dictionary
	while not lane.queue.is_empty():
		instance_from_id(lane.take_front()).free()
	port.advance_service(1.0 / Units.MINUTES_PER_SECOND)
	var fresh := _world(false, true)
	var target: Terminal = fresh.terminals[0]
	var arriving := _record(port).holding as Dictionary
	var broken := arriving.duplicate(true)
	var rows: Array = broken.lanes.values()[0]
	rows[0].vehicles.append(rows[1].vehicles.pop_front())
	check(
		not TerminalHoldingSnapshot.restore(broken, target, VehicleFactory.from_parts),
		"Reject vehicles in a staging lane already occupied by the construction crew"
	)
	check(
		TerminalHoldingSnapshot.restore(draining, target, VehicleFactory.from_parts),
		"Restore the draining lane with its waiting vehicles"
	)
	check(_record(target).holding == draining, "Keep the crew's actual physical staging position")
	fresh.free()
	live.free()


func _check_moving_traffic() -> void:
	var live := _world()
	var port: Terminal = live.terminals[0]
	port._spawn_car()
	check(live.moving_vehicles.size() == 1, "A road arrival reserves a real lane")
	if live.moving_vehicles.is_empty():
		live.free()
		return
	var car: Vehicle = live.moving_vehicles.front()
	check(car.entering_lot, "A new road arrival crosses the booths")
	for transfer in [false, true]:
		if transfer:
			var previous := car.lot_arrival
			var source := port.lane_at_offset(car.lane_v)
			source.queue.erase(source.queue.back())
			port._redirect_guest(car)
			check(car.lot_arrival == previous, "Changing lanes keeps the original arrival")
		car.advance_service(0.05)
		for parking in [false, true]:
			check(
				car.entering_lot == (not transfer and not parking),
				"Only road arrivals use the booths"
			)
			_compare_moving(port, car, parking)
			if not parking:
				for frame in 4000:
					if _reserved_lane(port, car) == null:
						break
					car.advance_service(0.05)
		for frame in 4000:
			if car.path.is_empty():
				break
			car.advance_service(0.05)
		check(car.path.is_empty(), "Uninterrupted vehicle finishes parking")
	live.free()


func _check_setback() -> void:
	var live := _world()
	var port: Terminal = live.terminals[0]
	var lane: TerminalLane = port.lanes[port.lane_keys()[0]][0]
	lane.stop_line = Layout.SLOT
	var saved: Dictionary = _record(port).holding
	var fresh := _world()
	var target: Terminal = fresh.terminals[0]
	var before := _record(target)
	var damaged := saved.duplicate(true)
	damaged.lanes.values()[0][0].stop_line = TerminalLane.MAX_STOP_LINE + 1.0
	check(
		not TerminalHoldingSnapshot.restore(damaged, target, VehicleFactory.from_parts),
		"Refuse a stop line beyond the available staging area"
	)
	check(_record(target) == before, "A bad setback leaves the original lot intact")
	check(
		TerminalHoldingSnapshot.restore(saved, target, VehicleFactory.from_parts),
		"Reopen a lane held short for a turning trailer"
	)
	var copy := target.lane_at_offset(lane.v)
	check(copy.stop_line == Layout.SLOT, "Restore a partial setback on the same lane")
	if not copy.queue.is_empty():
		var car := instance_from_id(copy.queue[0].vehicle_id) as Vehicle
		var expected := target.queue_position(copy.v, 0, car) - target.town.dock_dir * Layout.SLOT
		check(car.position.is_equal_approx(expected), "Place the car behind the normal stop line")
	fresh.free()
	live.free()


func _check_two_arrivals() -> void:
	var live := _world()
	var port: Terminal = live.terminals[0]
	for group: Array in port.lanes.values():
		for lane: TerminalLane in group:
			while not lane.queue.is_empty():
				instance_from_id(lane.take_front()).free()
	# Both start at once here. inbound_merge_continue_test covers waiting for the street.
	port.town.trial_street_entry = false
	for i in 2:
		port._spawn_car()
	check(live.moving_vehicles.size() == 2, "Two road arrivals are in flight")
	if live.moving_vehicles.size() != 2:
		live.free()
		return
	_check_aisle_order(port)
	var fresh := _world(true)
	var target: Terminal = fresh.terminals[fresh.map.town_by_key(port.town.key).id]
	check(
		TerminalHoldingSnapshot.restore(_record(port).holding, target, VehicleFactory.from_parts),
		"Restore two active vehicles across physical lanes"
	)
	var original: Array[Vehicle] = live.moving_vehicles.duplicate()
	var copy: Array[Vehicle] = fresh.moving_vehicles.duplicate()
	if copy.size() == 2:
		for frame in 4000:
			for i in 2:
				if not original[i].path.is_empty():
					original[i].advance_service(0.05)
				if not copy[i].path.is_empty():
					copy[i].advance_service(0.05)
			if live.moving_vehicles.is_empty() and fresh.moving_vehicles.is_empty():
				break
		for i in 2:
			check(original[i].path.is_empty() and copy[i].path.is_empty(), "Both arrivals complete")
			check(
				(
					original[i].model == copy[i].model
					and original[i].position.is_equal_approx(copy[i].position)
				),
				"Keep vehicle processing order and final parking position"
			)
		check(
			_record(target).holding == _record(port).holding,
			"Both runs end with the same lane reservations, wait times and queue order"
		)
	else:
		check(false, "Restore both arrivals")
	fresh.free()
	live.free()


## The second vehicle in scene order reaches the shared aisle first.
func _check_aisle_order(port: Terminal) -> void:
	var cars := port.sim.moving_vehicles
	var first := cars[1].get_instance_id()
	var second := cars[0].get_instance_id()
	var aisle := port.sim.road_traffic.booth_aisle
	var a := Vector3(-4, 0, 0)
	var b := Vector3(4, 0, 0)
	check(aisle.allows(first, a, b), "First request enters")
	check(not aisle.allows(second, b, a), "Opposing arrival waits")
	var saved: Dictionary = _record(port).holding
	var fresh := _world(true)
	var target: Terminal = fresh.terminals[fresh.map.town_by_key(port.town.key).id]
	_reject_bad_aisle(saved, target)
	check(
		TerminalHoldingSnapshot.restore(saved, target, VehicleFactory.from_parts),
		"Reopen with a shared aisle in use"
	)
	var restored := fresh.road_traffic.booth_aisle
	if fresh.moving_vehicles.size() == 2:
		var waiting := fresh.moving_vehicles[0].get_instance_id()
		var leading := fresh.moving_vehicles[1].get_instance_id()
		check(_record(target).holding == saved, "Keep the corridor and request order across JSON")
		check(not restored.allows(waiting, b, a), "Earlier scene child still yields after Continue")
		check(restored.allows(leading, a, b), "Continue keeps the actual first arrival")
		restored.release(leading)
		check(restored.allows(waiting, b, a), "Waiting arrival proceeds once released")
	else:
		check(false, "Both approaching vehicles survive Continue")
	aisle.release(first)
	aisle.release(second)
	fresh.free()


func _reject_bad_aisle(saved: Dictionary, target: Terminal) -> void:
	var before: Dictionary = _record(target)
	var damaged := saved.duplicate(true)
	var requests: Array[Dictionary] = []
	for lanes: Array in damaged.lanes.values():
		for lane: Dictionary in lanes:
			for car: Dictionary in lane.approaching:
				if car.has("aisle"):
					requests.append(car.aisle)
	check(requests.size() == 2, "Capture both aisle requests")
	if requests.size() != 2:
		return
	var original_order: int = requests[1].order
	requests[1].order = requests[0].order
	check(
		not TerminalHoldingSnapshot.restore(damaged, target, VehicleFactory.from_parts),
		"Reject duplicate priority before replacing live vehicles"
	)
	requests[1].order = original_order
	requests[1].turn = [0, 1]
	check(
		not TerminalHoldingSnapshot.restore(damaged, target, VehicleFactory.from_parts),
		"Reject an invalid turn without registering the earlier request"
	)
	check(_record(target) == before, "Failed aisle validation leaves the lot untouched")


func _compare_moving(port: Terminal, car: Vehicle, parking: bool) -> void:
	var saved: Dictionary = _record(port).holding
	var fresh := _world(true)
	fresh.minutes = port.sim.minutes
	var target: Terminal = fresh.terminals[fresh.map.town_by_key(port.town.key).id]
	var saved_cash := fresh.ledger.cash
	var damaged := saved.duplicate(true)
	for group: Array in damaged.lanes.values():
		for row: Dictionary in group:
			for entry: Dictionary in row.vehicles + row.approaching:
				if entry.has("motion"):
					entry.motion.order = 3
	check(
		not TerminalHoldingSnapshot.restore(damaged, target, VehicleFactory.from_parts),
		"Reject broken motion order before replacing the holding lot"
	)
	check(
		TerminalHoldingSnapshot.restore(saved, target, VehicleFactory.from_parts),
		"Restore a moving terminal vehicle into a renumbered region"
	)
	if fresh.moving_vehicles.size() != 1:
		check(false, "Exactly one restored car is moving")
		fresh.free()
		return
	var restored: Vehicle = fresh.moving_vehicles.front()
	var lane := (
		target.lane_at_offset(restored.lane_v) if parking else _reserved_lane(target, restored)
	)
	check(restored.entering_lot == car.entering_lot, "Recover the booth crossing duty")
	check(lane != null, "Keep the physical lane assignment")
	if lane != null:
		check(
			lane.enroute == (0 if parking else car.slots),
			"An approach reserves its exact slots once"
		)
	check(
		restored.position.is_equal_approx(car.position) and restored.path == car.path,
		"Resume at the saved point on the already-rounded path"
	)
	# Drive the reconstructed car on until settled; compare with the uninterrupted
	# car's next road step, then leave the live car at that step for the next checkpoint.
	car.advance_service(0.025)
	restored.advance_service(0.025)
	check(
		restored.position.is_equal_approx(car.position),
		"The next driving step matches live traffic"
	)
	for frame in 4000:
		if restored.path.is_empty():
			break
		restored.advance_service(0.05)
	check(
		restored.path.is_empty() and lane != null and lane.enroute == 0,
		"The original arrival callback consumes the reservation once and parks"
	)
	if lane != null:
		check(
			(
				lane.queue.filter(func(w): return w.vehicle_id == restored.get_instance_id()).size()
				== 1
			),
			"Arrival appends the restored vehicle to the queue once"
		)
	check(fresh.ledger.cash == saved_cash, "Road and parking callbacks collect no fare")
	fresh.free()


func _reserved_lane(port: Terminal, car: Vehicle) -> TerminalLane:
	for group: Array in port.lanes.values():
		for lane: TerminalLane in group:
			if lane.approaching.has(car.get_instance_id()):
				return lane
	return null


func _check_overnight_wait() -> void:
	var live := _world()
	var port: Terminal = live.terminals[0]
	var dest := port.lane_keys()[0]
	var lane: TerminalLane = port.lanes[dest][0]
	while not lane.queue.is_empty():
		instance_from_id(lane.take_front()).free()
	for pax in port.passenger_queue:
		if pax.node:
			pax.node.free()
	port.passenger_queue.clear()
	live.minutes = 1439
	var car := live.make_vehicle()
	car.dest = dest
	car.position = port.queue_position(lane.v, 0, car)
	lane.enroute += car.slots
	port.arrive_at_lot(car, lane)
	port._spawn_passenger()
	var walker: Passenger = port.passenger_queue.front().node
	for frame in 300:
		car.advance_service(0.1)
		walker.advance_service(0.1)
		if car.path.is_empty() and walker.path.is_empty():
			break
	var holding := _record(port).holding as Dictionary
	var fresh := _world()
	fresh.day = live.day
	fresh.minutes = live.minutes
	var restored: Terminal = fresh.terminals[0]
	check(
		TerminalHoldingSnapshot.restore(holding, restored, VehicleFactory.from_parts),
		"Restore late-night vehicle and walk-on queues"
	)
	for term in [port, restored] as Array[Terminal]:
		term.sim.advance_service(1442.0 / Units.game_minutes(1.0))
		var dispatch := term._dispatch(term.lanes[dest][0])
		term.finish_boarding(dispatch)
		dispatch.free()
		var after_vehicle := lerpf(6, 1442, 0.1)
		check(
			is_equal_approx(term.avg_wait, after_vehicle),
			"Vehicle wait includes midnight and the full following day"
		)
		var serves: Array[int] = [dest]
		term.board_next_passenger(serves)
		check(
			is_equal_approx(term.avg_wait, lerpf(after_vehicle, 1442, 0.05)),
			"Walk-on wait includes both calendar boundaries"
		)
	live.free()
	fresh.free()


func _compare(start: Dictionary, opened: Dictionary, expected: Dictionary, paving: bool) -> void:
	var sim := _world(true)
	var port: Terminal = sim.terminals[sim.map.town_by_key(start.holding.town).id]
	check(port.town.id == 1, "Restore to the same town under a different runtime ID")
	sim.ledger = CompanyLedgerSnapshot.restore(start.ledger, sim.map.routes)
	var saved: Dictionary = start.holding
	var damaged := saved.duplicate(true)
	var lanes: Array = damaged.lanes.values()[0]
	lanes[-1].vehicles.append({"model": "invalid"})
	var initial := _record(port)
	check(
		not TerminalHoldingSnapshot.restore(damaged, port, VehicleFactory.from_parts),
		"Reject damaged queued vehicle"
	)
	check(_record(port) == initial, "Failed decode preserves prefilled queues and cash")
	var restored := TerminalHoldingSnapshot.restore(saved, port, VehicleFactory.from_parts)
	check(restored, "Restore lot into fresh running simulation")
	if restored:
		check(
			_record(port) == start, "JSON round trip preserves ordered queues, demand and purchase"
		)
		if paving:
			port.advance_service(Terminal.BUILD_MINUTES / Units.MINUTES_PER_SECOND)
		check(
			port.lane_at_offset(opened.holding.paved.back()) == port.extra_lane,
			"Rounded JSON offset resolves to the purchased lane"
		)
		check(_record(port) == opened, "Finishing or restoring completed lane charges no more cash")
		check(_board(port) == expected, "Next dispatch and fare match uninterrupted terminal")
	sim.free()


func _board(port: Terminal) -> Dictionary:
	var ferry: Ferry = port.sim.ferries[0]
	var dest := port.lane_keys()[0]
	var serves: Array[int] = [dest]
	var car := port.board_next(serves, func(_car: Vehicle): return true)
	check(car != null, "A prefilled car is available for boarding")
	if car == null:
		return {}
	var original := port.sim.ledger.revenue_total
	ferry._drive_on(car, port)
	check(port.sim.ledger.revenue_total == original + car.fare_paid, "Drive-on posts one fare")
	var person := port.board_next_passenger(serves)
	check(not person.is_empty(), "Preserve waiting walk-ons")
	return {
		"model": car.model,
		"trailer": car.trailer_model,
		"paint": car.body_paint,
		"ticket": car.fare_paid,
		"waiting": port.total_queued(),
		"passenger": person.variant,
		"arrival": person.arrival,
		"ledger": port.sim.ledger.snapshot(port.sim.map.routes)
	}
