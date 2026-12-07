extends SceneTree
## Common setup for rendered capture tools. Headless --smoke executes the same
## frame sequence and camera work, skipping only the framebuffer readback.

signal capture_frame

var _output_dir := "user://"
var _failed := false
var _smoke := false
var _captures := 0


func _prepare_output(default_dir: String) -> void:
	var options := Scenes.launch_options.values
	_output_dir = options.get("out", default_dir)
	_smoke = DisplayServer.get_name() == "headless" and options.has("smoke")
	if not _smoke and DirAccess.make_dir_recursive_absolute(_output_dir) != OK:
		fail_capture("Could not create capture output directory: " + _output_dir)


## Both scene entry scripts use their normal --scenario or --seed arguments.
func open_region(scene_path: String, default_dir := "user://") -> WorldSession:
	_prepare_output(default_dir)
	var world := (load(scene_path) as PackedScene).instantiate() as WorldSession
	root.add_child(world)
	return world


func light_stage(background: Color, ambient: Color, sun_rotation: Vector3) -> void:
	_prepare_output("user://")
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = background
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = ambient
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = sun_rotation
	sun.shadow_enabled = true
	root.add_child(sun)


func place_camera(camera: Camera3D, eye: Vector3, target: Vector3) -> void:
	camera.look_at_from_position(eye, target)
	camera.make_current()


func _process(_delta: float) -> bool:
	capture_frame.emit()
	return false


func wait_frames(count: int) -> void:
	for i in count:
		await capture_frame


func save_frame(filename: String) -> void:
	var path := _output_dir.path_join(filename)
	if not _smoke:
		if DisplayServer.get_name() == "headless":
			fail_capture("Capturing images requires a window. Use --smoke for a headless check.")
			return
		var image := root.get_texture().get_image()
		if image == null or image.save_png(path) != OK:
			fail_capture("Could not write capture: " + path)
			return
		print("Saved " + path)
	_captures += 1


func finish_capture() -> void:
	if _captures == 0:
		fail_capture("Capture sequence finished without taking a frame.")
	elif not _failed:
		print("Finished %d capture frames" % _captures)
		print("TEST PASSED")
		quit()


func fail_capture(message: String) -> void:
	_failed = true
	push_error(message)
	quit(1)
