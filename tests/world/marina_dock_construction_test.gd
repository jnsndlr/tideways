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
		var docks := MarinaDockConstruction.build(region, generator.terrain, marina, parent, lights)
		check(parent.find_child("DockDecks", true, false) != null, town + " keeps visitor decks")
		check(parent.find_child("DockCleats", true, false) != null, town + " keeps mooring cleats")
		if town == "Tern Island":
			check(docks.slips.size() == 57, "Tern Island has 57 resident slips")
			if docks.slips.size() == 57:
				check_slip(docks.slips.front(), "picnic_launch", Vector2(485.195, -928.108))
				check_slip(docks.slips.back(), "alloy_pilothouse", Vector2(731.994, -907.835))
			check(
				docks.stairs != null and docks.furniture != null,
				"Busy docks have stairs and furniture"
			)
			check(docks.water_dock != null, "Tern Island keeps its seaplane mooring")
			check(not lights.is_empty(), "Busy branches contribute their night lights")
		else:
			check(docks.slips.is_empty(), "Northpoint's shallow head has no resident branches")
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
	check(slip.model.get_file().get_basename() == model, "Expected resident " + model)
	check(position.distance_to(slip.at) < 0.1, "Expected berth position for " + model)
