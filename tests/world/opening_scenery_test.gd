extends "res://tests/rule_test_case.gd"
## An authored map edit must refresh the opening's packaged scenery before release.


func _initialize() -> void:
	var layout := MapLayout.load_file(MapLayout.MAIN_STORY)
	var plan := Scenario.load_file(Scenario.OPENING).region_plan()
	var scenery := OpeningScenery.for_layout(layout, plan)
	check(scenery != null, "Regenerate the opening scenery for the current authored layout")
	if scenery:
		var base := load(TerrainBaseBake.PATH) as TerrainBaseBake
		var horizon := load(BackdropBake.PATH) as BackdropBake
		check(base and base.layout_key == scenery.layout_key, "Terrain base matches the opening")
		check(
			(
				horizon
				and horizon.layout_key == scenery.layout_key
				and horizon.terrain_key == scenery.terrain_key
			),
			"Backdrop matches the opening geography"
		)
		layout.world_seed += 1
		check(OpeningScenery.for_layout(layout, plan) == null, "Edited regions select live scenery")
	finish()
