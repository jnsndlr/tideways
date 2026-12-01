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
	SaveGame._path = "user://two-day-%d.json" % OS.get_process_id()
	var ferry := sim.ferries[0]
	var term := ferry.destination()
	check(sim.sell_ferry(sim.ferries[1]), "Sell the original relief hull")
	check(sim.reschedule(ferry, [0, 1, 2], []), "Give the remaining ferry three stops")
	var working := term.find_upgrade(TerminalUpgrade.Kind.SLIP)
	check(working != null and term.buy(working), "Buy a working slip")
	var second := false
	var first := floori(sim.abs_minutes())
	var observed := -1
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
					Ferry.State.keys()[ferry.state],
					ferry.berth,
					ferry.aboard.size(),
					ferry._boarding,
					ferry.route.key
				]
			)
		)
		if result == OK and minute % 360 == 0:
			var saved: Dictionary = SaveGame.read().snapshot
			var restored := CompanySnapshot.restore(saved, _company, VehicleFactory.from_parts)
			check(restored != null, "Continue the minute %d company" % minute)
			if restored:
				var before := sim.ledger.snapshot(sim.map.routes)
				var after := restored.ledger.snapshot(restored.map.routes)
				# The JSON reader can round a large balance by a few billionths of a dollar.
				check(
					absf(after.cash - before.cash) < 0.000001,
					"Restore the cash balance at minute %d" % minute
				)
				before.erase("cash")
				after.erase("cash")
				check(
					JSON.stringify(before) == JSON.stringify(after),
					"Restore every ledger entry at minute %d" % minute
				)
				restored.free()
	if _failures == 0:
		check(
			second and ferry.trips > 0, "Complete the second purchase and sail the edited circuit"
		)
		print("Minute checkpoints: ", observed + 1, ", trips: ", ferry.trips)
	if FileAccess.file_exists(SaveGame._path):
		DirAccess.remove_absolute(SaveGame._path)
	SaveGame._path = old
	sim.free()
	Engine.time_scale = 1.0
	finish()
