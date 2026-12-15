extends SceneTree
## A session can close before Godot runs deferred calls from its startup frame.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var world := Node3D.new()
	var sun := DirectionalLight3D.new()
	var cycle := DayCycle.new()
	cycle.sun = sun
	cycle.process_mode = Node.PROCESS_MODE_DISABLED
	world.add_child(sun)
	world.add_child(cycle)
	root.add_child(world)
	var sky := world.find_child("SkySun", true, false) as DirectionalLight3D
	var valid := (
		sky != null
		and sky.is_inside_tree()
		and sky.sky_mode == DirectionalLight3D.SKY_MODE_SKY_ONLY
		and not sky.shadow_enabled
		and sun.sky_mode == DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	)
	world.free()
	if not valid or is_instance_valid(sky):
		push_error("The world must own both lighting roles even on same-frame shutdown")
		quit(1)
		return
	print("TEST PASSED")
	quit()
