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
	check_shorter_connection()
	finish()


func expect(town: MapData.Town, expected: Array, scenario: String) -> void:
	check(TownStreetSurface.stages(town) == PackedInt32Array(expected), scenario)


func check_shorter_connection() -> void:
	var town := MapData.Town.new()
	var plan := StreetPlan.new()
	town.street_plan = plan
	plan.nodes = PackedVector3Array(
		[
			Vector3.ZERO,
			Vector3.RIGHT * 20,
			Vector3.RIGHT * 40,
			Vector3.RIGHT * 60,
			Vector3.BACK * 30
		]
	)
	town.road_main_a.append(plan.nodes[0])
	for ends in [Vector2i(0, 2), Vector2i(0, 1), Vector2i(1, 2), Vector2i(2, 3), Vector2i(0, 4)]:
		var pts := PackedVector3Array([plan.nodes[ends.x], plan.nodes[ends.y]])
		if plan.edges.is_empty():
			pts.insert(1, Vector3(20, 0, -40))
		plan.edges.append({a = ends.x, b = ends.y, pts = pts, zone = StreetPlan.Zone.OUTER})
	town.street_built[3] = 1
	town.street_lots[3] = 2
	expect(town, [1, -1, -1, 1, -1], "Existing one-hop connector stays visible")
	var routes := plan.drives_from_square(10, town.street_built)
	check(
		routes.size() == 1 and routes[0].has(plan.nodes[1]),
		"Traffic uses the shorter two-edge connection"
	)
	town.trial_uphill_queue = true
	expect(town, [1, 1, 1, 1, -1], "Show the uphill route without exposing the empty spur")
	town.trial_uphill_queue = false
	expect(town, [1, -1, -1, 1, -1], "Pilot does not change ordinary development")
	var shown := TownStreetSurface.stages(town, true)
	check(
		shown == PackedInt32Array([1, 1, 1, 1, -1]),
		"Expose both driven links, leave empty spur hidden"
	)
	check(
		town.street_built == {3: 1} and plan.drives_from_square(10, town.street_built) == routes,
		"No changes to lots or traffic"
	)
	town.street_built.clear()
	check(
		TownStreetSurface.stages(town, true) == PackedInt32Array([-1, -1, -1, -1, -1]),
		"Empty town stays hidden"
	)

	# A store can have a direct entrance on an edge outside the shortest path tree.
	plan.edges.append(
		{
			a = 2,
			b = -1,
			pts = PackedVector3Array([plan.nodes[2], Vector3(40, 0, 25)]),
			zone = StreetPlan.Zone.OUTER
		}
	)
	var store := MapData.TownLot.new()
	store.kind = MapData.TownLot.Kind.BIG_BOX
	store.street = 5
	store.store_drive = plan.path_to_node(2)
	store.store_drive.append(Vector3(40, 0, 22))
	town.growth_lots.append(store)
	town.street_built[5] = 1
	check(TownStreetSurface.stages(town, true)[1] == -1, "Unfinished store does not reveal a drive")
	town.complete_lot(store)
	town.street_built[1] = 1
	town.street_lots[1] = 10
	check(
		TownStreetSurface.stages(town, true) == PackedInt32Array([2, 0, 2, -1, -1, 2]),
		"Store keeps the dirt road and reveals only the missing connection"
	)
