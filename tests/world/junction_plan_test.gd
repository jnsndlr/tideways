extends "res://tests/rule_test_case.gd"
const Plan = preload("res://scripts/map/terminal_junction.gd")


func _initialize() -> void:
	var raw := StreetPlan.new()
	raw.nodes = PackedVector3Array(
		[Vector3.ZERO, Vector3(1, 0, 1), Vector3(48, 2, 3), Vector3(-13, 0, 0)]
	)
	for pair: Vector2i in [Vector2i(0, 2), Vector2i(1, 2), Vector2i(0, 3), Vector2i(0, 1)]:
		raw.edges.append(
			{
				"a": pair.x,
				"b": pair.y,
				"pts": PackedVector3Array([raw.nodes[pair.x], raw.nodes[pair.y]])
			}
		)
	raw.edges.append(
		{"a": 0, "b": -1, "pts": PackedVector3Array([Vector3.ZERO, Vector3(3, 0, -45)])}
	)
	var junction := Plan.new()
	var joined := StreetJunctionPlan.joined(raw, Vector3.ZERO)
	junction.build(raw, joined, Vector3.ZERO, Vector3.BACK * 26, Vector3.BACK)
	check(
		junction.street_for_edge.get(1) == 0 and not junction.street_for_edge.has(3),
		"Duplicate maps to original and internal link is excluded"
	)
	check(junction.movements.size() == 8, "Skewed road and dead end each have four movements")
	check(raw.edges[1].pts.size() == 2, "Raw street is intact")
	check(junction.short_arms == [2], "Short side street cannot fit a full transition")
	var gen := MapGenerator.new()
	seed(123)
	var region := gen.generate(123)
	var found := false
	var compact := false
	for town in region.towns:
		if town.name not in ["Northpoint", "Bramble Bay"]:
			continue
		var square := town.road_main_a[-1]
		var entrance := town.road_main_a[0]
		junction.build(
			town.street_plan, StreetJunctionPlan.for_town(town), square, entrance, town.dock_dir
		)
		if town.name == "Bramble Bay":
			compact = true
			check(
				not junction.short_arms.is_empty() and junction.movements.is_empty(),
				"Short apron needs a compact design"
			)
			continue
		found = true
		check(
			junction.movements.size() == 12 and junction.street_for_edge.get(9) == 49,
			"Three paved arms, with duplicate street mapped"
		)
		var signatures := {}
		for m in junction.movements:
			var line: PackedVector3Array = m.line
			var exit: bool = m.booth == Plan.EXIT
			var v: float = 2.85 if exit else [-14.85, -8.85, -2.85][m.booth]
			check(
				line[0 if exit else -1].is_equal_approx(entrance + town.lateral() * v),
				"Exact lane endpoint"
			)
			check(
				simple(line) and simple(m.left) and simple(m.right),
				"No crossing %s/%s" % [m.street, m.booth]
			)
			signatures[Vector2i(m.street, m.booth)] = true
		check(signatures.size() == 12, "Each street and booth pair appears once")
		check(junction.movements[1].conflicts(junction.movements[2]), "Shared entry conflicts")
	check(found and compact, "Both reference towns generated")
	finish()


func simple(line: PackedVector3Array) -> bool:
	for i in range(1, line.size()):
		var a := Vector2(line[i - 1].x, line[i - 1].z)
		var b := Vector2(line[i].x, line[i].z)
		if (
			a.distance_to(b) < 0.001
			or (
				absf(line[i].y - line[i - 1].y)
				> MapGenerator.ROAD_GRADE_STEEP * a.distance_to(b) + 0.001
			)
		):
			return false
		for j in range(i + 2, line.size()):
			var c := Vector2(line[j - 1].x, line[j - 1].z)
			var d := Vector2(line[j].x, line[j].z)
			if Geometry2D.segment_intersects_segment(a, b, c, d) != null:
				return false
	return true
