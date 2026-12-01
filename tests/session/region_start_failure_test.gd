extends "res://tests/support/ui_test_driver.gd"


class EmptyRegion:
	extends WorldSession

	func _ready() -> void:
		async_build = true
		await _start_region(MapGenerator.new(), func(): pass)

	func intro(_islands: int) -> Array[String]:
		return []

	func regenerate() -> void:
		pass


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var old := SaveGame._path
	SaveGame._path = "user://region-start-%d.json" % OS.get_process_id()
	var legacy := {"day": 3, "minutes": 480, "scenario": Scenario.OPENING, "unlimited": false}
	var original := JSON.stringify(legacy)
	var ok := SavedText.replace(SaveGame._path, original) == OK
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	current_scene._play("user://missing-scenario-%d.json" % OS.get_process_id(), "Test")
	ok = ok and await _wait_for_error("scenario")
	if ok:
		change_scene_to_node(EmptyRegion.new())
		await scene_changed
		ok = await _wait_for_error("region")
	if ok:
		ok = FileAccess.get_file_as_string(SaveGame._path) == original
	if ok:
		RegionEntryState.layout = MapLayout.new()
		RegionEntryState.unsaved = true
		ok = await enter_game("New company", Scenes.MAIN_MAP)
	if ok:
		var session := current_scene as WorldSession
		ok = session.can_quick_save() and session.sim.ferries[0].ferry_name == "Hiyu"
	if ok:
		print("TEST PASSED")
	else:
		fail("Region startup recovery or the fresh company retry failed")
	DirAccess.remove_absolute(SaveGame._path)
	SaveGame._path = old
	quit(0 if ok else 1)


func _wait_for_error(fragment: String) -> bool:
	var deadline := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if current_scene and current_scene.scene_file_path == Scenes.MENU:
			var error: Label = current_scene.get_node("LoadError")
			if error.visible and fragment in error.text and not _loading():
				return true
	return fail("Missing recovery message for " + fragment)
