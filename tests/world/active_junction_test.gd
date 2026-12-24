extends "res://tests/rule_test_case.gd"
## Compare a developing branch at four real terminals with the shipped layout.
const Street = preload("res://scripts/world/street_view.gd")

var seen := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	for id in [123, 42]:
		seed(id)
		var args := (
			["--seed=123", "--terminal-pair", "--lumber-merge", "--tern-merge"]
			if id == 123
			else ["--seed=42", "--uphill-roads"]
		)
		var launch := SessionLaunchOptions.new(args)
		var generator := MapGenerator.new()
		launch.prepare_roads(generator, id)
		var map := generator.generate(id)
		launch.prepare_terminal_pilot(map)
		await TownOpening.prepare_without_scenery(map, generator.terrain)
		for town in map.terminal_towns():
			if (
				town.name
				in (["Northpoint", "Lumber Bay", "Tern Island"] if id == 123 else ["Orca Point"])
			):
				_exercise(town, false)
				_exercise(town, true)
	check(seen == 8, "Exercise each of four terminals with both layouts")
	finish()


func _exercise(town: MapData.Town, pilot: bool) -> void:
	var target: Vector3i = {
		"Northpoint": Vector3i(7, 25, 54),
		"Lumber Bay": Vector3i(1, 9, 10),
		"Tern Island": Vector3i(2, 11, 14),
		"Orca Point": Vector3i(4, 22, 29)
	}[town.name]
	var key := Vector2i(target.x, target.y)
	var edge := target.z
	var plan := StreetJunctionPlan.visible_plan(town)
	var style := (
		RoadMesh.Style.DOUBLE_EDGES if town.population >= 4000 else RoadMesh.Style.DASHED_EDGES
	)
	var view := Street.new()
	if pilot:
		view.active_town = (
			SessionLaunchOptions.new(["--active-junctions=" + town.name]).values["active-junctions"]
		)
	var ground := preload("res://scripts/world/vehicle_grounding.gd").new()
	var lights := preload("res://scripts/world/street_lights.gd").new(
		ground, func(_a, _b, _c, _d): pass
	)
	var roads := {}
	var joins := {}
	var holder := Node3D.new()
	root.add_child(holder)
	var material := RoadMesh.material(true)
	var gravel := town.trial_exit_fold
	var trims := view.build_junctions(
		MeshBuilder.new(), plan, town, style, material, holder, joins, ground, false, gravel
	)
	view.build_lanes(town, plan, trims, Street.ZONE_STYLES, material, ground, false, holder, roads)
	lights.exclusion = view.lamp_exclusion(town, roads, joins)
	var glows: Array[MeshInstance3D] = []
	lights.add_town(town, plan, roads, [], MeshBuilder.new(), GlowBuilder.new(), glows)
	for glow in glows:
		holder.add_child(glow)
	var junction: MeshInstance3D = joins[key][0]
	var arms: Array = joins[key][1]
	var lane: Node3D = roads[Vector2i(town.id, edge)]
	var mesh := junction.mesh
	var initial := TownStreetSurface.stages(town)
	var size := holder.get_child_count()
	check(edge in arms and mesh != null and mesh.get_surface_count() > 0, town.name + " mesh")
	check(
		not town.street_built.has(edge) or int(town.street_built[edge]) == 0, town.name + " opening"
	)
	var original := town.street_built.duplicate()
	var progression := {}
	var previous := mesh
	var prev_stage := -1
	var samples := PackedVector3Array()
	var lots := int(town.street_lots[edge])
	for count in range(lots + 1):
		if count > 0:
			town.street_built[edge] = count
		view.refresh(town, roads, joins, ground, false, gravel)
		var stages := TownStreetSurface.stages(town)
		var stage := stages[edge]
		var states := arms.map(func(e): return stages[e])
		var mask := 0
		for i in states.size():
			if states[i] < 0:
				mask |= 1 << i
		check(
			junction.get_instance_shader_parameter("hidden_arms") == (0 if pilot else mask),
			town.name + " arms"
		)
		check(
			junction.get_instance_shader_parameter("road_stage") == float(maxi(states.max(), 0)),
			town.name + " shader stage"
		)
		if not progression.has(stage):
			progression[stage] = count
		var replace := pilot and stage != prev_stage and stage in [0, 2]
		check((junction.mesh != previous) == replace, town.name + " shape count=" + str(count))
		if pilot and stage >= 0:
			check(
				(
					junction.mesh.get_faces().size() > 0
					and junction.mesh.surface_get_material(0) == material
				),
				town.name + " material"
			)
		if pilot and stage == 0:
			check(
				junction.mesh.get_faces() != mesh.get_faces(),
				town.name + " shape retained all arms"
			)
		if pilot and count == 1:
			for body: MeshInstance3D in [junction, lane.get_node("Road")]:
				var faces := body.mesh.get_faces()
				for i in range(0, faces.size(), 3):
					var normal: Vector3 = (faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i])
					if absf(normal.y) > 1.:
						samples.append((faces[i] + faces[i + 1] + faces[i + 2]) / 3.)
						break
			check(samples.size() == 2, town.name + " samples")
			for pt in samples:
				check(is_finite(ground.surface.height(pt)), town.name + " missing road support")
		check(
			junction.visible == (states.max() >= 0) and holder.get_child_count() == size,
			town.name + " junction"
		)
		previous = junction.mesh
		prev_stage = stage
		check(
			lane.visible == (stage >= 0) and lane.get_node("Lamps").visible == (stage == 2),
			town.name + " road"
		)
		if lane.has_meta("glow"):
			check(lane.get_meta("glow").visible == (stage == 2), town.name + " glow")
	var expected: Dictionary = {
		"Northpoint": [0, 1, 5, 10],
		"Lumber Bay": [0, 1, 3, 8],
		"Tern Island": [0, 1, 3, 7],
		"Orca Point": [0, 1, 2, 5]
	}
	check(progression.values() == expected[town.name], town.name + " unexpected growth")
	check(progression.keys() == [-1, 0, 1, 2], town.name + " missing stage")
	town.street_built = original
	view.refresh(town, roads, joins, ground, false, gravel)
	check(
		initial == TownStreetSurface.stages(town) and not junction.visible and not lane.visible,
		town.name + " restore"
	)
	for pt in samples:
		check(not is_finite(ground.surface.height(pt)), town.name + " stale road support")
	holder.free()
	seen += 1
