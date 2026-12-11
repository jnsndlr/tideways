extends "res://tests/support/company_snapshot_case.gd"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check_resume(false)
	var first := _check_resume(true, 0)
	var next := _check_resume(true, 1)
	check(first != next, "Successive voyages still have different landing rolls")
	finish()


func _check_resume(rough: bool, completed_trips := 0) -> Vector2:
	var options := SessionLaunchOptions.new(["--rough-landings"] if rough else [])
	var rebuild := _world.bind(false, true, options.simulation)
	var live: Simulation = rebuild.call()
	_empty_queues(live)
	var ferry := live.ferries[0]
	ferry.trips = completed_trips
	_enqueue(ferry.here(), 2)
	_enqueue(ferry.destination(), 4)
	for frame in 8000:
		_step(ferry)
		var remaining := ferry.run_length() - ferry.traveled
		if ferry.state == FerryVoyage.State.SAILING and remaining <= Ferry.LAND_RUN + 2:
			break
	check(
		(
			ferry.state == FerryVoyage.State.SAILING
			and ferry.run_length() - ferry.traveled > Ferry.LAND_RUN
			and ferry.landing.side == 0
			and ferry.aboard.size() == 1
		),
		"Save a paid crossing just before the captain chooses a landing"
	)
	var saved := _save(live)
	var restored := CompanySnapshot.restore(saved, rebuild, VehicleFactory.from_parts)
	check(restored != null, "Reopen the company on its approach to the slip")
	var choice := Vector2.ZERO
	if restored != null:
		# Independent processes can have different global random sequences.
		seed(17)
		var uninterrupted := _landing(live, true)
		choice = Vector2(uninterrupted.side, uninterrupted.angle)
		seed(93)
		check(_landing(restored) == uninterrupted, "Reopen with the same landing and next fare")
		restored.free()
	live.free()
	return choice


func _landing(sim: Simulation, verify_legacy := false) -> Dictionary:
	var ferry := sim.ferries[0]
	var approach: Array[Transform3D] = []
	var side := 0.0
	var angle := 0.0
	var demand_state := sim.rng.state
	var trips_before := ferry.trips
	for frame in 8000:
		_step(ferry)
		if ferry.state == FerryVoyage.State.SAILING and ferry.landing.side != 0:
			if approach.is_empty():
				check(sim.rng.state == demand_state, "Landing leaves the traffic RNG alone")
				if verify_legacy:
					_check_legacy_choice(sim)
					_check_rebound(sim)
			side = ferry.landing.side
			angle = ferry.landing.approach_angle
			approach.append(ferry.global_transform)
		if sim.ledger.cars_total == 2:
			break
	check(side != 0 and not approach.is_empty(), "Observe the approach through the slip guides")
	if sim.launch_settings.rough_landings:
		check(angle != 0, "A rough landing turns the hull toward the wing wall")
	check(
		(
			ferry.trips == trips_before + 1
			and sim.ledger.cars_total == 2
			and sim.ledger.revenue_total == 36
		),
		"Dock once and collect only the next vehicle's fare"
	)
	return {"side": side, "angle": angle, "approach": approach, "fares": sim.ledger.revenue_total}


func _check_legacy_choice(sim: Simulation) -> void:
	var saved := _save(sim)
	var voyage: Dictionary = saved.voyages[sim.ferries[0].fleet_key]
	# Older hull snapshots stored the chosen roll but did not store the displayed pose.
	voyage.version = 4
	voyage.erase("sailing_pose")
	voyage.landing_side = -sim.ferries[0].landing.side
	voyage.landing_askew = voyage.landing_side * 0.005
	var restored := CompanySnapshot.restore(
		saved, _world.bind(false, true), VehicleFactory.from_parts
	)
	check(restored != null, "Read an older crossing with an existing landing decision")
	if restored != null:
		var ferry := restored.ferries[0]
		_step(ferry)
		check(
			(
				ferry.landing.side == voyage.landing_side
				and ferry.landing.approach_angle == voyage.landing_askew
			),
			"Keep the side and angle rolled by the older game"
		)
		restored.free()


func _check_rebound(sim: Simulation) -> void:
	var ferry := sim.ferries[0]
	var saved := _save(sim)
	var voyage: Dictionary = saved.voyages[ferry.fleet_key]
	voyage.landing_bounce = -0.02
	voyage.landing_struck = true
	voyage.landing_kicked = true
	voyage.condition = 0.78
	var restored := CompanySnapshot.restore(
		saved, _world.bind(false, true), VehicleFactory.from_parts
	)
	check(restored != null, "Reopen during a fender rebound")
	if restored != null:
		var hull := restored.ferries[0]
		check(
			(
				hull.landing.bounce == -0.02
				and hull.landing.struck
				and hull.landing.kicked
				and hull.condition == 0.78
			),
			"The ongoing rebound, previous strike and hull damage survive reopening"
		)
		restored.free()
