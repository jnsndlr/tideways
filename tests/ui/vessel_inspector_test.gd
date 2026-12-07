extends "res://tests/support/ui_test_driver.gd"


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	GameSettings._path = "user://test-vessel-inspector-%d.cfg" % OS.get_process_id()
	for size: Vector2i in [Vector2i(1366, 1024), Vector2i(1133, 744)]:
		root.size = size
		change_scene_to_file(Scenes.MENU)
		await scene_changed
		current_scene.roll_sandbox_seed = func() -> int: return 123
		if not await enter_game("Sandbox", Scenes.SANDBOX):
			quit(1)
			return
		if not await exercise_vessel_inspector(current_scene.hud):
			quit(1)
			return
	print("TEST PASSED")
	quit(0)


func exercise_vessel_inspector(hud: Hud) -> bool:
	var traffic := hud.sim.marine
	var cases := [
		[traffic.sailboats.front(), ["Passages"]],
		[traffic.motor_yachts.front(), ["Outings"]],
		[traffic.fishing_boats.front(), ["Hold", "Trips"]],
		[traffic.pilotage.pilot_boats.front(), ["Ships met"]],
		[traffic.pilotage.tugs.front(), ["Escorts"]],
	]
	for entry: Array in cases:
		var boat: Vessel = entry[0]
		hud.select_vessel(boat)
		var captions := ["Status", "Speed"] + (entry[1] as Array)
		if hud._info_grid.get_child_count() != captions.size() * 2:
			return fail("Selection retained rows from the preceding vessel")
		for i in captions.size():
			if hud._info_grid.get_child(i * 2).text != captions[i]:
				return fail("Incorrect inspector row for " + boat.type_text())
		if hud._info_title.text != boat.vessel_name.to_upper() or hud.rig.follow != boat:
			return fail("Ambient selection failed to update title and follow target")
	if not await press("Stop following") or hud.rig.follow != null:
		return fail("Stopping follow cleared the wrong target")
	if not await press("Follow") or hud.rig.follow != traffic.pilotage.tugs.front():
		return fail("Follow did not restore the selected tug")
	hud.clear_selection()
	return cargo_and_fallback_rows(traffic.pilotage.tugs.front())


func cargo_and_fallback_rows(tug: Tug) -> bool:
	var ship := CargoShip.new()
	ship.spec = VesselSpec.new()
	ship.path = NavPath.new(PackedVector2Array([Vector2.ZERO, Vector2(1500, 0)]))
	var normal := VesselInspectorRows.new(ship, false)
	ship.spec.id = "tanker"
	var waiting := VesselInspectorRows.new(ship, false)
	ship.escorted = true
	var escorted := VesselInspectorRows.new(ship, false)
	ship.escort = tug
	var named := VesselInspectorRows.new(ship, false)
	var vessel := Vessel.new()
	var generic := VesselInspectorRows.new(vessel, false)
	ship.free()
	vessel.free()
	if normal.rows.slice(2) != [["Distance to go", "1.5 km"], ["Pilot", "Boards on the way in"]]:
		return fail("Cargo passage rows changed")
	if (
		waiting.rows.back() != ["Escort", "Awaiting a tug"]
		or escorted.rows.back() != ["Escort", "Escorted"]
	):
		return fail("Cargo escort state was lost")
	if named.rows.back() != ["Escort", tug.vessel_name]:
		return fail("Assigned escort name was lost")
	return (
		generic.rows.back() == ["Distance to go", "0.0 km"]
		or fail("Generic vessel fallback changed")
	)
