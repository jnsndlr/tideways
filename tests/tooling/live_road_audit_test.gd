extends "res://tests/rule_test_case.gd"
const Audit = preload("res://tools/live_road_audit.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check_layers()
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


func _check_layers() -> void:
	var layers := preload("res://tools/road_grade_probe.gd").Layers.new()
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
