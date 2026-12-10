extends "res://tests/rule_test_case.gd"
## Use the real opening pads on both sides of a town progression round trip.


func _initialize() -> void:
	_run.call_deferred()


func _opening() -> Simulation:
	var scenario := Scenario.load_file("res://maps/opening.json")
	var generator := MapGenerator.new()
	generator.route_cache_path = "res://maps/routes/main_story-opening.json"
	generator.town_lots_cache_path = "res://maps/town_lots/main_story-opening.bin"
	var region := generator.generate_from(
		MapLayout.load_file(MapLayout.MAIN_STORY), scenario.region_plan()
	)
	await TownOpening.prepare_without_scenery(region, generator.terrain)
	var sim := Simulation.new(VehicleFactory.create, false, false)
	sim.map = region
	sim.town_growth.setup(sim)
	return sim


func _run() -> void:
	var sim := await _opening()
	var madrona := sim.map.islands[2].radio_tower_lot
	var cypress := sim.map.islands[3]
	var pad := cypress.radio_tower_lot
	check(
		(
			madrona != null
			and madrona.occupied
			and Vector2(madrona.pos.x, madrona.pos.z) == Vector2(193, -416)
		),
		"Madrona starts on its original hilltop"
	)
	check(
		(
			pad != null
			and not pad.occupied
			and Vector2(pad.pos.x, pad.pos.z).is_equal_approx(Vector2(1535, -1607.131))
		),
		"Cypress reserves its vacant pad"
	)
	var growth := sim.town_growth
	growth.dev_max_builds = 0
	growth.dev_set_population(sim.map.towns[cypress.towns[0]], 6010)
	growth.step(1.0)
	check(growth.island_builds.has(cypress.id), "Cypress starts a tower")
	if growth.island_builds.has(cypress.id):
		var snapshot := TownGrowthSnapshot.capture(sim)
		var reopened := await _opening()
		check(TownGrowthSnapshot.restore(snapshot, reopened), "Reopen active tower on fresh ground")
		_check_completion(reopened, cypress.id)
		reopened.free()
	sim.free()
	finish()


func _check_completion(sim: Simulation, island_id: int) -> void:
	var growth := sim.town_growth
	var pad := sim.map.islands[island_id].radio_tower_lot
	var job: TownGrowth.BuildJob = growth.island_builds.get(island_id)
	check(
		job != null and job.lot == pad and pad.occupied and job.elapsed == 1.0,
		"Resume at the reserved site with progress"
	)
	if job == null:
		return
	var finished := []
	growth.construction_completed.connect(
		func(build: TownGrowth.BuildJob) -> void:
			if build.island_id == island_id and build.kind == MapData.TownLot.Kind.RADIO_TOWER:
				finished.append(build.id)
	)
	growth.step(job.duration - job.elapsed)
	check(finished == [job.id], "Finish on time")
	growth.step(job.duration)
	check(not growth.island_builds.has(island_id) and finished == [job.id], "Finish only once")
