extends "res://tests/rule_test_case.gd"
## A hidden arm of the grade pilot opens when the first lot is completed.
const Street = preload("res://scripts/world/street_view.gd")
const Trial = preload("res://scripts/world/street_grade_trial.gd")


class Fixture:
	extends WorldBuilder

	var updates: Array[Rect2i] = []

	func refresh_tiles(rect: Rect2i) -> void:
		updates.append(rect)


func _initialize() -> void:
	_check_active_arms()
	_check_fork()
	_check_freight_turn()
	_check_future_road()
	_check_crossing()
	_check_lamps()
	_check_join()
	var terrain := Terrain.new(123, Terrain.CELL * 8)
	terrain.h_grid.resize((terrain.n + 1) ** 2)
	terrain.h_grid.fill(1.0)
	var town := MapData.Town.new()
	town.street_plan = StreetPlan.new()
	var plan := town.street_plan
	plan.nodes = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT * 24])
	plan.edges.append({a = 0, b = 1, pts = plan.nodes, zone = StreetPlan.Zone.OUTER})
	town.street_lots[0] = 5
	var builder := Fixture.new(MapData.new(), terrain)
	builder.grade_trial = Trial.new(Vector2i.ZERO, Vector3.ZERO)
	builder.grade_trial.street_plan(town, plan)
	builder.grounding = preload("res://scripts/world/vehicle_grounding.gd").new()
	builder.terrain_material = ShaderMaterial.new()
	var road := Street.create(0, 0, _patch(16))
	var lamp := Node3D.new()
	lamp.name = "Lamps"
	road.add_child(lamp)
	var crossing := MeshInstance3D.new()
	crossing.mesh = _patch(0)
	builder.street_nodes[Vector2i.ZERO] = road
	builder.junction_nodes[Vector2i.ZERO] = [crossing, [0]]
	var probe := Vector3.RIGHT * 16
	var surface = builder.grounding.surface
	builder.refresh_streets(town)
	check(not road.visible and not crossing.visible and surface.cells.is_empty(), "Hidden road")
	var planned := builder.grade_trial.lamp_exclusion(
		town.id, builder.street_nodes, builder.junction_nodes
	)
	check(is_finite(planned.height(probe)), "Reserve the hidden arm before placing lamps")
	check(surface.cells.is_empty(), "The lamp mask cannot support vehicles")
	town.street_built[0] = 1
	builder.refresh_streets(town)
	check(road.visible and crossing.visible and not lamp.visible, "Dirt approach")
	check(is_finite(surface.height(probe)), "Opened street must support tyres")
	check(is_finite(surface.height(Vector3.ZERO)), "Opened crossing must support tyres")
	check(builder.updates.size() == 1, "Refresh local terrain on opening")
	var triangles := _count(surface.cells)
	town.street_built[0] = 5
	builder.refresh_streets(town)
	check(lamp.visible, "Paving enables lamps")
	check(_count(surface.cells) == triangles and builder.updates.size() == 1, "No duplicate work")
	check(terrain.h_grid[0] == 1.0 and plan.edges[0].pts == plan.nodes, "Keep simulation inputs")
	crossing.free()
	road.free()
	finish()


func _count(cells: Dictionary) -> int:
	var count := 0
	for bucket in cells.values():
		count += bucket.size()
	return count


func _patch(x: float) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(
		[Vector3(x - 4, 0, -4), Vector3(x, 0, 4), Vector3(x + 4, 0, -4)]
	)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _check_join() -> void:
	var mesh := MeshBuilder.new()
	var mouths := PackedVector3Array([Vector3.RIGHT * 8, Vector3.BACK * 8, Vector3.LEFT * 8])
	var directions := PackedVector3Array([Vector3.RIGHT, Vector3.BACK, Vector3.LEFT])
	var styles: Array[int] = [1, 1, 1]
	RoadMesh.junction(
		mesh,
		Vector3.ZERO,
		mouths,
		directions,
		styles,
		RoadMesh.ASPHALT_COLOR,
		-1,
		null,
		RoadMesh.SKIRT,
		true
	)
	var surface := Trial.Surface.new()
	surface.add(mesh.verts)
	for mouth in mouths:
		check(is_zero_approx(surface.height(mouth)), "Flush join at %s" % mouth)
	var walls := 0
	for i in mesh.verts.size():
		if absf(mesh.normals[i].y) < .01:
			walls += 1
			check(is_equal_approx(mesh.uvs[i].x, RoadMesh.BANK_U), "Gravel bank")
	check(walls > 0, "Exercise vertical road faces")


func _check_lamps() -> void:
	var line := PackedVector3Array([Vector3.ZERO, Vector3.RIGHT * 48])
	var spot: Vector3 = TownGround.street_lamp_spots(line, Vector3.ZERO)[0][0]
	var lights := preload("res://scripts/world/street_lights.gd").new(
		null, func(_a, _b, _s, _k): check(false, "Unexpected perch over a junction")
	)
	lights.exclusion = Trial.Surface.new()
	lights.exclusion.add(
		PackedVector3Array(
			[
				spot + Vector3.LEFT + Vector3.BACK,
				spot + Vector3.RIGHT + Vector3.BACK,
				spot + Vector3.FORWARD
			]
		)
	)
	var node := Node3D.new()
	var glow := lights.add_lane(node, line, Vector3.ZERO, null)
	var lamps: MeshInstance3D = node.get_node("Lamps")
	check(not lamps.mesh or not lamps.mesh.get_surface_count(), "Keep posts off future streets")
	check(glow == null, "No floating light")
	if glow:
		glow.free()
	node.free()


func _check_crossing() -> void:
	var terrain := Terrain.new(123, Terrain.CELL * 8)
	terrain.h_grid.resize((terrain.n + 1) ** 2)
	terrain.h_grid.fill(1.)
	var town := MapData.Town.new()
	town.street_plan = StreetPlan.new()
	town.street_plan.nodes = PackedVector3Array([Vector3.ZERO])
	var join := MeshInstance3D.new()
	join.mesh = _patch(0)
	var joins := {Vector2i.ZERO: [join, [0, 1, 2, 3]]}
	var road := Street.create(0, 0, _patch(12))
	var streets := {Vector2i.ZERO: road}
	var trial := Trial.new()
	var caps: Dictionary[int, float] = {}
	var support := Trial.Surface.new()
	join.visible = false
	trial.open_crossings(town, streets, joins, terrain, caps, support)
	check(caps.is_empty(), "Do not cut grass over a hidden crossing")
	join.visible = true
	var mid := terrain.n / 2 * (terrain.n + 2)
	trial.open_crossings(town, streets, joins, terrain, caps, support)
	check(caps.get(mid, INF) < 0. and not caps.has(mid + 3), "Lower the crossing only")
	var probe := Vector3.RIGHT * 12
	check(not is_finite(support.height(probe)), "No wheel support on the future arm")
	road.visible = true
	check(
		trial.open_crossings(town, streets, joins, terrain, caps, support).has_area(),
		"New street joins"
	)
	check(caps.get(mid + 3, INF) < 0. and terrain.h_grid[mid] == 1., "Visual terrain only")
	check(
		not trial.open_crossings(town, streets, joins, terrain, caps, support).has_area(),
		"No recut"
	)
	check(is_finite(support.height(probe)), "Opening registers the new wheel surface")
	join.free()
	road.free()


func _check_future_road() -> void:
	var plan := StreetPlan.new()
	var centre := Vector3(-398, 13, 1586)
	plan.nodes.append(centre)
	# Construction order, including a reversed edge and an oblique future branch.
	for direction: Vector3 in [Vector3.LEFT, Vector3.BACK, Vector3.FORWARD, Vector3(1, 0, 0.3)]:
		var line := PackedVector3Array([centre, centre + direction * 10])
		var reverse := direction == Vector3.FORWARD
		if reverse:
			line.reverse()
		plan.edges.append({"a": 1 if reverse else 0, "pts": line})
	var crossing := MeshInstance3D.new()
	var joins := {Vector2i.ZERO: [crossing, [0, 1, 2, 3]]}
	var stages := PackedInt32Array([1, 1, 1, -1])
	Street.refresh_junctions(0, joins, stages, true, plan)
	check(crossing.get_instance_shader_parameter("hidden_arms") == 8, "Only fourth street hidden")
	var plane: Vector3 = crossing.get_instance_shader_parameter("closed_edge")
	check(plane.is_equal_approx(Vector3(1, 0, centre.x)), "Follow the through road")
	stages[3] = 1
	Street.refresh_junctions(0, joins, stages, true, plan)
	check(crossing.get_instance_shader_parameter("hidden_arms") == 0, "All streets open")
	check(crossing.get_instance_shader_parameter("closed_edge") == Vector3.ZERO, "Restore gravel")
	stages[0] = -1
	stages[3] = -1
	Street.refresh_junctions(0, joins, stages, true, plan)
	check(crossing.get_instance_shader_parameter("closed_edge") == Vector3.ZERO, "Two hidden")
	crossing.free()


func _check_freight_turn() -> void:
	# Seed 123, Lumber Bay. Preserve the street angle and the other two trims.
	var centre := Vector3(-397.985, 13.049, 1586.136)
	var arms: Array[Vector3] = [
		Vector3(-.936, 0, -.351),
		Vector3(-.248, 0, .969),
		Vector3(.282, 0, -.959),
		Vector3(.976, 0, .218)
	]
	var keys := ["44_1", "54_0", "56_1", "68_0"]
	var lines := []
	for arm in arms:
		lines.append([PackedVector3Array([centre, centre + arm * 45]), false, 1])
	var entry := [centre, arms, keys, lines]
	var ordinary := Street.junction_reach(arms, entry, null)
	var pilot := Street.junction_reach(arms, entry, null, true)
	check(pilot[1] == ordinary[1] and pilot[3] == ordinary[3], "Unrelated legs stay put")
	var mouths := Street.Mouths.new(entry, pilot)
	var mesh := MeshBuilder.new()
	mouths.build(mesh, RoadMesh.ASPHALT_COLOR, -1, null, RoadMesh.SKIRT, false, false, true)
	var road := Trial.Surface.new()
	for i in range(0, mesh.verts.size(), 3):
		if mesh.uv2s[i].x > 1.5:
			road.add(mesh.verts.slice(i, i + 3))
	# Inside tandem tyre edges at frames 3928 and 3930, excluding shoulder skirts.
	for wheel: Vector3 in [Vector3(-403.28, 0, 1577.97), Vector3(-398.97, 0, 1573.57)]:
		check(is_finite(road.height(wheel)), "Gravel under the flatbed at %s" % wheel)


func _check_fork() -> void:
	var trial = Trial.select(7, {"street-grades": true})
	check(trial.junction == Vector2i(6, 17) and Trial.select(7, {}) == null, "Opt-in Fox Island")
	var town := MapData.Town.new()
	town.id = 6
	var plan := StreetPlan.new()
	plan.nodes.resize(18)
	plan.nodes[17] = trial.centre
	plan.edges.resize(24)
	for i in plan.edges.size():
		plan.edges[i] = {a = 0, b = 1}
	var arms: Array[Vector3] = [
		Vector3(-.838, 0, -.546), Vector3(.932, 0, -.363), Vector3(.999, 0, .054)
	]
	var entry := [Vector3.ZERO, arms, ["9_1", "11_1", "23_0"], []]
	for i in arms.size():
		var line := PackedVector3Array()
		for station in range(0, 61, 2):
			line.append(arms[i].normalized() * station)
		if i < 2:
			line.reverse()
		var edge := {a = 0 if i < 2 else 17, b = 17 if i < 2 else 0, pts = line}
		plan.edges[[9, 11, 23][i]] = edge
		entry[3].append([line, i < 2, RoadMesh.Style.CORE_WALK])
	var graded: StreetPlan = trial.street_plan(town, plan)
	for pilot in [false, true]:
		var source := graded if pilot else plan
		var mouths := Street.mouths_for(source, entry, town, false)
		var mesh := MeshBuilder.new()
		mouths.build(mesh, RoadMesh.ASPHALT_COLOR, -1, null, RoadMesh.SKIRT, pilot)
		# The future street stays closed. Its turn must fit on the junction alone.
		for i in 2:
			var edge := source.edges[[9, 11][i]]
			RoadMesh.strip(
				mesh,
				edge.pts,
				RoadMesh.ASPHALT_COLOR,
				RoadMesh.Style.CORE_WALK,
				func(_s: float) -> float: return 1.,
				0.,
				60. - mouths.reach[i],
				null,
				Callable(),
				RoadMesh.SKIRT,
				pilot,
				false,
				edge.get("fork_width", 0.),
				edge.get("fork_end", false)
			)
		var audit := preload("res://tools/road_audit_surface.gd").new()
		audit.add(mesh.verts, mesh.uvs, mesh.uv2s, true)
		for mouth in mouths.points:
			check(audit.classify(mouth) == "road", "Preserve each fork mouth")
		# Outboard trailer edges from frames 1482, 1561 and 5563.
		for patch in [Vector3(-.72, 0, -10.04), Vector3(18.86, 0, 7.46), Vector3(-7.08, 0, -12.20)]:
			check((audit.classify(patch) == "road") == pilot, "Trailer clearance at %s" % patch)
		check(audit.classify(arms[2] * 28.) == "gap", "Keep the planned street closed")


func _check_active_arms() -> void:
	var plan := StreetPlan.new()
	var directions: Array[Vector3] = [Vector3.LEFT, Vector3.FORWARD, Vector3(1, 0, .3).normalized()]
	var source := [Vector3.ZERO, directions, ["0_0", "1_0", "2_0"], []]
	plan.nodes.append(Vector3.ZERO)
	for d in directions:
		plan.nodes.append(d * 40.)
		var pts := PackedVector3Array([Vector3.ZERO, d * 40.])
		plan.edges.append({a = 0, b = plan.nodes.size() - 1, pts = pts})
		source[3].append([pts, false, RoadMesh.Style.DASHED])
	var trial := Trial.new()
	trial.fork = MapData.Town.Fork.new(plan, 0, 0)
	var key := Vector2i.ZERO
	var mouths := Street.mouths_for(plan, source, null, false)
	trial.capture(key, mouths)
	var crossing := MeshInstance3D.new()
	crossing.mesh = _patch(0)
	var entry := [crossing, [0, 1, 2]]
	var stages := PackedInt32Array([2, -1, -1])
	var support := preload("res://scripts/world/road_surface.gd").new()
	var probe := directions[2] * 5.8
	for i in [0, 1, 2]:
		stages[i] = 0
		trial.refresh(key, entry, stages)
		var mesh := crossing.mesh
		support.replace(1, mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
		check(is_finite(support.height(probe)) == (i == 2), "Only open streets support traffic")
		for stage in [1, 2]:
			stages[i] = stage
			trial.refresh(key, entry, stages)
			check(
				crossing.mesh.get_faces() == mesh.get_faces(), "Surfacing keeps the same footprint"
			)
			var previous := crossing.mesh
			trial.refresh(key, entry, stages)
			check(previous == crossing.mesh, "Ignore repeated refresh")
	check(plan.edges.size() == 3 and plan.edges[2].b == 3, "Stable growth indices")
	support.add(_patch(0).surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	support.replace(1, _patch(-10).surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	check(not is_finite(support.height(probe)), "Replaced road leaves no invisible support")
	check(is_finite(support.height(Vector3.ZERO)), "Preserve the adjoining street")
	crossing.free()
