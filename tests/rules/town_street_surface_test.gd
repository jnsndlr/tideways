extends "res://tests/rule_test_case.gd"


func _initialize() -> void:
	var town := MapData.Town.new()
	check(TownStreetSurface.stages(town).is_empty(), "Town without a street plan")
	town.street_plan = StreetPlan.new()
	var plan := town.street_plan
	check(TownStreetSurface.stages(town).is_empty(), "Empty plan")
	for i in 6:
		plan.nodes.append(Vector3(i, 0, 0))
	# Square at node 3. Edge 0 is a dead end; edges 1 and 2 lead back to the square.
	(
		plan
		. edges
		. assign(
			[
				{a = 1, b = 0, zone = StreetPlan.Zone.OUTER},
				{a = 2, b = 1, zone = StreetPlan.Zone.OUTER},
				{a = 3, b = 2, zone = StreetPlan.Zone.CORE},
				{a = 4, b = 5, zone = StreetPlan.Zone.MAIN},
			]
		)
	)
	town.road_main_a.append(plan.nodes[3])
	town.street_lots = {0: 10, 1: 10, 2: 10, 3: 10}
	town.street_built = {3: 10}
	town.street_pinned = {3: true}
	expect(town, [-1, -1, -1, -1], "Disconnected pinned road stays hidden")
	town.street_built[0] = 3
	expect(town, [0, 0, 0, -1], "A dirt street reveals the route back to the square")
	town.street_built[0] = 4
	expect(town, [1, 1, 1, -1], "Gravel begins at four lots in ten")
	town.street_built[0] = 7
	expect(town, [1, 1, 1, -1], "Seven lots in ten stays gravel")
	town.street_built[0] = 8
	expect(town, [2, 2, 2, -1], "Paving reaches the square at eight lots in ten")
	town.street_built.erase(0)
	town.street_built[2] = 1
	expect(town, [-1, -1, 1, -1], "A core street gets its head start once developed")
	town.street_built[2] = 5
	expect(town, [-1, -1, 2, -1], "A half-built core street is paved")
	town.street_built.clear()
	town.street_pinned[1] = true
	expect(town, [-1, 2, 2, -1], "A pin paves its approach, leaving its empty dead end hidden")
	finish()


func expect(town: MapData.Town, expected: Array, scenario: String) -> void:
	check(TownStreetSurface.stages(town) == PackedInt32Array(expected), scenario)
