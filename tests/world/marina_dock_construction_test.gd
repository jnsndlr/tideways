extends "res://tests/rule_test_case.gd"
## Seed 123 exercises both occupied branches and a visitor-only dock in shallow water.


func _initialize() -> void:
	var generator := MapGenerator.new()
	var region := generator.generate(123)
	var checked := 0
	for marina in region.marinas:
		var town := region.islands[marina.island].name
		if town not in ["Tern Island", "Northpoint"]:
			continue
		checked += 1
		var parent := Node3D.new()
		var lights := GlowBuilder.new()
		var generated := var_to_bytes(marina.slips)
		var docks := MarinaDockConstruction.build(region, generator.terrain, marina, parent, lights)
		check(parent.find_child("DockDecks", true, false) != null, town + " keeps visitor decks")
		check(parent.find_child("DockCleats", true, false) != null, town + " keeps mooring cleats")
		check(
			var_to_bytes(marina.slips) == generated, town + " scenery preserves all berth records"
		)
		if town == "Tern Island":
			check(marina.slips.size() == 57, "Tern Island has 57 resident slips")
			if marina.slips.size() == 57:
				check_slip(marina.slips.front(), "picnic_launch", Vector2(485.195, -928.108))
				check_slip(marina.slips.back(), "alloy_pilothouse", Vector2(731.994, -907.835))
			check(
				docks.stairs != null and docks.furniture != null,
				"Busy docks have stairs and furniture"
			)
			check(docks.water_dock != null, "Tern Island keeps its seaplane mooring")
			check(not lights.is_empty(), "Busy branches contribute their night lights")
			check_different_furniture(region, generator.terrain, marina, generated, parent)
		else:
			check(marina.slips.is_empty(), "Northpoint's shallow head has no resident branches")
			check(
				docks.stairs == null and docks.furniture == null,
				"No branch furniture or cliff stair"
			)
			check(docks.water_dock == null, "No seaplane mooring in shallow water")
			check(lights.is_empty(), "No lights from absent branches")
		parent.free()
	check(checked == 2, "Both reference marinas were built")
	finish()


func check_slip(slip: Dictionary, model: String, position: Vector2) -> void:
	check(slip.model == model, "Expected resident " + model)
	check(position.distance_to(slip.at) < 0.1, "Expected berth position for " + model)


## A different furniture roll changes the dock mesh without disturbing any resident vessel.
func check_different_furniture(
	region: MapData,
	terrain: Terrain,
	marina: MapData.Marina,
	generated: PackedByteArray,
	original: Node3D
) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 97531
	for branch in marina.dock_plan.branches:
		branch.furniture_state = rng.state
		rng.randi()
	var redecorated := Node3D.new()
	MarinaDockConstruction.build(region, terrain, marina, redecorated, GlowBuilder.new())
	check(
		deck_vertices(original) != deck_vertices(redecorated),
		"Furniture seed changes the dock mesh"
	)
	check(var_to_bytes(marina.slips) == generated, "Redecorating leaves resident vessels unchanged")
	redecorated.free()


func deck_vertices(parent: Node3D) -> int:
	var decks := parent.find_child("DockDecks", true, false) as MeshInstance3D
	var count := 0
	if decks:
		for surface in decks.mesh.get_surface_count():
			count += (decks.mesh as ArrayMesh).surface_get_array_len(surface)
	return count
