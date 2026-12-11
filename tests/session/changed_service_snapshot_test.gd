extends "res://tests/support/company_snapshot_case.gd"


func _initialize() -> void:
	_run.call_deferred()


func _triangle() -> Simulation:
	var region := TinyRegion.build(3)
	var scenario := Scenario.from_network(region.map, ["Circuit ferry"], [2, 2, 2])
	scenario.fleet.resize(1)
	scenario.schedules.resize(1)
	var sim := Simulation.new(VehicleFactory.create, true)
	root.add_child(sim)
	sim.setup(region.map, region.terrain, scenario)
	return sim


func _run() -> void:
	var sim := _triangle()
	var slot := SaveGame.new()
	slot.remember_region(sim)
	var previous := SaveGame._path
	SaveGame._path = "user://three-stop-service-%d.json" % OS.get_process_id()
	_empty_queues(sim)
	var ferry := sim.ferries[0]
	var circuit: Array[int] = [0, 1, 2]
	check(sim.reschedule(ferry, circuit, []), "Edit the operating ferry to serve all three towns")
	check(ferry.service_stops() == circuit, "The player now sees all three calls")
	_check_slot(sim, slot, circuit)
	_enqueue(ferry.here(), 2)
	for tick in 18000:
		_step(ferry)
		if (
			ferry.state == FerryVoyage.State.SAILING
			and ferry.aboard.size() == 1
			and ferry.traveled > 30
		):
			break
	check(
		ferry.state == FerryVoyage.State.SAILING and ferry.aboard.size() == 1,
		"Sail with a paid vehicle on the new circuit"
	)
	_check_slot(sim, slot, circuit)
	for tick in 30000:
		_step(ferry)
		if (
			ferry.state == FerryVoyage.State.SAILING
			and ferry.here().town.id == 1
			and ferry.destination().town.id == 2
			and ferry.traveled > 30
		):
			break
	check(
		ferry.state == FerryVoyage.State.SAILING and ferry.destination().town.id == 2,
		"Sail the second leg toward the third terminal"
	)
	_check_slot(sim, slot, circuit)
	var next: Array[int] = [1, 2]
	check(sim.reschedule(ferry, next, []), "Edit the service while the ferry is underway")
	check(ferry.next_stops == next, "Finish the paid leg before taking the pending plan")
	_check_slot(sim, slot, circuit)
	if FileAccess.file_exists(SaveGame._path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SaveGame._path))
	SaveGame._path = previous
	sim.free()
	finish()


func _check_slot(sim: Simulation, slot: SaveGame, circuit: Array[int]) -> void:
	var result := slot.save_company(sim, "", "Sandbox", false)
	check(result == OK, "Save the edited three-stop service")
	if result == OK:
		var saved: Dictionary = SaveGame.read().snapshot
		var copy := CompanySnapshot.restore(saved, _triangle, VehicleFactory.from_parts)
		check(copy != null, "Continue the three-stop company")
		if copy:
			check(copy.ferries[0].service_stops() == circuit, "Continue preserves the call order")
			check(_save(copy) == _save(sim), "Company traffic, fleet and ledger reopen intact")
			check(
				copy.ferries[0].next_stops == sim.ferries[0].next_stops, "Preserve pending service"
			)
			if not sim.ferries[0].next_stops.is_empty():
				var damaged := saved.duplicate(true)
				damaged.voyages[sim.ferries[0].fleet_key].circuit.pending[0] = "missing-town"
				check(
					CompanySnapshot.restore(damaged, _triangle, VehicleFactory.from_parts) == null,
					"Reject a missing future call"
				)
				_check_arrival(sim, copy)
			copy.free()


func _check_arrival(sim: Simulation, copy: Simulation) -> void:
	for tick in 18000:
		_step(sim.ferries[0])
		_step(copy.ferries[0])
		if sim.ferries[0].state != FerryVoyage.State.SAILING:
			break
	check(
		copy.ferries[0].here().town.key == sim.ferries[0].here().town.key, "Land at the same call"
	)
	check(
		copy.ledger.snapshot(copy.map.routes) == sim.ledger.snapshot(sim.map.routes),
		"Keep fare and operating costs through landing"
	)
	check(
		(
			sim.ferries[0].state == FerryVoyage.State.UNLOADING
			and copy.ferries[0].state == FerryVoyage.State.UNLOADING
		),
		"Both ferries begin unloading on the same tick"
	)
	check(
		copy.ferries[0].service_stops() == sim.ferries[0].service_stops(),
		"Apply the pending service at the same call"
	)
