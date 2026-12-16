extends "res://tests/rule_test_case.gd"

const Audit = preload("res://tools/road_audit.gd")


func _initialize() -> void:
	var plan := StreetPlan.new()
	for i in 4:
		plan.nodes.append(Vector3.RIGHT * i * 20)
	var square := plan.nodes[1]
	_add(plan, 0, 1)
	_add(plan, 0, -1)
	_add(plan, 2, -1)
	_add(plan, 3, 2)
	_add(plan, 1, 2)
	check(Audit.disconnected(plan, square).is_empty(), "Reach both ends across reversed edges")
	plan.edges[4].pts = PackedVector3Array()
	check(
		Audit.disconnected(plan, square) == [2, 3],
		"Removed join and dead ends cannot bridge streets"
	)
	check(Audit.disconnected(plan, Vector3.UP) == [0, 1, 2, 3], "Missing square leaves no root")
	finish()


func _add(plan: StreetPlan, a: int, b: int) -> void:
	var start := plan.nodes[a]
	var end := plan.nodes[b] if b >= 0 else start + Vector3.BACK * 10
	plan.edges.append({a = a, b = b, pts = PackedVector3Array([start, end])})
