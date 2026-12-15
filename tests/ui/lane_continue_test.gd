extends "res://tests/support/ui_test_driver.gd"
## Load an authored company at each construction boundary. Compare reservations
## before the first service tick, then let the purchased lane take traffic.
const PORT := "island-1/0"
const STAGE = Terminal.WorkStage
var restored := {}
var restored_cash := 0.0
var restored_capacity := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	root.size = Vector2i(1366, 1024)
	var slot := preload("res://tests/support/temporary_company.gd").new()
	if not slot.open():
		quit(1)
		return
	scene_changed.connect(watch_load)
	var passed := await exercise()
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	slot.close()
	if passed:
		print("TEST PASSED")
	quit(0 if passed else 1)


func watch_load() -> void:
	if current_scene is WorldSession:
		current_scene.world_ready.connect(capture_opening, CONNECT_ONE_SHOT)


func port() -> Terminal:
	var sim: Simulation = current_scene.sim
	return sim.terminals[sim.map.town_by_key(PORT).id]


func capture_opening() -> void:
	restored = TerminalHoldingSnapshot.capture(port())
	restored_cash = current_scene.sim.ledger.cash
	restored_capacity = port().capacity()


func exercise() -> bool:
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	if not await enter_game("New company", Scenes.MAIN_MAP):
		return false
	current_scene.hud.set_speed(0)
	var initial_cash: float = current_scene.sim.ledger.cash
	if port().capacity() != 14 or not port().buy_holding_lane():
		return fail("Purchase Port Rosario's first lane")
	if current_scene.sim.ledger.cash != initial_cash - MapData.HOLDING_LANE_PRICE:
		return fail("Debit one holding lane")
	for stage in [STAGE.DRAINING, STAGE.ARRIVING, STAGE.PAVING, STAGE.LEAVING, STAGE.OPEN]:
		if not await reopen(stage):
			return false
	return await verify_use()


func reopen(stage: int) -> bool:
	if not await reach(stage):
		return false
	var expected := TerminalHoldingSnapshot.capture(port())
	var cash: float = current_scene.sim.ledger.cash
	if expected.is_empty() or current_scene.save_company() != OK:
		return fail("Save at " + str(stage))
	restored = {}
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	if not await enter_game("Continue", Scenes.MAIN_MAP):
		return false
	current_scene.hud.set_speed(0)
	return compare_restore(stage, expected, cash)


func compare_restore(stage: int, expected: Dictionary, cash: float) -> bool:
	if RegionEntryState.company_name != "Island Ferries" or absf(restored_cash - cash) > .001:
		return fail("Continue changed the company or balance")
	if restored.is_empty() or restored_capacity != (21 if stage == STAGE.OPEN else 14):
		return fail("Continue changed available capacity")
	for key in ["stage", "staging", "paved", "lanes", "passengers", "waiting_trucks"]:
		if restored.get(key) != expected.get(key):
			return fail("Continue changed " + key)
	if absf(restored.remaining - expected.remaining) > .001:
		return fail("Lost construction time")
	if current_scene.sim.ledger.today.purchases != MapData.HOLDING_LANE_PRICE:
		return fail("Construction charge changed")
	print("Restored ", restored.stage, " ", restored.remaining, " capacity ", restored_capacity)
	return true


func verify_use() -> bool:
	if port().capacity() != 21 or not port().extra_lane:
		return fail("Missing completed lane")
	current_scene.hud.set_speed(Hud.Speed.FAST)
	for frame in 5000:
		await process_frame
		if not port().extra_lane.queue.is_empty():
			print("Purchased lane used at ", frame)
			return (
				current_scene.sim.ledger.today.purchases == MapData.HOLDING_LANE_PRICE
				or fail("Extra lane charge")
			)
	return fail("No traffic in restored lane")


func reach(stage: int) -> bool:
	if port().work_stage != stage:
		current_scene.hud.set_speed(Hud.Speed.FAST)
		for frame in 3000:
			await process_frame
			if port().work_stage == stage:
				break
		current_scene.hud.set_speed(0)
	return port().work_stage == stage or fail("Never reached stage " + str(stage))
