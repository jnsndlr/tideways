extends "res://tests/rule_test_case.gd"


func _initialize() -> void:
	var rotated := Basis(Vector3(0, 2, 0), Vector3(-3, 0, 0), Vector3(0, 0, 0.5))
	var transforms: Array[Transform3D] = [
		Transform3D(rotated, Vector3(-10, 4, 2)),
		Transform3D(Basis.IDENTITY, Vector3(300, 0, 0)),
		Transform3D(Basis.from_scale(Vector3(1, 2, 1)), Vector3(10, 4, 2)),
	]
	var colors: Array[Color] = [Color.RED, Color.GREEN, Color(0.25, 0.5, 1, 0.75)]
	var selected := [2, 0]
	var first := PackedFloat32Array([1, 0, 0, 10, 0, 2, 0, 4, 0, 0, 1, 2])
	var second := PackedFloat32Array([0, -3, 0, -10, 2, 0, 0, 4, 0, 0, 0.5, 2])
	var plain := MultiMeshTile.pack_instances(transforms, [], selected)
	check(plain == first + second, "Colorless instances keep three transform rows in tile order")
	var rgba := first + PackedFloat32Array([0.25, 0.5, 1, 0.75])
	rgba.append_array(second + PackedFloat32Array([1, 0, 0, 1]))
	check(
		MultiMeshTile.pack_instances(transforms, colors, selected) == rgba,
		"Colors follow selected transforms"
	)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(2, 4, 6)
	# The selected bounds span x = -16 to 11. The farther origin is 12.5 from their center.
	check(
		is_equal_approx(MultiMeshTile.visibility_slack(mesh, selected, transforms), 12.5),
		"Tile bounds include rotation and scale and exclude unselected instances"
	)
	finish()
