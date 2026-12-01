extends SceneTree
## godot --headless --path . --script tools/bake_opening_horizon.gd
## Regenerate after changing the opening geography, mainland art or marine chart rules.
## -- --check compares every navigable cell, destination and mainland placement.


class Baker:
	extends MapGenerator
	var base := TerrainBaseBake.new()

	func _make_towns() -> void:
		# Capture the grids before islets, roads and building lots alter them.
		base.version = TerrainBaseBake.VERSION
		base.cell_size = Terrain.CELL
		base.elevation = terrain.e_grid.duplicate()
		base.heights = terrain.h_grid.duplicate()
		base.owners = terrain.owner_grid.duplicate()
		super()


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var layout := MapLayout.load_file(MapLayout.MAIN_STORY)
	var plan := Scenario.load_file(Scenario.OPENING).region_plan()
	var key := OpeningScenery.layout_signature(layout, plan)
	var gen := Baker.new()
	gen.route_cache_path = "res://maps/routes/main_story-opening.json"
	gen.town_lots_cache_path = "res://maps/town_lots/main_story-opening.bin"
	var map := gen.generate_from(layout, plan)
	gen.base.layout_key = key
	var builder := WorldBuilder.new(map, gen.terrain)
	var world := await builder.build()
	var terrain_key := OpeningScenery.terrain_signature(gen.terrain)
	var charts := MarineCharts.new(map, gen.terrain)
	charts.build()
	var water := _capture_charts(charts, terrain_key)
	var horizon := Backdrop.new()
	await horizon.setup(gen.terrain, builder)
	var land := BackdropBake.new()
	land.version = BackdropBake.VERSION
	land.layout_key = key
	land.terrain_key = terrain_key
	land.edges = BackdropBake.edge_key(builder.edge_cards)
	var surface := horizon.get_node("Mainland") as MeshInstance3D
	land.land = surface.mesh
	var detail: NoiseTexture2D = surface.material_override.get_shader_parameter("detail")
	land.detail_seed = detail.noise.seed
	land.trees = horizon._trees
	land.tree_colors = horizon._tree_cols
	land.cards = horizon._cards
	land.card_colors = horizon._card_cols
	horizon.free()
	world.free()
	if "--check" in OS.get_cmdline_user_args():
		var base := load(TerrainBaseBake.PATH) as TerrainBaseBake
		var saved := load(BackdropBake.PATH) as BackdropBake
		var restored := MarineCharts.new(map, gen.terrain)
		restored.build(terrain_key)
		var copy := _capture_charts(restored, terrain_key)
		var valid_base := (
			base
			and base.matches(key, gen.terrain)
			and (
				base.elevation == gen.base.elevation
				and base.heights == gen.base.heights
				and base.owners == gen.base.owners
			)
		)
		var valid_land := (
			saved
			and saved.version == land.version
			and saved.layout_key == key
			and (
				saved.terrain_key == terrain_key
				and saved.detail_seed == land.detail_seed
				and saved.edges == land.edges
				and saved.land.surface_get_arrays(0) == land.land.surface_get_arrays(0)
				and (
					saved.land.shadow_mesh.surface_get_arrays(0)
					== land.land.shadow_mesh.surface_get_arrays(0)
				)
				and saved.trees == land.trees
				and saved.tree_colors == land.tree_colors
				and saved.cards == land.cards
				and saved.card_colors == land.card_colors
			)
		)
		var stored := load(MarineChartBake.PATH) as MarineChartBake
		var valid_chart := (
			stored
			and stored.matches(map, terrain_key, charts.nav.n)
			and (
				water.solid == copy.solid
				and water.small_cost == copy.small_cost
				and water.large_cost == copy.large_cost
				and water.grounds == copy.grounds
				and water.coves == copy.coves
			)
		)
		print(
			(
				"Live generation matches packaged base=%s, backdrop=%s, marine charts=%s"
				% [valid_base, valid_land, valid_chart]
			)
		)
		if valid_base and valid_land and valid_chart:
			print("TEST PASSED")
			quit()
		else:
			push_error("Opening horizon or chart differs from live generation")
			quit(1)
		return
	var error := ResourceSaver.save(land, BackdropBake.PATH, ResourceSaver.FLAG_COMPRESS)
	if error == OK:
		error = ResourceSaver.save(water, MarineChartBake.PATH, ResourceSaver.FLAG_COMPRESS)
	if error == OK:
		error = ResourceSaver.save(gen.base, TerrainBaseBake.PATH, ResourceSaver.FLAG_COMPRESS)
	print("Opening geography, horizon and charts: ", error_string(error))
	quit(error)


func _capture_charts(charts: MarineCharts, terrain_key: String) -> MarineChartBake:
	var data := MarineChartBake.new()
	data.version = MarineChartBake.VERSION
	data.key = MarineChartBake.signature(charts.map, terrain_key)
	var nav := charts.nav
	for j in nav.n:
		for i in nav.n:
			var id := Vector2i(i, j)
			data.solid.append(
				int(nav.small.is_point_solid(id)) | (int(nav.large.is_point_solid(id)) << 1)
			)
			data.small_cost.append(nav.small.get_point_weight_scale(id))
			data.large_cost.append(nav.large.get_point_weight_scale(id))
	for g in charts.grounds:
		data.grounds.append(
			{
				"center": g.center,
				"axis": g.axis,
				"half_length": g.half_length,
				"richness": g.richness
			}
		)
	for c in charts.anchorages:
		var spots := PackedVector2Array()
		for spot in c.spots:
			spots.append(spot.pos)
		data.coves.append(
			{"center": c.center, "shelter": c.shelter, "place": c.place, "spots": spots}
		)
	return data
