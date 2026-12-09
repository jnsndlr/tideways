extends "res://tests/rule_test_case.gd"


func _initialize() -> void:
	var parent := Node3D.new()
	var scenes: Dictionary[String, PackedScene] = {}
	var path := "res://missing_navigation_aid.tscn"
	var frame := Transform3D(Basis(Vector3.UP, 1.0), Vector3(90, 2, -50))
	var base := Vector3(5, 1, 7)
	var yaw := PI / 2
	var basis := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * NavigationAidModels.BUOY_SCALE)
	var missing := NavigationAidModels.place(parent, scenes, path, frame, base, yaw, "Missing")
	check(missing == Vector3.INF and parent.get_child_count() == 0, "Missing model adds no node")
	for has_lantern: bool in [false, true]:
		var model := Node3D.new()
		var lamp := Vector3(0, 2.9, 0)
		if has_lantern:
			lamp = Vector3(1, 4, -2)
			var beacon := Node3D.new()
			beacon.name = "BeaconLight"
			beacon.position = lamp
			model.add_child(beacon)
			beacon.owner = model
		var packed := PackedScene.new()
		check(packed.pack(model) == OK, "Pack navigation model")
		model.free()
		scenes[path] = packed
		var at := NavigationAidModels.place(parent, scenes, path, frame, base, yaw, "Mark")
		var mark := parent.get_node("Mark") as Node3D
		check(mark.transform.is_equal_approx(frame * Transform3D(basis, base)), "Mark pose")
		var expected := base + basis * (lamp + Vector3.UP * 0.35)
		check(at.is_equal_approx(expected), "Lantern or fallback glow in placement frame")
		mark.free()
	parent.free()
	finish()
