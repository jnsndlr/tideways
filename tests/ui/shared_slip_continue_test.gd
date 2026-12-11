extends "res://tests/support/ui_test_driver.gd"
## Compare an uninterrupted shared-slip encounter with Continue from the offshore hold.

const SCENARIO := "res://maps/shared_slip.json"
const MADRONA := "island-2/"
var slot: DirAccess


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	slot = DirAccess.create_temp("shared-slip")
	SaveGame._path = slot.get_current_dir().path_join("company.json")
	root.size = Vector2i(1366, 1024)
	var passed := await replay()
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	SaveGame._path = SaveGame.PATH
	if passed:
		print("TEST PASSED")
	quit(0 if passed else 1)


func replay() -> bool:
	preload("res://scripts/main_map.gd").start_session(SCENARIO, false, "Shared slip test")
	RegionEntryState.player_company = true
	change_scene_to_file(Scenes.MAIN_MAP)
	await scene_changed
	var session: WorldSession = current_scene
	if not session.built:
		await session.world_ready
	var boats := session.sim.ferries
	boats[0].set_pace(FerryPace.FULL_AHEAD)
	boats[1].set_pace(FerryPace.ECONOMY)
	Engine.time_scale = 6.0
	var waiter := await find_hold(boats)
	if waiter == null:
		return fail("No exclusive offshore hold at Madrona")
	var first := waiter._waiting_for.ferry_name
	var second := waiter.ferry_name
	var distance := waiter.path_left()
	var point := waiter.position
	print("HOLD %s docked, %s waiting at %.3f m, %s" % [first, second, distance, point])
	if session.save_company() != OK:
		return fail("Could not save the offshore hold")
	# Keep the saved instant intact while observing the uninterrupted branch.
	session._autosave_timer.stop()
	if not await clears_in_order(boats, first, second):
		return false
	Engine.time_scale = 1.0
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	if not await enter_game("Continue", Scenes.MAIN_MAP):
		return false
	return await check_restored(first, second, distance, point)


func check_restored(first: String, second: String, distance: float, point: Vector3) -> bool:
	var session: WorldSession = current_scene
	var boats := session.sim.ferries
	Engine.time_scale = 6.0
	for boat in boats:
		if boat.ferry_name == second:
			if not holding(boat) or boat._waiting_for.ferry_name != first:
				return fail("Continue changed priority at Madrona")
			if absf(boat.path_left() - distance) > 1.0 or boat.position.distance_to(point) > 1.0:
				return fail("Continue displaced the waiting ferry")
	return await clears_in_order(boats, first, second)


func docked(boat: Ferry) -> bool:
	return boat.state != FerryVoyage.State.SAILING and boat.here().town.key.begins_with(MADRONA)


func holding(boat: Ferry) -> bool:
	return (
		boat.state == FerryVoyage.State.SAILING
		and boat.destination().town.key.begins_with(MADRONA)
		and boat.speed < 0.2
		and boat._waiting_for != null
		and docked(boat._waiting_for)
	)


func find_hold(boats: Array[Ferry]) -> Ferry:
	for frame in 40000:
		await process_frame
		if docked(boats[0]) and docked(boats[1]):
			return null
		for boat in boats:
			if holding(boat):
				return boat
	return null


func clears_in_order(boats: Array[Ferry], first: String, second: String) -> bool:
	var cleared := false
	for frame in 40000:
		await process_frame
		var at_slip := ""
		for boat in boats:
			if docked(boat):
				if not at_slip.is_empty():
					return fail("Both ferries occupied the working slip")
				at_slip = boat.ferry_name
		if at_slip != first:
			cleared = true
		if at_slip == first and cleared:
			return fail("First ferry docked twice before the waiting ferry")
		if at_slip == second:
			print("DOCKED %s then %s" % [first, second])
			return true
	return fail("Waiting ferry never docked")
