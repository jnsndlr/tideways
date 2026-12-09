extends "res://tests/rule_test_case.gd"


func _initialize() -> void:
	var terrain := Terrain.new(123, 300.0)
	terrain.h_grid.resize(terrain.e_grid.size())
	terrain.h_grid.fill(10.0)
	var plan := StreetPlan.new()
	plan.nodes = PackedVector3Array([Vector3(-100, 10, 0), Vector3(100, 10, 0)])
	plan.edges.append({"a": 0, "b": 1, "pts": plan.nodes, "zone": StreetPlan.Zone.MIDDLE})
	var result := TownLots.build(plan, terrain, plan.nodes[0])
	# The old sine sequence drifted after a few attempts on a middle street.
	# Check both sides far enough along the row to catch that feedback.
	var left: Array[int] = []
	var right: Array[int] = []
	for lot in result.lots:
		var widths := left if lot.front.y < 0.0 else right
		widths.append(roundi(lot.width * 1000.0))
	check(
		(
			left
			== [21320, 19397, 12674, 11933, 20570, 18467, 20116, 13500, 14048, 14066, 12197, 15713]
		),
		"Left frontages in millimetres"
	)
	check(
		right == [17164, 20427, 18223, 16582, 20648, 11768, 21132, 13390, 19750, 19091, 11827],
		"Right frontages in millimetres"
	)
	finish()
