extends "res://tests/support/ui_test_driver.gd"
## Verify the single quick-save slot through the menu, an F5 press, and reopening Play.


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	root.size = Vector2i(1366, 1024)
	var folder := "user://quick-save-ui-%d" % OS.get_process_id()
	DirAccess.make_dir_absolute(folder)
	var path := folder.path_join("company.json")
	SaveGame._path = path
	var passed := await exercise_slot(path)
	if passed:
		passed = await check_invalid_slot(path)
	if passed:
		passed = await check_long_company()
	if passed:
		passed = await check_generated_slot()
	SaveGame._path = SaveGame.PATH
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))
	DirAccess.remove_absolute(folder)
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	if passed:
		print("TEST PASSED")
	quit(0 if passed else 1)


func exercise_slot(path: String) -> bool:
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	if not await check_empty_board():
		return false
	if not await enter_game("Mission sandbox", Scenes.MAIN_MAP):
		return false
	var session: WorldSession = current_scene
	session.hud.set_speed(0)
	session.sim.day = 23
	var terminal: Terminal = session.sim.terminals[session.sim.map.town_by_key("island-1/0").id]
	if not terminal.buy_holding_lane():
		return fail("Could not purchase the lane before saving")
	if not await press("MENU"):
		return false
	var menu := game_menu(session.hud)
	if not menu.visible or menu.is_item_disabled(menu.get_item_index(0)):
		return fail("The authored map should offer Save game")
	menu.hide()
	await process_frame
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F5
	key.keycode = KEY_F5
	key.pressed = true
	session.sim.minutes = 721.5
	root.push_input(key)
	return (
		check_slot(session)
		and await check_periodic_save(session, path)
		and await try_failed_save(session, menu, path)
	)


func check_periodic_save(session: WorldSession, path: String) -> bool:
	var timer := session._autosave_timer
	if not timer or not timer.ignore_time_scale or timer.wait_time != WorldSession.AUTOSAVE_SECONDS:
		return fail("Periodic saving must use the real-time interval")
	var previous := FileAccess.get_file_as_bytes(path)
	session.sim.minutes = 730
	timer.start(0.05)
	await timer.timeout
	if FileAccess.get_file_as_bytes(path) != previous:
		return fail("Paused play rewrote the slot")
	session.hud.set_speed(2)
	await timer.timeout
	session.hud.set_speed(0)
	timer.start(WorldSession.AUTOSAVE_SECONDS)
	var saved := SaveGame.read()
	return (
		(
			saved.minutes >= 730
			and saved.snapshot.ledger.today.purchases == MapData.HOLDING_LANE_PRICE
		)
		or fail("Periodic save lost the clock or the paid lane")
	)


func check_empty_board() -> bool:
	root.size = Vector2i(900, 900)
	await process_frame
	await process_frame
	for button: Button in current_scene.find_children("*", "Button", true, false):
		if button.text == "Continue" and button.is_visible_in_tree():
			return fail("Continue should be hidden for an empty slot")
		if (
			button.is_visible_in_tree()
			and not root.get_visible_rect().encloses(button.get_global_rect())
		):
			return fail("The square window cropped the %s control" % button.text)
	root.size = Vector2i(1366, 1024)
	return true


func check_invalid_slot(path: String) -> bool:
	var corrupted := SaveGame.read()
	corrupted.snapshot.ledger = {}
	var contents := JSON.stringify(corrupted, "", true, true)
	if SavedText.replace(path, contents) != OK:
		return fail("Could not prepare a damaged ledger")
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	if not await press("Continue"):
		return false
	var deadline := Time.get_ticks_msec() + 90000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if (
			current_scene
			and current_scene.scene_file_path == Scenes.MENU
			and current_scene.get_node("LoadError").visible
		):
			if FileAccess.get_file_as_string(path) != contents:
				return fail("Load failure overwrote the damaged slot")
			if not await enter_game("Recover save", Scenes.MAIN_MAP):
				return false
			var sim: Simulation = current_scene.sim
			return (
				(
					sim.day == 23
					and sim.ledger.today.purchases == MapData.HOLDING_LANE_PRICE
					and FileAccess.get_file_as_string(path) == contents
				)
				or fail("Recovery changed the original file or lost the paid lane")
			)

	return fail("Continue did not return to the departure board with a load error")


func check_generated_slot() -> bool:
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	if not await open_fresh_sandbox(456):
		return false
	Scenes.go(self, Scenes.MENU)
	await scene_changed
	if not await open_fresh_sandbox(123):
		return false
	var game: WorldSession = current_scene
	game.hud.set_speed(0)
	var ferry := game.sim.ferries[0]
	ferry.ferry_name = "Rainier"
	if not game.sim.reschedule(ferry, ferry.stops, [540]):
		return fail("Could not edit the working ferry’s departure")
	ferry.set_pace(FerryPace.ECONOMY)
	game.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	var saved := SaveGame.read()
	if saved.get("region") != "generated" or saved.snapshot.network.seed != "123":
		return fail("Backgrounding did not save the generated region")
	ferry.ferry_name = "Rainier II"
	var key := InputEventKey.new()
	key.physical_keycode = KEY_M
	key.keycode = KEY_M
	key.pressed = true
	root.push_input(key)
	await scene_changed
	return await continue_saved_sandbox()


func continue_saved_sandbox() -> bool:
	current_scene.roll_sandbox_seed = func() -> int: return 999
	if not await enter_game("Continue", Scenes.SANDBOX):
		return false
	var restored: Ferry = current_scene.sim.ferries[0]
	if (
		current_scene.map.map_seed != 123
		or restored.ferry_name != "Rainier II"
		or restored.timetable != [540]
		or restored.pace != FerryPace.ECONOMY
	):
		return fail("Continue lost the saved Sandbox seed, hull, departure or commanded pace")
	Scenes.go(self, Scenes.MENU)
	await scene_changed
	return await open_fresh_sandbox(999)


func open_fresh_sandbox(seed_value: int) -> bool:
	current_scene.roll_sandbox_seed = func() -> int: return seed_value
	if not await enter_game("Sandbox", Scenes.SANDBOX):
		return false
	return current_scene.map.map_seed == seed_value or fail("Fresh Sandbox used a stale seed")


func check_long_company() -> bool:
	var name_text := "W".repeat(32)
	var legacy := {
		"scenario": Scenario.OPENING,
		"unlimited": false,
		"day": 123,
		"minutes": 480,
		"company": name_text
	}
	if SavedText.replace(SaveGame._path, JSON.stringify(legacy)) != OK:
		return fail("Could not prepare the long-name save")
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	var ink: Label = ui_label(current_scene.get_node("Board"), "BoardLine3")
	if not ink.text.begins_with("Day 123") or not ink.text.ends_with(name_text):
		return fail("The end ellipsis must preserve the day for a maximum-width name")
	if not await check_name_dialog():
		return false
	if not await enter_game("Continue", Scenes.MAIN_MAP):
		return false
	if current_scene.sim.day != 123:
		return fail("An older date-only company did not reopen")
	return await leave_after_write_failure(current_scene)


func leave_after_write_failure(session: WorldSession) -> bool:
	var path := SaveGame._path
	var original := FileAccess.get_file_as_bytes(path)
	SaveGame._path = path.path_join("cannot-write")
	game_menu(session.hud).id_pressed.emit(2)
	SaveGame._path = path
	var dialog := session.hud.find_child("LeaveConfirmation", true, false) as ConfirmationDialog
	if not is_instance_valid(dialog) or not dialog.visible:
		return fail("An unwritable slot must offer the option to stay")
	dialog.get_ok_button().pressed.emit()
	await scene_changed
	return (
		(
			current_scene.scene_file_path == Scenes.MENU
			and FileAccess.get_file_as_bytes(path) == original
		)
		or fail("Leave without saving must preserve the previous company")
	)


func check_name_dialog() -> bool:
	var opener: Button = current_scene.get_node("Board/Rows/Departures/NewCompany")
	opener.grab_focus()
	if not await press("New company"):
		return false
	var dialog: Control = ui_control(current_scene, "CompanyNameDialog")
	for step in 4:
		var event := InputEventAction.new()
		event.action = &"ui_focus_next"
		event.pressed = true
		root.push_input(event)
		await process_frame
		var focused := root.gui_get_focus_owner()
		if not focused or not dialog.is_ancestor_of(focused):
			return fail("Tab navigation left the open company naming panel")
	if not await press("Cancel"):
		return false
	await process_frame
	return root.gui_get_focus_owner() == opener or fail("Cancel should return focus to New company")


func check_slot(session: WorldSession) -> bool:
	var saved := SaveGame.read()
	if (
		saved.get("scenario") != Scenario.OPENING
		or saved.get("day") != 23
		or saved.get("minutes") != 721.5
		or not saved.has("snapshot")
	):
		return fail(
			(
				"F5 did not write the scenario and exact date: %s, toast %s"
				% [saved, ui_label(session.hud, "ToastTitle").text]
			)
		)
	if saved.get("company") != "Island Ferries" or saved.get("unlimited") != true:
		return fail("Quick save lost the company name or mission mode")
	return true


func try_failed_save(session: WorldSession, menu: PopupMenu, path: String) -> bool:
	var bytes := FileAccess.get_file_as_bytes(path)
	var ferry := session.sim.ferries[0]
	ferry.manual_orders.holding = true
	menu.id_pressed.emit(0)
	ferry.manual_orders.holding = false
	if (
		ui_label(session.hud, "ToastTitle").text != "SAVE UNAVAILABLE"
		or FileAccess.get_file_as_bytes(path) != bytes
	):
		return fail("An unsupported state replaced the saved company")
	SaveGame._path = path.path_join("cannot-write")
	menu.id_pressed.emit(0)
	SaveGame._path = path
	if (
		ui_label(session.hud, "ToastTitle").text != "SAVE FAILED"
		or FileAccess.get_file_as_bytes(path) != bytes
	):
		return fail("A failed save must report failure and preserve the previous slot")
	ferry.manual_orders.holding = true
	menu.id_pressed.emit(2)
	var dialog := session.hud.find_child("LeaveConfirmation", true, false) as ConfirmationDialog
	if (
		not is_instance_valid(dialog)
		or not dialog.visible
		or FileAccess.get_file_as_bytes(path) != bytes
	):
		return fail("Leaving during unsupported service must offer a choice and preserve the slot")
	dialog.get_cancel_button().pressed.emit()
	await process_frame
	await process_frame
	if (
		current_scene != session
		or is_instance_valid(
			session.hud.find_child("LeaveConfirmation", true, false) as ConfirmationDialog
		)
	):
		return fail("Keep playing must return to the same company")
	ferry.manual_orders.holding = false
	session.sim.minutes = 740.5
	menu.id_pressed.emit(2)
	await scene_changed
	return await reopen_slot()


func reopen_slot() -> bool:
	var company_line := false
	for label: Label in current_scene.find_children("*", "Label", true, false):
		if (
			label.is_visible_in_tree()
			and label.text.contains("Island Ferries")
			and label.text.contains("Day 23")
		):
			company_line = true
	if not company_line:
		return fail("The departure board did not display the saved company and day")
	if not await enter_game("Continue", Scenes.MAIN_MAP):
		return false
	var loaded: WorldSession = current_scene
	if loaded.sim.ledger.today.purchases != MapData.HOLDING_LANE_PRICE:
		return fail("Continue lost or duplicated the paid holding lane")
	if loaded.sim.day != 23 or absf(loaded.sim.minutes - 740.5) > 2.0:
		return fail("Loading the slot did not restore the saved clock")
	if (
		loaded.scenario.cash != CompanyLedger.UNLIMITED_CASH
		or RegionEntryState.company_name != "Island Ferries"
	):
		return fail("Loading the slot did not restore the mission mode and company")
	return true
