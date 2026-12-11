extends "res://tests/support/ui_test_driver.gd"


class OverlappingPod:
	extends Cetaceans
	var visit := Wildlife.Visit.new()

	func pick(_screen: Vector2, _cam: Camera3D) -> Wildlife.Visit:
		return visit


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
		if (
			not exercise_map_picking(current_scene.hud)
			or not await exercise_vessel_inspector(current_scene.hud)
			or not exercise_aircraft_picking(current_scene)
		):
			quit(1)
			return
	print("TEST PASSED")
	quit(0)


## Repeat on both sides of a menu round trip. Use a fixed aircraft directly
## above a ferry so randomized airport parking cannot change the test.
func exercise_aircraft_picking(session: WorldSession) -> bool:
	var air := session.air_traffic
	if not air:
		return fail("The session did not attach air traffic")
	air.name = "RenamedAirLayer"
	air.set_process(false)
	var hud := session.hud
	var rig := session.rig
	var ferry: Ferry = session.sim.ferries.front()
	rig.focus_on(ferry.global_position, 260.0)
	rig.snap()
	var plane := AirTraffic.Craft.new()
	plane.tail = "N458T"
	plane.node = Node3D.new()
	air.add_child(plane.node)
	air.planes.append(plane)
	plane.node.global_position = ferry.global_position + Vector3.UP * 7.5
	var point := rig.camera.unproject_position(ferry.global_position + Vector3.UP * 9.0)

	var original := session.cetaceans
	var pod := OverlappingPod.new()
	pod.visit.species = session.sim.wildlife.species.front()
	session.cetaceans = pod
	click_map(point)
	session.cetaceans = original
	var photographed := pod.visit.photographed
	pod.free()
	if not photographed or hud.selected_plane or hud.selected_ferry:
		return fail("A wildlife photo must have priority over aircraft and ferries")

	click_map(point)
	if (
		hud.selected_plane != plane
		or rig.follow != plane.node
		or not has_visible_label(hud, plane.tail)
	):
		return fail(
			"The renamed aircraft layer must still select and follow the plane over a ferry"
		)
	hud.clear_selection()
	air.free()
	if session.pick_aircraft(point, rig.camera, 120.0) != null:
		return fail("A removed traffic layer must return no aircraft")
	click_map(point)
	if hud.selected_ferry != ferry or rig.follow != ferry:
		return fail("Without aircraft the same click must reach the ferry")
	return true


func exercise_map_picking(hud: Hud) -> bool:
	var rig := hud.rig
	var traffic := hud.sim.marine
	var sailboat: Sailboat = traffic.sailboats.front()
	var cargo: CargoShip = traffic.cargo_ships.front()
	var ferry: Ferry = hud.sim.ferries.front()
	rig.target_pitch = CameraRig.MAX_PITCH
	for boat: Vessel in [sailboat, cargo]:
		rig.focus_on(boat.global_position, 260.0)
		rig.snap()
		click_map(rig.camera.unproject_position(boat.global_position))
		var row := "Passages" if boat == sailboat else "Pilot"
		if hud.selected_vessel != boat or rig.follow != boat or not has_visible_label(hud, row):
			return fail("Map click did not inspect %s with its %s row" % [boat.type_text(), row])

	# Move the small boat alongside the ferry for this click only. A point just
	# on the sailboat's side of halfway distinguishes weighted picking from raw distance.
	rig.focus_on(ferry.global_position, 260.0)
	rig.snap()
	var original := sailboat.global_position
	sailboat.global_position = ferry.global_position + rig.camera.global_basis.x * 8.0
	var ferry_point := rig.camera.unproject_position(ferry.global_position)
	var sailboat_point := rig.camera.unproject_position(sailboat.global_position)
	click_map(ferry_point.lerp(sailboat_point, 0.55))
	sailboat.global_position = original
	if hud.selected_ferry != ferry or rig.follow != ferry:
		return fail("A nearby small boat stole the ferry click")

	var water := cargo.path.sample(cargo.s + 250.0)
	rig.focus_on(Vector3(water.x, 0.0, water.y), 260.0)
	rig.snap()
	var point := rig.camera.unproject_position(rig.target_pos)
	var surface: Variant = rig.pick_terrain(point)
	if surface == null or surface.y >= 0.6:
		return fail("The cargo channel fixture must provide an open-water click")
	click_map(point)
	return (
		(
			hud.selected_ferry == null
			and hud.selected_vessel == null
			and hud.selected_town == null
			and hud.selected_plane == null
			and rig.follow == null
		)
		or fail("Clicking open water retained a selection")
	)


func has_visible_label(hud: Hud, text: String) -> bool:
	for label: Label in hud.find_children("*", "Label", true, false):
		if label.is_visible_in_tree() and label.text == text:
			return true
	return false


func click_map(point: Vector2) -> void:
	var move := InputEventMouseMotion.new()
	move.position = point
	root.push_input(move, true)
	for down: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.position = point
		click.pressed = down
		root.push_input(click, true)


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
