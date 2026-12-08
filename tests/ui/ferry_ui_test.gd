extends "res://tests/support/ui_test_driver.gd"
## Exercise the menu and ferry inspector with the project's normal canvas scaling.

const LANDSCAPE_SIZES := [Vector2i(1366, 1024), Vector2i(1133, 744)]


func _initialize() -> void:
	run.call_deferred()


func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	root.push_input(event)
	event.pressed = false
	root.push_input(event)


func run() -> void:
	GameSettings._path = "user://test-layout-%d.cfg" % OS.get_process_id()
	for size: Vector2i in LANDSCAPE_SIZES:
		root.size = size
		if not await exercise_layout():
			quit(1)
			return
		print("Fleet UI passed at %s, game canvas %s." % [root.size, root.get_visible_rect().size])
	print("TEST PASSED")
	quit(0)


func exercise_layout() -> bool:
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	if not await press("Settings") or not await press("Done"):
		return false
	current_scene.roll_sandbox_seed = func() -> int: return 123
	if not await enter_game("Sandbox", Scenes.SANDBOX):
		return false
	var hud: Hud = current_scene.hud
	if Engine.time_scale != 1.0 or ui_label(hud, "GameSpeedLabel").text != "1x":
		return fail("The region should open at 1x")
	var boat: Ferry = current_scene.sim.ferries[0]
	if not await sandbox_save_enabled(hud):
		return false
	if not exercise_shortcuts(hud):
		return false
	if not await press("FLEET") or not await press(boat.ferry_name, true):
		return false
	if (
		not ui_control(hud, "FerryInspector").visible
		or ui_label(hud, "FerryName").text != "M/V " + boat.ferry_name.to_upper()
		or hud.rig.follow != boat
	):
		return fail("Wrong ferry inspector or follow target")
	if not await press("Stop Following"):
		return false
	if hud.rig.follow != null:
		return fail("Stop following left the camera locked")
	if not await press("Follow Vessel"):
		return false
	if hud.rig.follow != boat:
		return fail("Follow did not restore the camera target")
	key(KEY_ESCAPE)
	if (
		hud.selected_ferry != null
		or hud.rig.follow != null
		or ui_control(hud, "FerryInspector").visible
	):
		return fail("Escape left stale selection")
	if not await exercise_map_controls(hud):
		return false
	if not await exercise_layer_controls(hud, boat):
		return false
	if not exercise_touch_camera(hud.rig):
		return false
	if not await exercise_speed_slider(hud):
		return false
	key(KEY_M)
	for i in 4:
		await process_frame
	if current_scene == null or current_scene.scene_file_path != Scenes.MENU or Engine.time_scale != 1.0:
		return fail("Return to menu or speed reset failed")
	return true


## A present sighting follows the group. A past sighting opens its island.
func exercise_wildlife_sightings(hud: Hud) -> bool:
	if not await press("WILDLIFE"):
		return false
	var island := hud.map.island_of(hud.sim.ferries[0].here().town)
	var wildlife := hud.wildlife
	var visit := wildlife.start_visit(wildlife.find_species("orca"), island)
	var group := visit.title()
	if not await press("• " + group, true) or hud.rig.follow != visit.marker:
		return fail("Choosing a live sighting should follow its group")
	visit.phase = Wildlife.Phase.GONE
	if not await press("WILDLIFE") or not await press("WILDLIFE"):
		return false
	if not await press(group, true) or hud.selected_island != island or hud.rig.follow != null:
		return fail("Choosing a past sighting should focus its island")
	hud.clear_selection()
	return true


func sandbox_save_enabled(hud: Hud) -> bool:
	if not await press("MENU"):
		return false
	var menu := game_menu(hud)
	var disabled := menu.is_item_disabled(menu.get_item_index(0))
	menu.hide()
	await process_frame
	return not disabled or fail("The procedural Sandbox should offer Save game")


## Physical shortcuts survive layout changes. A held key and its release apply the command only once.
func exercise_shortcuts(hud: Hud) -> bool:
	var weather := hud.sim.weather
	var expected := weather.next_kind()
	var event := InputEventKey.new()
	event.physical_keycode = KEY_V
	event.keycode = KEY_B
	event.pressed = true
	root.push_input(event)
	event.echo = true
	root.push_input(event)
	event.echo = false
	event.pressed = false
	root.push_input(event)
	if not weather.pinned or weather.kind != expected:
		return fail("The physical V shortcut should advance the weather exactly once")
	event.shift_pressed = true
	event.pressed = true
	root.push_input(event)
	event.pressed = false
	root.push_input(event)
	if weather.pinned or weather.kind != expected:
		return fail("Shift+V should resume the weather without advancing it")

	var action := InputEventAction.new()
	action.action = &"hud_speed_fast"
	action.pressed = true
	root.push_input(action)
	action.pressed = false
	root.push_input(action)
	if Engine.time_scale != 8.0:
		return fail("A named speed action must work independently of its physical key")
	key(KEY_5)
	if Engine.time_scale != 4.0:
		return fail("The physical 5 shortcut should select 4x")
	key(KEY_1)
	if Engine.time_scale != 1.0:
		return fail("The physical 1 shortcut should restore normal speed")
	return true


func exercise_map_controls(hud: Hud) -> bool:
	if not await exercise_wildlife_sightings(hud):
		return false
	var target := ui_control(hud, "MinimapMap")
	if not click_control(target, target.size * Vector2(0.75, 0.25), "Minimap"):
		return false
	var half_size := float(hud.map.half_size)
	var expected := Vector3(half_size * 0.5, 0, -half_size * 0.5)
	if hud.rig.follow != null or not hud.rig.target_pos.is_equal_approx(expected):
		return fail("Minimap did not center the camera on the chosen location")
	if not await press("MAP") or not hud.rig.target_pos.is_zero_approx():
		return fail("Map overview did not recenter the camera")
	return true

func frames(count: int) -> void:
	for i in count:
		await process_frame


func any_town_label(hud: Hud) -> bool:
	for label: Control in ui_control(hud, "TownLabels").get_children():
		if label.visible:
			return true
	return false


## Presses on a control and moves the pointer `by` before letting go.
func drag_control(control: Control, local_point: Vector2, by: Vector2) -> void:
	var from := control.get_global_transform_with_canvas() * local_point
	var event := InputEventMouseButton.new()
	event.position = from
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	root.push_input(event, true)
	for step in 8:
		var move := InputEventMouseMotion.new()
		move.position = from + by * (step + 1) / 8.0
		move.relative = by / 8.0
		move.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(move, true)
	event = InputEventMouseButton.new()
	event.position = from + by
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = false
	root.push_input(event, true)


## Map layers from Settings, and the weather widget: the WEATHER sidebar button,
## its pin, weather visibility, room beside the inspector, and a drag that neither
## taps nor pans.
func exercise_layer_controls(hud: Hud, boat: Ferry) -> bool:
	await frames(2)
	var controls := hud.map_controls
	var widget := controls.widget
	var art := widget.size * Vector2(0.5, 0.35)
	var clouds: CloudLayer = current_scene.clouds
	var minutes := hud.sim.minutes
	# Layer flags are set in memory only, so the test never rewrites the player's file.
	var cfg := GameSettings._cfg
	for key: String in ["show_routes", "show_names", "show_areas"]:
		cfg.set_value("display", key, true)
	hud.rig.target_dist = 2000.0
	hud.rig.distance = 2000.0
	await frames(2)
	if not hud.route_overlay.visible or not any_town_label(hud):
		return fail("Routes and town names should start visible from the overview")
	cfg.set_value("display", "show_names", false)
	await frames(2)
	if any_town_label(hud) or not hud.route_overlay.visible:
		return fail("Names off should hide town names and leave routes")
	cfg.set_value("display", "show_routes", false)
	for distance: float in [2000.0, 120.0]:
		hud.rig.target_dist = distance
		hud.rig.distance = distance
		await frames(2)
		if hud.route_overlay.visible:
			return fail("Hidden routes came back at camera distance %d" % distance)
	hud.rig.target_dist = 2000.0
	hud.rig.distance = 2000.0
	cfg.set_value("display", "show_routes", true)
	cfg.set_value("display", "show_names", true)
	await frames(2)
	if not hud.route_overlay.visible or not any_town_label(hud):
		return fail("Turning layers back on did not restore them")

	# The sidebar opens and collapses the widget; unpinned, a map click tucks it away.
	controls.pinned = false
	controls.visible = false
	if not await press("WEATHER") or not controls.visible:
		return fail("WEATHER did not open the weather widget")
	if not await press("WEATHER") or controls.visible:
		return fail("WEATHER did not collapse the weather widget")
	if not await press("WEATHER"):
		return false
	hud.rig.ground_clicked.emit(Vector2(-1000, -1000))
	if controls.visible:
		return fail("An unpinned weather widget stayed open after a map click")
	controls.visible = true
	controls.pinned = true
	hud.rig.ground_clicked.emit(Vector2(-1000, -1000))
	if not controls.visible:
		return fail("A pinned weather widget closed on a map click")
	await frames(2)

	if not click_control(widget, art, "Weather widget"):
		return false
	if controls.weather_shown or clouds.shown or clouds.visible:
		return fail("Tapping the weather widget left map weather showing")
	await frames(3)
	if hud.sim.minutes <= minutes:
		return fail("Hiding map weather stopped the clock")

	hud.select_ferry(boat)
	await frames(3)
	if controls.get_rect().intersects(ui_control(hud, "FerryInspector").get_rect()):
		return fail("Map controls overlap the open inspector")
	if ui_control(hud, "FerryInspector").get_rect().intersects(
		ui_control(hud, "Minimap").get_rect()
	):
		return fail(
			(
				"The ferry inspector overlaps the minimap at %s"
				% ui_control(hud, "FerryInspector").get_rect()
			)
		)
	if not click_control(widget, art, "Weather widget beside the inspector"):
		return false
	if not controls.weather_shown or not clouds.shown:
		return fail("Weather did not come back with the inspector open")
	hud.clear_selection()
	await frames(2)

	var camera_target := hud.rig.target_pos
	var resting := controls.position
	drag_control(widget, art, Vector2(-180, -60))
	await frames(2)
	if controls.position != resting or not controls.weather_shown:
		return fail("Weather moved or toggled during a normal-play drag")
	game_menu(hud).id_pressed.emit(3)
	await frames(2)
	var canvas := root.get_visible_rect().size
	var editor := ui_control(hud, "LayoutEditor") as HudLayoutEditor
	if ui_control(editor, "LayoutToolbar").get_rect().intersects(
		ui_control(hud, "CompanyStats").get_rect()
	):
		return fail("Layout controls obscure the default clock and speed slider")
	var from := controls.position + art
	drag_control(editor, from, Vector2(-canvas.x, 0))
	await frames(2)
	if not is_zero_approx(controls.position.x):
		return fail("Weather did not reach the left safe edge in layout mode")
	from = controls.position + art
	drag_control(editor, from, Vector2(canvas.x, 0))
	await frames(2)
	if not is_equal_approx(controls.get_rect().end.x, canvas.x):
		return fail("Weather did not reach the right safe edge in layout mode")
	if not await press("Done editing layout") or editor.visible:
		return fail("Done did not exit layout editing")
	var saved := ConfigFile.new()
	if (
		saved.load(GameSettings._path) != OK
		or saved.get_value("display", "hud_positions", {}) != editor.positions
	):
		return fail("Panel positions did not persist")
	if not hud.rig.target_pos.is_equal_approx(camera_target):
		return fail("Arranging the HUD panned the camera")
	# Reload the settings as a new session does, then restore the automatic layout.
	GameSettings._cfg = null
	if GameSettings.hud_positions() != editor.positions:
		return fail("Saved layout did not reload from disk")
	game_menu(hud).id_pressed.emit(3)
	await frames(2)
	var minimap := ui_control(hud, "Minimap")
	var original_minimap := minimap.position
	drag_control(editor, minimap.get_rect().get_center(), Vector2(-100, -70))
	await frames(2)
	if minimap.position.is_equal_approx(original_minimap):
		return fail("Minimap did not move in edit mode")
	if not await press("Reset layout"):
		return false
	await frames(2)
	if (
		not controls.position.is_equal_approx(resting)
		or not minimap.position.is_equal_approx(original_minimap)
	):
		return fail("Reset did not restore the weather card and minimap")
	if not await press("Done editing layout"):
		return false
	GameSettings._cfg = null
	if not GameSettings.hud_positions().is_empty():
		return fail("Reset layout did not persist")
	return true


func touch(index: int, point: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = point
	event.pressed = pressed
	root.push_input(event, true)


func drag(index: int, start: Vector2, end: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = end
	event.relative = end - start
	root.push_input(event, true)


func exercise_touch_camera(rig: CameraRig) -> bool:
	var center := root.get_visible_rect().size * 0.5
	var left := center - Vector2(60, 0)
	var right := center + Vector2(60, 0)
	var spread := right + Vector2(90, 0)
	var distance := rig.target_dist
	touch(0, left, true)
	touch(1, right, true)
	drag(1, right, spread)
	if rig.target_dist >= distance:
		return fail("Spreading fingers did not zoom in")
	drag(1, spread, right)
	if not is_equal_approx(rig.target_dist, distance):
		return fail("Pinching back did not restore the zoom")
	touch(2, center, true)
	var pitch := rig.target_pitch
	var shifted := center + Vector2(0, -30)
	drag(2, center, shifted)
	touch(2, shifted, false)
	touch(1, right, false)
	touch(0, left, false)
	if rig.target_pitch >= pitch:
		return fail("Three-finger drag did not tilt toward the horizon")
	return true


func exercise_speed_slider(hud: Hud) -> bool:
	const LABELS := ["Paused", "Real time", "1x", "4x", "8x", "16x", "32x"]
	const RATES := [0.0, 1.0 / 30.0, 1.0, 4.0, 8.0, 16.0, 32.0]
	const WAVE_RATES := [0.0, 1.0, 1.0, 1.0, 2.0, 3.0, 3.0]
	const ROAD_RATES := [0.0, 1.0 / Units.SPEED_UP, 1.0, 4.0, 8.0, 16.0, 32.0]
	var slider := speed_slider(hud)
	var middle := slider.get_global_transform_with_canvas() * (slider.size * 0.5)
	var point := root.get_final_transform() * middle
	for pressed: bool in [true, false]:
		var tap := InputEventScreenTouch.new()
		tap.index = 0
		tap.position = point
		tap.pressed = pressed
		Input.parse_input_event(tap)
		Input.flush_buffered_events()
		await process_frame
	if Engine.time_scale != 4.0 or ui_label(hud, "GameSpeedLabel").text != "4x":
		return fail("Tapping the middle speed stop should select 4x")
	for stop in LABELS.size():
		if not await click_speed_stop(stop):
			return false
		if (
			ui_label(hud, "GameSpeedLabel").text != LABELS[stop]
			or not is_equal_approx(Engine.time_scale, RATES[stop])
		):
			return fail("Wrong speed at slider stop %d" % stop)
		if not check_motion_rates(current_scene, WAVE_RATES[stop], ROAD_RATES[stop]):
			return false
		if stop == 1 and not await exercise_real_time(hud):
			return false
	return exercise_speed_drag(hud)


func check_motion_rates(session: WorldSession, wave_rate: float, road_rate: float) -> bool:
	var delta := 0.1 * Engine.time_scale
	var phase := session._wave_time
	session._advance_waves(delta)
	if not is_equal_approx(session._wave_time - phase, 0.1 * wave_rate):
		return fail("Wrong wave playback at time scale %s" % Engine.time_scale)
	if not is_equal_approx(session.water_mat.get_shader_parameter("wave_time"), session._wave_time):
		return fail("The water material did not receive the current wave time")
	var car := Vehicle.new()
	session.add_child(car)
	car.position = Vector3(0, 1000, 0)
	car.drive(PackedVector3Array([car.position + Vector3.FORWARD * 200]))
	car.advance_service(delta)
	var distance := -car.position.z
	var expected := car.speed * 0.1 * road_rate
	car.free()
	return (
		is_equal_approx(distance, expected)
		or fail("Wrong road speed at time scale %s" % Engine.time_scale)
	)


func exercise_real_time(hud: Hud) -> bool:
	var clock_before := hud.sim.clock_text()
	var before := hud.sim.abs_minutes()
	hud.sim.advance_service(60.0 * Engine.time_scale)
	if not is_equal_approx(hud.sim.abs_minutes() - before, 1.0):
		return fail("A real minute should advance the clock by one game minute")
	for frame in 16:
		await process_frame
		if ui_label(hud, "CompanyClock").text == hud.sim.clock_text():
			break
	if (
		ui_label(hud, "CompanyClock").text != hud.sim.clock_text()
		or hud.sim.clock_text() == clock_before
	):
		return fail("The HUD clock should display the next minute at Real time")
	key(KEY_SPACE)
	if speed_slider(hud).value != 0 or Engine.time_scale != 0:
		return fail("Space should pause from Real time")
	key(KEY_SPACE)
	if speed_slider(hud).value != 1 or ui_label(hud, "GameSpeedLabel").text != "Real time":
		return fail("Space should restore Real time")
	return true


func exercise_speed_drag(hud: Hud) -> bool:
	# Drag the grabber from the right edge while holding the mouse button.
	var slider := speed_slider(hud)
	var transform := slider.get_global_transform_with_canvas()
	var start := transform * Vector2(slider.size.x - 1, slider.size.y * 0.5)
	var end := transform * Vector2(1, slider.size.y * 0.5)
	var button := InputEventMouseButton.new()
	button.position = start
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = true
	root.push_input(button, true)
	var drag := InputEventMouseMotion.new()
	drag.position = end
	drag.relative = end - start
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(drag, true)
	if Engine.time_scale != 0.0 or ui_label(hud, "GameSpeedLabel").text != "Paused":
		return fail("Dragging to the first stop should pause before releasing the slider")
	button.position = end
	button.pressed = false
	root.push_input(button, true)
	key(KEY_1)
	if (
		slider.has_focus()
		or slider.value != 2
		or ui_label(hud, "GameSpeedLabel").text != "1x"
		or Engine.time_scale != 1.0
	):
		return fail("The normal-speed shortcut should still work after a slider drag")
	return true
