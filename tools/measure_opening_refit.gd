extends SceneTree
## Fresh-process timing from the menu through the opening fade, then the first
## refit with the camera on the incoming tow. Run the same script on both builds.
## godot --path . --resolution 1280x800 --script tools/measure_opening_refit.gd


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	for i in 30:
		await process_frame
	var start := Time.get_ticks_usec()
	current_scene._play("", "Opening load timing")
	var last := start
	var entry_max := 0.0
	while root.has_node(LoadingScreen.LAYER_NAME):
		await process_frame
		Engine.max_fps = 60
		var now := Time.get_ticks_usec()
		var loading := current_scene as WorldSession
		if loading and loading.rig:
			entry_max = maxf(entry_max, (now - last) / 1000.0)
		last = now
		if now - start > 120000000:
			push_error("Timed out opening the map")
			quit(1)
			return
	var world := current_scene as WorldSession
	if not world or not world.built:
		quit(1)
		return
	print(
		(
			"Menu to playable %.1f ms, longest map entry frame %.1f ms"
			% [(last - start) / 1000.0, entry_max]
		)
	)
	for i in 60:
		await process_frame
	var terminal: Terminal
	for candidate: Terminal in world.sim.terminals.values():
		if candidate.town.key.begins_with("island-2/"):
			terminal = candidate
			break
	if not terminal:
		push_error("Could not find the opening terminal on Madrona")
		quit(1)
		return
	var town := terminal.town
	var slip := terminal.next_refit()
	world.hud.select_town(town, true)
	world.rig.focus_on(terminal.to_global(Vector3(town.slip_offset(slip), 0, 390)), 240.0)
	world.rig.snap()
	for i in 90:
		await process_frame
		Engine.max_fps = 60
	var idle_max := 0.0
	last = Time.get_ticks_usec()
	for i in 60:
		await process_frame
		var now := Time.get_ticks_usec()
		idle_max = maxf(idle_max, (now - last) / 1000.0)
		last = now
	var ordered := Time.get_ticks_usec()
	if not terminal.buy_refit(slip):
		push_error("Could not order the opening refit")
		quit(1)
		return
	var order_ms := (Time.get_ticks_usec() - ordered) / 1000.0
	var frames: Array[float] = []
	var visible_ms := -1.0
	last = ordered
	for i in 120:
		await process_frame
		var now := Time.get_ticks_usec()
		frames.append((now - last) / 1000.0)
		last = now
		var crew := terminal.get_node_or_null("SlipRefitCrew") as SlipRefitCrew
		if crew and crew.visible and visible_ms < 0.0:
			visible_ms = (now - ordered) / 1000.0
	frames.sort()
	print(
		(
			"Order %.3f ms, crew visible %.1f ms, idle max %.1f ms, refit p95 %.1f ms, refit max %.1f ms"
			% [order_ms, visible_ms, idle_max, frames[113], frames.back()]
		)
	)
	quit(0 if visible_ms >= 0.0 else 1)
