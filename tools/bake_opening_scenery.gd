extends SceneTree
## godot --headless --path . --script tools/bake_opening_scenery.gd
## Regenerate after changing the opening layout, terrain shading or tree scatter.


class Baker:
	extends WorldBuilder
	var manifest := OpeningScenery.new()
	var error := OK

	func save(data: Resource, path: String) -> void:
		if error == OK:
			error = ResourceSaver.save(data, path, ResourceSaver.FLAG_COMPRESS)

	func _build_terrain() -> void:
		manifest.terrain_key = OpeningScenery.terrain_signature(terrain)
		await super()
		var n := terrain.n
		var cols := ceili(float(n) / TERRAIN_TILE)
		for row in cols:
			var data := TerrainMeshRow.new()
			for col in cols:
				var tile := root.get_node_or_null("Terrain_%d_%d" % [col, row]) as MeshInstance3D
				var mesh := tile.mesh as ArrayMesh if tile else null
				if mesh:
					mesh.surface_set_material(0, null)
				data.meshes.append(mesh)
			var start := row * TERRAIN_TILE
			var end := mini(start + TERRAIN_TILE, n)
			data.ground = ground_rgba.slice(start * (n + 1) * 4, (end + 1) * (n + 1) * 4)
			save(data, OpeningScenery.row_path(row))

	func _build_vegetation() -> void:
		manifest.forest_key = _forest_signature()
		save(await _scatter_vegetation(), OpeningScenery.FOREST)


func _initialize() -> void:
	var layout := MapLayout.load_file(MapLayout.MAIN_STORY)
	var plan := Scenario.load_file(Scenario.OPENING).region_plan()
	var gen := MapGenerator.new()
	gen.route_cache_path = "res://maps/routes/main_story-opening.json"
	gen.town_lots_cache_path = "res://maps/town_lots/main_story-opening.bin"
	var key := OpeningScenery.layout_signature(layout, plan)
	var map := gen.generate_from(layout, plan)
	var baker := Baker.new(map, gen.terrain)
	# Without a manifest an interrupted bake safely falls back to live scenery.
	if FileAccess.file_exists(OpeningScenery.MANIFEST):
		var error := DirAccess.remove_absolute(OpeningScenery.MANIFEST)
		if error != OK:
			push_error("Could not invalidate the previous scenery bake")
			quit(error)
			return
	var world := await baker.build()
	world.free()
	baker.manifest.layout_key = key
	baker.manifest.version = OpeningScenery.VERSION
	baker.save(baker.manifest, OpeningScenery.MANIFEST)
	print("Scenery bake: ", error_string(baker.error))
	quit(baker.error)
