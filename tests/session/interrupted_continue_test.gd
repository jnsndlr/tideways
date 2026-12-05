extends "res://tests/ui/historical_company_test.gd"
## Run interrupt and reopen in separate engine processes sharing a disposable slot.

var primary_text := ""
var backup_text := ""


func _run() -> void:
	var mode := OS.get_environment("TIDEWAYS_CONTINUE_PHASE")
	var path := OS.get_environment("TIDEWAYS_TEST_COMPANY_SLOT")
	if path.is_empty() or mode not in ["menu", "quit", "reopen"]:
		fail("Expected a disposable slot and menu, quit or reopen")
		quit(1)
		return
	SaveGame._path = path
	primary_text = FileAccess.get_file_as_string(FIXTURE)
	var backup: Dictionary = JSON.parse_string(primary_text)
	_checkpoint = backup.snapshot.duplicate(true)
	backup.company = "Earlier company"
	backup.snapshot.ledger.cash -= 100.0
	backup_text = JSON.stringify(backup, "", true, true)
	root.size = Vector2i(1366, 1024)
	var reopen := mode == "reopen"
	var passed := (reopen or _seed_slot()) and _files_match(false)
	if passed:
		change_scene_to_file(Scenes.MENU)
		await scene_changed
		if reopen:
			passed = await _reopen()
		else:
			passed = await _interrupt(mode)
	if passed:
		print("TEST PASSED")
	quit(0 if passed else 1)


func _seed_slot() -> bool:
	var slot := CompanySaveSlot.new(SaveGame._path)
	return (
		(
			not FileAccess.file_exists(slot.path)
			and slot.replace(backup_text) == OK
			and slot.finish_load(slot.path, backup_text.sha256_text(), true) == OK
			and slot.replace(primary_text) == OK
		)
		or fail("Could not create a fresh primary and an older confirmed copy")
	)


func _files_match(confirmed: bool) -> bool:
	var path := SaveGame._path
	return (
		(
			FileAccess.get_sha256(path) == primary_text.sha256_text()
			and (
				FileAccess.get_sha256(path + ".confirmed")
				== (primary_text if confirmed else backup_text).sha256_text()
			)
			and not FileAccess.file_exists(path + ".rejected-" + primary_text.sha256_text())
		)
		or fail("Continue changed, rejected or prematurely confirmed the company")
	)


func _interrupt(mode: String) -> bool:
	if not await press("Continue"):
		return false
	var deadline := Time.get_ticks_msec() + 90000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var session := current_scene as WorldSession
		if not session or not session.sim or session.built:
			continue
		# The candidate has restored its ledger and is still staging its views.
		if not session.get_node_or_null("Grass") or session.hud != null:
			continue
		if session.sim.ledger.cash != _checkpoint.ledger.cash or not _files_match(false):
			return fail("Missed the newer company during its unfinished restore")
		if mode == "quit":
			return true  # The driver quits here. The next process checks the files again.
		var world: WeakRef = weakref(session)
		var simulation: WeakRef = weakref(session.sim)
		change_scene_to_file(Scenes.MENU)
		await scene_changed
		return (
			(
				current_scene.scene_file_path == Scenes.MENU
				and world.get_ref() == null
				and simulation.get_ref() == null
				and _files_match(false)
			)
			or fail("Menu retained an unfinished company")
		)
	return fail("Did not reach the unfinished Continue milestone")


func _reopen() -> bool:
	node_added.connect(_watch)
	if not await enter_game("Continue", Scenes.MAIN_MAP):
		return false
	if not _matched or RegionEntryState.company_name != "Island Ferries" or not _files_match(true):
		return fail("Continue did not restore and confirm the newer company")
	var sim: Simulation = current_scene.sim
	sim.process_mode = Node.PROCESS_MODE_INHERIT
	return await _receipts(sim) or fail("The first operating charges or passenger fare changed")
