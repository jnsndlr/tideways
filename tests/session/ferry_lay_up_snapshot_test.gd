extends "res://tests/support/company_snapshot_case.gd"
## Reopen the same manual lay-up and post-service return at each physical stage.


## Hold schedules, route length and corridor claims still at exact shift boundaries.
class ShiftFerry:
	extends Ferry
	var departure := -1.0
	var runs: Array[FerryCorridorRun] = []

	func blocked(returning := true) -> bool:
		return _shift_blocked(returning)

	func hold_for(other: Ferry) -> void:
		_waiting_for = other

	func due() -> float:
		return departure

	func _corridor_runs() -> Array[FerryCorridorRun]:
		return runs

	func _shift_length(_i: int) -> float:
		return 100.0

	func shift_minutes(_length: float, _p := pace) -> float:
		return 6.0


func _initialize() -> void:
	_run.call_deferred()


func _ports(both := false, relief := false) -> Simulation:
	var region := TinyRegion.build()
	if both:
		region.map.towns[0].slips.append(MapData.Slip.new(3, true))
	region.map.towns[1].slips.append(MapData.Slip.new(3, true))
	var scenario := Scenario.from_network(region.map, ["Working ferry"], [3])
	if relief:
		var boat := Scenario.Boat.new()
		boat.key = "relief"
		boat.name = "Reserve"
		boat.size = 2
		scenario.fleet.append(boat)
		var schedule := Scenario.Schedule.new()
		schedule.boat = boat.key
		schedule.stops = scenario.schedules[0].stops.duplicate()
		schedule.laid_up = true
		scenario.schedules.append(schedule)
	var sim := Simulation.new(VehicleFactory.create, true, false)
	root.add_child(sim)
	sim.setup(region.map, region.terrain, scenario)
	return sim


func _check_point(live: Simulation, stage: String) -> void:
	var f := live.ferries[0]
	var saved := _save(live)
	var reopened := CompanySnapshot.restore(saved, _ports, VehicleFactory.from_parts)
	check(reopened != null, "Reopen %s" % stage)
	if not reopened:
		return
	var other := reopened.ferries[0]
	check(
		(
			other.global_transform.is_equal_approx(f.global_transform)
			and f.aboard.size() == other.aboard.size()
			and f.manual == other.manual
			and f.tie_up == other.tie_up
		),
		"Restore pose, orders, berth and manifest during %s" % stage
	)
	check(
		_save(reopened).voyages == saved.voyages and _save(reopened).ledger == saved.ledger,
		"Preserve voyage and accounting at %s" % stage
	)
	for step in 8:
		_step(f)
		_step(other)
	check(
		(
			f.global_position.is_equal_approx(other.global_position)
			and f.berth == other.berth
			and _save(reopened).ledger == _save(live).ledger
		),
		"Continue motion and accounting from %s" % stage
	)
	if stage == "moving to the berth":
		var wrong := saved.duplicate(true)
		wrong.voyages[f.fleet_key].lay_up.shift.start[0] += 200
		_reject(wrong, "Reject a shift originating away from its slip")
		var changed := saved.duplicate(true)
		changed.voyages[f.fleet_key].lay_up.shift.distance += 8
		_reject(changed, "Reject saved motion that disagrees with the hull's position")
	if stage == "parked":
		var inbound := _ports()
		var purchase := inbound.buy_ferry(1)
		check(
			purchase.here().town.id == f.here().town.id and purchase.tie_up == f.tie_up,
			"Independent purchase is booked into the parked boat's berth"
		)
		var bought := _save(inbound)
		var collision := saved.duplicate(true)
		collision.network.ferries.append(bought.network.ferries[-1])
		collision.voyages[purchase.fleet_key] = bought.voyages[purchase.fleet_key]
		_reject(collision, "Reject an inbound tow assigned to an occupied tie-up")
		collision.network.ferries.reverse()
		_reject(collision, "Check the berth independent of fleet record order")
		inbound.free()
	if saved.voyages[f.fleet_key].has("lay_up"):
		var record: Dictionary = saved.voyages[f.fleet_key].lay_up
		record.tie = 12345
		var broken := CompanySnapshot.restore(saved, _ports, VehicleFactory.from_parts)
		check(broken == null, "Reject unknown berth in %s" % stage)
		if broken:
			broken.free()
	reopened.free()


func _reject(saved: Dictionary, message: String) -> void:
	var broken := CompanySnapshot.restore(saved, _ports, VehicleFactory.from_parts)
	check(broken == null, message)
	if broken:
		broken.free()


func _opening_relief() -> void:
	var make_world := _ports.bind(true, true)
	var live: Simulation = make_world.call()
	var saved := _save(live)
	var record: Dictionary = saved.voyages.relief
	check(
		record.call == 0 and record.from == record.service.stops[0],
		"Reserve starts at its first call"
	)
	var old := saved.duplicate(true)
	old.voyages.relief.call = 1
	for source: Dictionary in [saved, old]:
		var restored := CompanySnapshot.restore(source, make_world, VehicleFactory.from_parts)
		check(restored != null, "Reopen the company with its original reserve tied up")
		if restored:
			var actual := _save(restored)
			check(
				actual.voyages.relief == record and actual.ledger == saved.ledger,
				"Restore berth, service and money"
			)
			restored.free()
	check(old.voyages.relief.call == 1, "Migration preserves original input")
	old.voyages.relief.trips = 1
	var invalid := CompanySnapshot.restore(old, make_world, VehicleFactory.from_parts)
	check(invalid == null, "Reject a mismatched call after the reserve has sailed")
	if invalid:
		invalid.free()
	live.free()


func _occupied_slip() -> void:
	var sim := _ports(true, true)
	var arriving := sim.ferries[0]
	var resident := sim.ferries[1]
	arriving.voyage.depart()
	arriving.traveled = arriving.run_length() - Terminal.REFIT_HOLD
	resident.start_delivery(arriving.destination(), arriving.slip_at(arriving.destination()))
	resident.end_delivery()
	var rule := FerryRightOfWay.new(arriving)
	for repeat in 2:
		check(rule.occupant_to_wait_for() == resident, "Observe the laid-up occupant")
		check(arriving.occupied_slip_blocker() == null, "Observation leaves the ferry unchanged")
	arriving.advance_service(DT)
	check(arriving.occupied_slip_blocker() == resident, "Sailing step records the occupied slip")
	check(is_zero_approx(arriving.hold), "Stop at the offshore hold line")
	resident.berth = FerryLayUp.Berth.FREE
	for repeat in 2:
		check(rule.occupant_to_wait_for() == null, "Observe the released slip")
		check(
			arriving.occupied_slip_blocker() == resident, "Observation preserves the current hold"
		)
	arriving.advance_service(DT)
	check(arriving.occupied_slip_blocker() == null, "Next sailing step releases the occupant")
	sim.free()


func _shift_boundaries() -> void:
	var sim := Simulation.new(VehicleFactory.create, false, false)
	root.add_child(sim)
	var moving := ShiftFerry.new()
	var other := ShiftFerry.new()
	var dock := Terminal.new()
	var far := Terminal.new()
	sim.add_child(dock)
	sim.add_child(far)
	for boat: ShiftFerry in [moving, other]:
		sim.add_child(boat)
		sim.ferries.append(boat)
		boat.sim = sim
		boat.term_a = dock
		boat.term_b = far
		boat.route = MapData.Route.new()
		boat.route.length = 2000.0
		boat.voyage.end_slips = [0, 0]
	moving.lay_up.tie_up = 1
	moving.berth = FerryLayUp.Berth.TIED_UP
	other.at_a = false
	other.position.x = 600.0
	var limit := sim.abs_minutes() + other.dwell.maximum_loading + 6.0
	other.departure = limit
	check(not moving.blocked(), "A later sailing releases the slip at the exact time limit")
	other.departure -= 0.01
	check(moving.blocked() and not moving.blocked(false), "Only a return waits for the next call")
	other.departure = -1.0
	check(moving.blocked(), "An untimed boat keeps its next call")
	other.state = FerryVoyage.State.SAILING
	other.hold_for(moving)
	other.speed = 0.49
	check(moving.blocked(), "Same-slip arrival priority precedes the slow boat exception")
	other.voyage.end_slips[0] = 1
	other.traveled = 1550.1
	check(not moving.blocked(), "A slow boat yielding to the shift does not block it")
	other.speed = 0.5
	check(moving.blocked(), "The yielding exception ends at half a metre per second")
	other.traveled = 1550.0
	check(not moving.blocked(), "An approach exactly 450 metres away is clear")
	other.position.x = 449.9
	check(moving.blocked(false), "Physical proximity also blocks leaving the working slip")
	other.position.x = 450.0
	check(not moving.blocked(false), "Physical clearance releases at 450 metres")
	other.state = FerryVoyage.State.LOADING
	other.lay_up.shift.path = SlipShiftPath.new()
	other.position.x = 499.9
	check(moving.blocked(false), "A nearby shift blocks a second move")
	other.position.x = 500.0
	check(not moving.blocked(false), "Nearby shifts release at 500 metres")
	other.at_a = true
	check(moving.blocked(false), "A shift at this terminal always has priority")
	other.lay_up.shift.path = null
	other.voyage.end_slips[0] = 0
	check(moving.blocked(), "A working boat occupies its assigned slip")
	other.berth = FerryLayUp.Berth.TO_TIE_UP
	check(moving.blocked(), "The slip stays reserved until the other boat moves off")
	other.berth = FerryLayUp.Berth.TIED_UP
	other.lay_up.tie_up = 0
	check(moving.blocked(), "A boat laid up in the working slip still blocks it")
	other.lay_up.tie_up = 2
	check(not moving.blocked(), "A boat laid up elsewhere frees the working slip")
	var run := FerryCorridorRun.new()
	var corridor := MarineTraffic.Corridor.new()
	run.passages.append(FerryCorridorRun.Passage.new(3.0, 50.0, corridor))
	moving.runs.append(run)
	corridor.owner = other
	run.entry = 3.0
	check(moving.blocked() and not moving.blocked(false), "A held corridor includes three metres")
	run.entry = 3.01
	check(not moving.blocked(), "A more distant corridor leaves the working slip free")
	sim.free()


func _run() -> void:
	_shift_boundaries()
	_occupied_slip()
	_opening_relief()
	var sim := _ports()
	_empty_queues(sim)
	var f := sim.ferries[0]
	_enqueue(f.here(), 4)
	for step in 15000:
		_step(f)
		if f.state == FerryVoyage.State.SAILING and f.traveled > 140:
			break
	check(f.aboard.size() == 1, "A paid vehicle is aboard at the lay-up request")
	f.set_timetable([420, 790])
	f.request_lay_up()
	_check_point(sim, "requested while carrying a paid vehicle")
	for step in 16000:
		_step(f)
		if f.shifting() and f.lay_up.shift.distance > 40:
			break
	check(
		f.berth == FerryLayUp.Berth.TO_TIE_UP and f.shifting(),
		"Unload and maneuver toward the reserved tie-up"
	)
	_check_point(sim, "moving to the berth")
	for step in 8000:
		_step(f)
		if f.berth == FerryLayUp.Berth.TIED_UP:
			break
	check(f.berth == FerryLayUp.Berth.TIED_UP, "Reach the parking slip")
	check(f.aboard.is_empty() and f.passengers_aboard.is_empty(), "Lay Up unloads before parking")
	check(f.can_sell(), "The emptied ferry is eligible for sale")
	_check_point(sim, "parked")
	f.request_return()
	for step in 8000:
		_step(f)
		if f.shifting() and f.lay_up.shift.distance > 40:
			break
	check(f.berth == FerryLayUp.Berth.TO_WORKING, "Return toward the working slip")
	_check_point(sim, "returning to service")
	for step in 8000:
		_step(f)
		if f.berth == FerryLayUp.Berth.WORKING:
			break
	check(
		f.berth == FerryLayUp.Berth.WORKING and not f.manual and f.timetable == [420, 790],
		"Restore the original two-stop timetable"
	)
	sim.free()
	var empty := _ports()
	_empty_queues(empty)
	var hull := empty.ferries[0]
	hull.request_lay_up(hull.destination().town.id)
	for step in 10000:
		_step(hull)
		if hull.state == FerryVoyage.State.SAILING and hull.traveled > 100:
			break
	check(
		hull.state == FerryVoyage.State.SAILING and hull.aboard.is_empty(),
		"Sail empty to the selected lay-up"
	)
	_check_point(empty, "sailing empty to lay-up")
	empty.free()
	_check_explicit_tie_up()
	_check_scheduled_return()
	finish()


func _check_explicit_tie_up() -> void:
	var sim := _ports()
	_empty_queues(sim)
	var f := sim.ferries[0]
	_enqueue(f.here(), 4)
	for step in 15000:
		_step(f)
		if f.state == FerryVoyage.State.SAILING and f.traveled > 140:
			break
	var destination := f.destination()
	check(f.aboard.size() == 1, "A vehicle is aboard before the explicit Move")
	check(f.order_move(destination.town.id, f.free_tie_up(destination)), "Order a direct tie-up")
	for step in 16000:
		_step(f)
		if f.berth == FerryLayUp.Berth.TIED_UP:
			break
	check(f.held_aboard() and f.aboard.size() == 1, "Direct Move keeps the vehicle aboard")
	check(not f.can_sell(), "A ferry with a held vehicle cannot be sold")
	check(_save(sim).is_empty(), "Decline an unsupported held-load save before replacing the slot")
	sim.free()


func _check_scheduled_return() -> void:
	var make_world := _ports.bind(true)
	var live: Simulation = make_world.call()
	_empty_queues(live)
	var f := live.ferries[0]
	var slot := SaveGame.new()
	slot.remember_region(live)
	_enqueue(f.here(), 2)
	# Switch to a long interval after the return leg has started.
	for tick in 30000:
		_step(f)
		if f.state == FerryVoyage.State.SAILING and f.destination().town.id == f.stops[0]:
			break
	var minute := posmod(ceili(live.abs_minutes()) + 600, Timetable.DAY)
	var saw_outward_shift := false
	f.set_timetable([minute])
	for tick in 30000:
		_step(f)
		if not saw_outward_shift and f.berth == FerryLayUp.Berth.TO_TIE_UP and f.shifting():
			_check_gap_motion(live, make_world)
			saw_outward_shift = true
		if f.berth == FerryLayUp.Berth.TIED_UP:
			break
	check(saw_outward_shift, "Observe the automatic shift away from the ramp")
	check(
		f.between_sailings() and f.berth == FerryLayUp.Berth.TIED_UP,
		"Timetable automatically parks the ferry"
	)
	var previous := SaveGame._path
	SaveGame._path = "user://scheduled-return-%d.json" % OS.get_process_id()
	var result := slot.save_company(live, "", "Test", false)
	check(result == OK, "Save while the ferry is tied up between sailings")
	if result == OK:
		var saved: Dictionary = SaveGame.read().snapshot
		var damaged := saved.duplicate(true)
		damaged.voyages[f.fleet_key].lay_up.departure_due = -12
		check(
			CompanySnapshot.restore(damaged, make_world, VehicleFactory.from_parts) == null,
			"Reject a damaged scheduled departure"
		)
		var cold := CompanySnapshot.restore(saved, make_world, VehicleFactory.from_parts)
		check(cold != null, "Continue the scheduled lay-up")
		if cold:
			var other := cold.ferries[0]
			check(
				(
					other.between_sailings()
					and not other.can_sell()
					and other.lay_up.gap_due == f.lay_up.gap_due
				),
				"Keep the service reservation and due time"
			)
			var saw_return := false
			for tick in 50000:
				_step(f)
				_step(other)
				if not saw_return and f.berth == FerryLayUp.Berth.TO_WORKING and f.shifting():
					_check_gap_motion(live, make_world)
					saw_return = true
				if (
					other.berth != f.berth
					or other.state != f.state
					or f.state == FerryVoyage.State.SAILING
				):
					break
			check(saw_return, "Observe the automatic return shift")
			check(
				(
					f.state == FerryVoyage.State.SAILING
					and other.state == f.state
					and other.berth == f.berth
				),
				"Return to the working slip and depart on the same tick"
			)
			check(
				cold.ledger.snapshot(cold.map.routes) == live.ledger.snapshot(live.map.routes),
				"Crew, fuel and fares match at departure"
			)
			cold.free()
	if FileAccess.file_exists(SaveGame._path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SaveGame._path))
	SaveGame._path = previous
	live.free()


func _check_gap_motion(live: Simulation, make_world: Callable) -> void:
	var saved := _save(live)
	var copy := CompanySnapshot.restore(saved, make_world, VehicleFactory.from_parts)
	check(copy != null, "Reopen during scheduled berth movement")
	if copy:
		var actual := _save(copy)
		var key := live.ferries[0].fleet_key
		check(
			actual.voyages[key].lay_up == saved.voyages[key].lay_up,
			"Restore the moving pose, shift and scheduled return"
		)
		check(
			(
				actual.voyages[key].vehicles == saved.voyages[key].vehicles
				and actual.terminals == saved.terminals
				and actual.ledger == saved.ledger
			),
			"Preserve traffic, terminal queues and posted money"
		)
		copy.free()
