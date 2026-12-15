extends SceneTree
## Compare the parts of a town that define traffic, in generation order.
## Elevation can vary below a micrometre between CPUs. Keep horizontal site identity.


class RecordingTerminal:
	extends Terminal

	func approaches() -> Array:
		return [admissions.paths, _outbound]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var output := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	if output == null:
		push_error("Cannot write town layout records")
		quit(1)
		return
	for label in ["7", "121", "123", "opening", "lane_sharing", "full-network"]:
		var generator := MapGenerator.new()
		var region := _region(label, generator)
		var world: Node3D
		if OS.get_cmdline_user_args().has("--without-scenery"):
			await TownOpening.prepare_without_scenery(region, generator.terrain)
		else:
			world = await WorldBuilder.new(region, generator.terrain).build()
		var sim := Simulation.new(VehicleFactory.create, false, false)
		for town in region.towns:
			if town.town_lots == null:
				continue
			var parcels := []
			for lot in town.town_lots.lots:
				parcels.append([lot.edge, lot.quad, lot.corner, lot.zone])
			var sites := []
			for site in town.growth_lots:
				sites.append(
					[site.street, site.kind, site.pos.x, site.pos.z, site.occupied, site.variant]
				)
			_write(output, label, town.key, "parcels", parcels)
			_write(output, label, town.key, "sites", sites)
			_write(
				output,
				label,
				town.key,
				"streets",
				[town.street_lots, town.street_built, town.initial_houses, town.initial_commercial]
			)
		for island in region.islands:
			var lot := island.radio_tower_lot
			var tower := []
			if lot != null:
				tower = [lot.kind, lot.pos.x, lot.pos.z, lot.occupied]
			_write(output, label, island.key, "tower", tower)
		for town in region.terminal_towns():
			var terminal := RecordingTerminal.new()
			terminal.setup(sim, town)
			_write(output, label, town.key, "approaches", terminal.approaches())
			terminal.free()
		sim.free()
		if world:
			world.free()
		await process_frame
	if output.get_position() == 0 or output.get_error() != OK:
		push_error("Missing town records")
		quit(1)
		return
	output.close()
	print("TEST PASSED")
	quit()


func _region(label: String, generator: MapGenerator) -> MapData:
	if label.is_valid_int():
		seed(int(label))
		return generator.generate(int(label))
	var plan: RegionPlan
	if label != "full-network":
		plan = Scenario.load_file("res://maps/%s.json" % label).region_plan()
	generator.route_cache_path = "res://maps/routes/main_story-%s.json" % label
	generator.town_lots_cache_path = "res://maps/town_lots/main_story-%s.bin" % label
	return generator.generate_from(MapLayout.load_file(MapLayout.MAIN_STORY), plan)


func _write(output: FileAccess, label: String, town: String, field: String, values: Array) -> void:
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(var_to_bytes(values))
	output.store_line(JSON.stringify([label, town, field, digest.finish().hex_encode()]))
