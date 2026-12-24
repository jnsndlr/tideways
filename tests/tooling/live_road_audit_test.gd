extends "res://tests/rule_test_case.gd"
const Probe = preload("res://tools/road_grade_probe.gd")
const Audit = preload("res://tools/live_road_audit.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check_pair_probe()
	_check_approaches()
	_check_layers()
	_check_ground()
	var port := Terminal.new()
	port.town = MapData.Town.new()
	port.transform = port.town.terminal_xform()
	root.add_child(port)
	var lane := TerminalLane.new(-8.7)
	var start := port.lot_point(-8.7, Layout.LOT_BACK - 40)
	var end := port.lot_point(-8.7, Layout.LOT_BACK)
	var route := PackedVector3Array([start, end])
	var longer := PackedVector3Array([start + Vector3.BACK * 30, start, end])
	var other := PackedVector3Array([start, start + Vector3.RIGHT * 15, end])
	port.admissions.paths.assign([longer, route, other, route])
	var car := VehicleFactory.from_parts(false, "sedan_compact", 0)
	root.add_child(car)
	var line := route.duplicate()
	line.append(port.lot_point(-8.7, Layout.LOT_BACK + 2.4))
	line.append(port.lot_point(lane.v, Layout.LOT_BACK + 4.8))
	port.depart_for_lot(car, lane, line)
	var original := car.path.duplicate()
	check(
		Audit.matches(car, port, lane) == [1, 3],
		"Keep duplicate routes, reject shared start or suffix alone"
	)
	check(car.path == original and route.size() == 2, "Leave the live path and stored drive intact")
	car.advance_service(.1)
	check(Audit.matches(car, port, lane).is_empty(), "A late observation cannot identify the start")
	car.free()
	port.free()
	finish()


func _check_pair_probe() -> void:
	var site := "-1713,15,37"
	var args := PackedStringArray(["--seed=123", "--terminal-pair", "--street-grades"])
	check(Probe.valid_pair_probe(args, site), "Northpoint inbound crossing")
	check(not Probe.valid_pair_probe(args, "-1754,16,1529"), "Reject another crossing")
	for flag in args:
		var missing := args.duplicate()
		missing.remove_at(args.find(flag))
		check(not Probe.valid_pair_probe(missing, site), "Require " + flag)
	for flag in ["--opening", "--northpoint-plaza", "--controlled"]:
		var conflict := args.duplicate()
		conflict.append(flag)
		check(not Probe.valid_pair_probe(conflict, site), "Reject " + flag)


func _check_layers() -> void:
	var layers := Probe.Layers.new()
	var road := PackedVector3Array([Vector3.ZERO, Vector3(4, 2, 0), Vector3(0, 0, 4)])
	var sample := Vector3(1, 9, 1)
	layers.add(road)
	layers.add(road)
	check(layers.sample(sample, .54) == .5, "Interpolate the sloping road")
	check(layers.layered == 0 and layers.buried == 0, "Ignore seams and small height noise")
	layers.add(Transform3D.IDENTITY.translated(Vector3.UP * 2) * road)
	check(layers.sample(sample, 3) == 2.5, "Use the upper road for tyre clearance")
	check(layers.layered == 1 and layers.spread == 2, "Measure both layers")
	check(layers.buried == 1 and layers.cover == .5, "Report terrain above the higher road")
	layers.reset_counts()
	check(not is_finite(layers.sample(Vector3(7, 1, 7), 3)), "Missing triangles remain gaps")
	check(layers.layered == 0 and layers.buried == 0, "Independent direction counts")
	check(layers.sample(sample, 1) == 2.5 and layers.buried == 0, "Keep roads across resets")


func _check_ground() -> void:
	var ground := preload("res://scripts/world/road_surface.gd").new()
	var tile := MeshInstance3D.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(
		[Vector3.ZERO, Vector3(4, 2, 0), Vector3(0, 0, 4), Vector3(4, 2, 4)]
	)
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 2, 1, 1, 2, 3])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	tile.mesh = mesh
	root.add_child(tile)
	tile.position = Vector3(60, 4, 20)
	Probe.index_ground(ground, tile, Vector3.ZERO)
	check(ground.cells.is_empty(), "Skip distant terrain")
	Probe.index_ground(ground, tile, Vector3(68, 20, 20))
	check(ground.height(Vector3(61, 0, 21)) == 4.5, "Include adjacent transformed tile")
	check(ground.height(Vector3(63, 0, 23)) == 5.5, "Use second indexed face")
	check(not is_finite(ground.height(Vector3(65, 0, 23))), "Missing terrain is unknown")
	# The road builder emits triangle lists while terrain uses indexed faces.
	arrays[Mesh.ARRAY_VERTEX] = mesh.get_faces()
	arrays[Mesh.ARRAY_INDEX] = null
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	tile.name = "TicketApproaches"
	var layers := Probe.Layers.new()
	Probe.add_road(layers, tile, false)
	check(layers.top.cells.is_empty(), "Divider paint alone cannot support a tyre")
	tile.name = "Roads"
	Probe.add_road(layers, tile, false)
	check(not layers.top.cells.is_empty(), "Collect the road under the stripe")
	tile.free()


func _check_approaches() -> void:
	const Opening = preload("res://tools/opening_grade_probe.gd")
	var a := PackedVector3Array([Vector3.ZERO, Vector3.RIGHT])
	var b := PackedVector3Array([Vector3.ONE, Vector3.UP])
	var arrivals: Array[PackedVector3Array] = [a, b, a]
	check(Opening.flagged_paths(arrivals, "2,0,1") == [a, a, b], "Preserve distinct IDs and order")
	for bad in ["", "1,", "-1", "3", "0,0", "1,2x", "0,3"]:
		check(Opening.flagged_paths(arrivals, bad).is_empty(), "Reject invalid route set " + bad)
