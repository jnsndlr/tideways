extends "res://tests/rule_test_case.gd"
const Audit = preload("res://tools/live_road_audit.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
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
