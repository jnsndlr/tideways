extends "res://tests/rule_test_case.gd"
const Turns = preload("res://tools/road_turn_audit.gd")


func _initialize() -> void:
	var path := PackedVector3Array(
		[
			Vector3.ZERO,
			Vector3(10, 0, 0),
			Vector3(11, 0, 1),
			Vector3(10, 0, 2),
			Vector3(-10, 0, 2),
			Vector3(-10, 0, 2),
			Vector3(0, 0, 4)
		]
	)
	var sites := Turns.reversals(path)
	check(sites.size() == 2, "Find the rounded reversal and the later sharp turn")
	if sites.size() == 2:
		check(sites[0] == 2 and sites[1] == 4, "Report one apex per turn in route order")
	path.reverse()
	check(Turns.reversals(path).size() == 2, "Both directions")
	var corner := PackedVector3Array([Vector3.ZERO, Vector3(12, 5, 0), Vector3(12, 0, 12)])
	check(Turns.reversals(corner).is_empty(), "An ordinary graded right angle")
	corner.append(Vector3(0, 0, 12))
	check(Turns.reversals(corner).is_empty(), "Separated corners have room to straighten")
	check(
		Turns.reversals(PackedVector3Array([Vector3.ZERO, Vector3.UP])).is_empty(),
		"No horizontal travel"
	)
	finish()
