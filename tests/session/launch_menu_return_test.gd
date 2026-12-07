extends SceneTree
## Start through the real menu with a process argument, then leave the explicit session.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Engine.max_fps = 37
	var expected := Scenes.SANDBOX if "--seed=123" in OS.get_cmdline_user_args() else Scenes.MENU
	change_scene_to_file(Scenes.MENU)
	for i in 12:
		await process_frame
	if not current_scene or current_scene.scene_file_path != expected:
		push_error("Expected initial scene %s" % expected)
		quit(1)
		return
	if expected == Scenes.SANDBOX:
		var expected_cap := 37 if DisplayServer.get_name() == "headless" else WorldSession.MAX_FPS
		if "--bench=1" in OS.get_cmdline_user_args():
			expected_cap = 0
		if Engine.max_fps != expected_cap:
			push_error("Expected the session frame cap %d" % expected_cap)
			quit(1)
			return
		Scenes.go(self, Scenes.MENU)
		for i in 12:
			await process_frame
		if not current_scene or current_scene.scene_file_path != Scenes.MENU:
			push_error("The explicit launch redirected again after returning to the menu")
			quit(1)
			return
	if Engine.max_fps != 37:
		push_error("The menu did not restore the incoming frame cap")
		quit(1)
		return
	print("TEST PASSED")
	quit()
