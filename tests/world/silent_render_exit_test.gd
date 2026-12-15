extends SceneTree
## Also run with --audio-driver Dummy on Metal and check stderr with godot_result.awk.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if AudioServer.get_driver_name() != "Dummy":
		push_error("Run this test with --audio-driver Dummy")
		quit(1)
		return
	Music.set_mood(self, Music.Mood.FULL)
	await process_frame
	if root.has_node("Music"):
		push_error("Silent rendering started soundtrack playback")
		quit(1)
		return
	var ambience := Ambience.new()
	root.add_child(ambience)
	if ambience.is_processing() or ambience.get_child_count() != 0:
		push_error("Silent rendering started ambient playback")
		quit(1)
		return
	ambience.queue_free()
	for cycle in 3:
		var spray := Blows.new()
		root.add_child(spray)
		var materials: Array[WeakRef] = []
		for child: GPUParticles3D in spray.get_children():
			materials.append(weakref(child.process_material))
		spray.blow(Vector3.ZERO, Vector3(1, 3, 1), 1)
		await process_frame
		spray.queue_free()
		await process_frame
		if materials.size() != Blows.POOL * 2 or materials.any(_alive):
			push_error("Spray pool did not release both emitters per slot on cycle %d" % cycle)
			quit(1)
			return
	print("TEST PASSED")
	quit()


func _alive(ref: WeakRef) -> bool:
	return ref.get_ref() != null
