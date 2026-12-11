extends "res://tests/rule_test_case.gd"
## Exercise the player slot every simulated minute, including state transitions.


func _initialize() -> void:
	_run.call_deferred()


func _company() -> Simulation:
	var region := TinyRegion.build(3)
	region.terrain.h_grid.fill(-2.0)
	for town in region.map.towns:
		town.slips.append(MapData.Slip.new(3, true))
	var scenario := Scenario.from_network(region.map, ["Hiyu", "Relief", "Spare"], [2, 2, 2])
	scenario.fleet.resize(2)
	scenario.schedules.resize(2)
	scenario.schedules[1].laid_up = true
	scenario.cash = 10000000
	var sim := Simulation.new(VehicleFactory.create, true)
	root.add_child(sim)
	sim.setup(region.map, region.terrain, scenario)
	return sim


func _run() -> void:
	seed(123)
	var sim := _company()
	var slot := SaveGame.new()
	slot.remember_region(sim)
	var old := SaveGame._path
	var directory := DirAccess.create_temp("tideways-two-day")
	if directory == null:
		check(false, "Create an isolated company slot")
		sim.free()
		finish()
		return
	SaveGame._path = directory.get_current_dir().path_join("company.json")
	var ferry := sim.ferries[0]
	var term := ferry.destination()
	check(sim.sell_ferry(sim.ferries[1]), "Sell the original relief hull")
	check(sim.reschedule(ferry, [0, 1, 2], []), "Give the remaining ferry three stops")
	var working := term.find_upgrade(TerminalUpgrade.Kind.SLIP)
	check(working != null and term.buy(working), "Buy a working slip")
	var second := false
	var first := floori(sim.abs_minutes())
	var observed := -1
	var phases := {}
	var expected_phases := ["unloading", "walk_ons", "boarding", "casting_off", "crossing"]
	Engine.time_scale = 8.0
	while _failures == 0 and observed < 2880:
		await process_frame
		var minute := floori(sim.abs_minutes()) - first
		if minute == observed:
			continue
		check(minute == observed + 1, "Sample every game minute without gaps")
		observed = minute
		if not second and term.refit_stage == TerminalRefit.Stage.NONE:
			var tie := term.find_upgrade(TerminalUpgrade.Kind.TIE_UP)
			second = tie != null and term.buy(tie)
			check(second, "Buy the next surveyed tie-up")
		var result := slot.save_company(sim, "", "Audit company", false)
		check(
			result == OK,
			(
				"Minute %d: save while %s, berth %d, cars %d, boarding %d, route %s"
				% [
					minute,
					FerryVoyage.State.keys()[ferry.state],
					ferry.berth,
					ferry.aboard.size(),
					ferry.boarding.count,
					ferry.route.key
				]
			)
		)
		if result != OK or (phases.size() == expected_phases.size() and minute % 60 != 0):
			continue
		var saved: Dictionary = SaveGame.read().snapshot
		var phase: String = saved.voyages[ferry.fleet_key].phase
		if minute % 60 == 0 or not phases.has(phase):
			_check_continue(saved, ferry.fleet_key, minute)
			phases[phase] = true
	if _failures == 0:
		check(
			second and ferry.trips > 0, "Complete the second purchase and sail the edited circuit"
		)
		for phase in expected_phases:
			check(phases.has(phase), "Reopen during %s" % phase)
		print("Restored phases: ", phases.keys())
		print("Minute checkpoints: ", observed + 1, ", trips: ", ferry.trips)
	SaveGame._path = old
	sim.free()
	Engine.time_scale = 1.0
	finish()


func _check_continue(saved: Dictionary, hull: String, minute: int) -> void:
	var restored := CompanySnapshot.restore(saved, _company, VehicleFactory.from_parts)
	check(restored != null, "Continue the minute %d company" % minute)
	if restored == null:
		return
	var actual := CompanySnapshot.capture(restored)
	restored.free()
	for section in ["terminals", "outbound", "docks", "reservations", "ledger"]:
		check(
			_same(saved[section], actual.get(section)),
			"Restore %s at minute %d" % [section, minute]
		)
	var voyage: Dictionary = actual.get("voyages", {}).get(hull, {})
	for field in [
		"phase", "service", "from", "call", "trips", "distance", "vehicles", "passengers"
	]:
		check(
			_same(saved.voyages[hull][field], voyage.get(field)),
			"Restore %s at minute %d" % [field, minute]
		)


## JSON decodes numeric fields as floats and may round a large balance by billionths.
func _same(expected: Variant, actual: Variant) -> bool:
	if (expected is int or expected is float) and (actual is int or actual is float):
		return absf(float(expected) - float(actual)) < 0.000001
	if expected is Dictionary and actual is Dictionary and expected.size() == actual.size():
		for key in expected:
			if not actual.has(key) or not _same(expected[key], actual[key]):
				return false
		return true
	if expected is Array and actual is Array and expected.size() == actual.size():
		for index in expected.size():
			if not _same(expected[index], actual[index]):
				return false
		return true
	return expected == actual
