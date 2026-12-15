extends "res://tests/support/company_snapshot_case.gd"
## Buy an outside lane while a truck still occupies a future crew lane.
## A paid vehicle leaves the queue before its rear clears the worksite.
const Plan = preload("res://scripts/map/terminal_junction.gd")


func _initialize() -> void:
	_run.call_deferred()


func _network(crew: int) -> Simulation:
	var region := TinyRegion.build(crew + 1)
	var town := region.map.towns[0]
	town.construction_staging_lanes = crew
	town.lane_extension_price = 2500
	town.plaza = Plan.new()
	town.plaza.build_for_town(town)
	return region.start(root)


func _run() -> void:
	for crew in [1, 2]:
		_compare(crew)
	finish()


func _compare(crew: int) -> void:
	var live := _network(crew)
	_empty_queues(live)
	var port: Terminal = live.terminals[0]
	var truck := VehicleFactory.from_parts(true, "truck_box", 1)
	truck.road_traffic = live.road_traffic
	live.traffic.add_child(truck)
	truck.dest = port.lane_keys()[0]
	check(
		port.admissions.request(port, truck, 0) and truck.entering_lot,
		"Reserve before construction"
	)
	var capacity := port.capacity()
	check(port.buy_holding_lane(), "Buy an outside lane")
	check(port.staging_lanes.size() == crew, "Actual crew footprint")
	var restored := _reopen(live, crew)
	if restored:
		var expected := _through_drain(live, crew, false, capacity)
		var actual := _through_drain(restored, crew, true, capacity)
		print("Crew ", crew, " control ", expected, " restored ", actual)
		check(
			expected.size() == 3 and expected == actual,
			"Same queue, boarding and construction ticks"
		)
	live.free()


func _reopen(sim: Simulation, crew: int) -> Simulation:
	var data := _save(sim)
	var copy := CompanySnapshot.restore(data, _network.bind(crew), VehicleFactory.from_parts)
	check(copy != null, "Continue while draining")
	if copy:
		check(_save(copy) == data, "Exact company snapshot")
	return copy


func _through_drain(sim: Simulation, crew: int, resume: bool, capacity: int) -> Array[int]:
	# Hold the ferry until the truck parks so each save boundary is observable.
	# The resumed path owns each successive replacement simulation.
	var ticks: Array[int] = []
	for stage in 3:
		var port: Terminal = sim.terminals[0]
		var boat := sim.ferries[0]
		if port.staging_lanes.size() != crew or sim.traffic.get_child_count() != 1:
			check(false, "Keep the crew lanes and one truck")
			break
		var lane := port.staging_lanes[0]
		var truck := sim.traffic.get_child(0) as Vehicle
		check(port.capacity() == capacity - crew * port.slots_per_lane, "Staging capacity")
		port.advance_service(DT)
		check(
			port.work_stage == Terminal.WorkStage.DRAINING, "Hold the crew during stage %d" % stage
		)
		match stage:
			0:
				check(
					lane.enroute == truck.slots and lane.approaching.has(truck.get_instance_id()),
					"Reserved once"
				)
				for tick in 3000:
					truck.advance_service(DT)
					if truck.path.is_empty():
						ticks.append(tick)
						break
			1:
				check(
					(
						lane.enroute == 0
						and lane.queue.size() == 1
						and lane.queue.front().vehicle_id == truck.get_instance_id()
					),
					"Queued once"
				)
				for tick in 600:
					_step(boat)
					if boat.boarding.count == 1:
						ticks.append(tick)
						break
			2:
				check(port.boarding_lane_for(truck) == lane, "Keep the paid truck's source lane")
				check(sim.ledger.cars_total == 1 and sim.ledger.revenue_total == 36, "Paid once")
				var released := _clear(sim, capacity)
				if released >= 0:
					ticks.append(released)
		if resume and stage < 2:
			var next := _reopen(sim, crew)
			if not next:
				break
			sim.free()
			sim = next
	if resume:
		sim.free()
	return ticks


func _clear(sim: Simulation, capacity: int) -> int:
	var port: Terminal = sim.terminals[0]
	var boat := sim.ferries[0]
	for tick in 600:
		_step(boat)
		if port.work_stage == Terminal.WorkStage.ARRIVING:
			check(
				boat.boarding.count == 0 and boat.aboard.size() == 1,
				"Truck clear before construction"
			)
			check(
				sim.ledger.cars_total == 1 and sim.ledger.revenue_total == 36, "No duplicate fare"
			)
			port.advance_service(Terminal.BUILD_MINUTES / Units.MINUTES_PER_SECOND + 1.0)
			check(
				port.capacity() == capacity + port.slots_per_lane,
				"Release closed lanes and add one"
			)
			check(sim.ledger.today.purchases == 2500, "One construction charge")
			return tick
	return -1
