extends "res://tests/support/ui_test_driver.gd"
## Reopen a pending two-stop timetable and follow it to its activation at the next call.

var active: Array[int]
var pending: Array[int]
var times: Array[int] = [620, 1000]
var quote: Dictionary


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	root.size = Vector2i(1366, 1024)
	var folder := DirAccess.create_temp("timetable-forecast-continue")
	if not folder:
		quit(1)
		return
	var previous := SaveGame._path
	SaveGame._path = folder.get_current_dir().path_join("company.json")
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	var passed := await enter_game("New company", Scenes.MAIN_MAP) and await save_edit()
	if passed:
		change_scene_to_file(Scenes.MENU)
		await scene_changed
		passed = await enter_game("Continue", Scenes.MAIN_MAP) and await check_activation()
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	SaveGame._path = previous
	if passed:
		print("TEST PASSED")
	quit(0 if passed else 1)


func save_edit() -> bool:
	var session: WorldSession = current_scene
	var ferry := session.sim.ferries[0]
	session.hud.set_speed(Hud.Speed.FAST)
	for frame in 2400:
		await process_frame
		if ferry.state == FerryVoyage.State.SAILING and ferry.traveled > 80.0:
			break
	if ferry.state != FerryVoyage.State.SAILING:
		return fail("The opening ferry never left the dock")
	session.hud.set_speed(0)
	active = ferry.stops.duplicate()
	pending = [ferry.destination().town.id, ferry.here().town.id]
	if not session.sim.reschedule(ferry, pending, times):
		return fail("Could not submit the new timetable underway")
	quote = ferry.daily_cost(pending, times)
	if not pending_matches(ferry):
		return fail("The pending plan or daily quote was missing before save")
	print("PENDING ", JSON.stringify([active, pending, times, quote], "", true, true))
	return session.save_company() == OK or fail("Could not save an underway timetable edit")


func pending_matches(ferry: Ferry) -> bool:
	return (
		ferry.state == FerryVoyage.State.SAILING
		and ferry.stops == active
		and ferry.timetable.is_empty()
		and ferry.next_stops == pending
		and ferry.service_times() == times
		and not quote.is_empty()
		and ferry.planned_daily_cost() == quote
	)


func check_activation() -> bool:
	var session: WorldSession = current_scene
	var ferry := session.sim.ferries[0]
	if not pending_matches(ferry):
		return fail("Continue lost the pending timetable or changed its quote")
	session.hud.set_speed(Hud.Speed.FAST)
	for frame in 2400:
		await process_frame
		if ferry.next_stops.is_empty():
			break
	if (
		ferry.stops != pending
		or ferry.timetable != times
		or ferry.here().town.id != pending[0]
		or ferry.state == FerryVoyage.State.SAILING
		or ferry.planned_daily_cost() != quote
	):
		return fail("The plan did not activate with the same quote at the next call")
	print("ACTIVATED ", ferry.here().town.key, " ", JSON.stringify(ferry.timetable))
	return true
