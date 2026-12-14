extends SceneTree
## Inventory of regular and compact entrances. A complete set of movements
## still needs vehicle sweeps and rendered checks before rollout.
const Plan = preload("res://scripts/map/terminal_junction.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var sites := 0
	var exceptions := 0
	for label in [
		"123",
		"opening",
		"full-network",
		"lane_sharing",
		"shared_slip",
		"slip_move",
		"tie_up_pier",
		"two_boats",
		"mission_sandbox",
		"mission_trial",
		"7",
		"42",
		"32395",
		"4242",
		"777",
		"121"
	]:
		var generator := MapGenerator.new()
		var region := _region(label, generator)
		await TownOpening.prepare_without_scenery(region, generator.terrain)
		for town in region.dock_towns():
			var plan := Plan.new()
			sites += 1
			if town.road_main_a.size() > 1:
				plan.build_for_town(town)
				if plan.square_only:
					print("Square only ", label, " ", town.name)
			if plan.movements.is_empty() or not plan.short_arms.is_empty():
				exceptions += 1
				print(
					label,
					" ",
					town.name,
					" width ",
					town.lot_half_width * 2,
					" depth ",
					plan.depth,
					" short arms ",
					plan.short_arms
				)
		await process_frame
	print("Dock sites ", sites, " compact or incomplete ", exceptions)
	quit(1 if exceptions > 0 or sites == 0 else 0)


func _region(label: String, generator: MapGenerator) -> MapData:
	if label.is_valid_int():
		seed(int(label))
		return generator.generate(int(label))
	var plan: RegionPlan
	if label != "full-network":
		plan = Scenario.load_file("res://maps/%s.json" % label).region_plan()
	generator.route_cache_path = "res://maps/routes/main_story-%s.json" % label
	generator.town_lots_cache_path = "user://plaza-audit-%s.bin" % label
	return generator.generate_from(MapLayout.load_file(MapLayout.MAIN_STORY), plan)
