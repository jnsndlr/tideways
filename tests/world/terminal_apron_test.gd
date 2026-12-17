extends "res://tests/rule_test_case.gd"
const Plan = preload("res://scripts/map/terminal_junction.gd")
const View = preload("res://scripts/world/northpoint_plaza.gd")


func _initialize() -> void:
	_check_gravel()
	_check_street_corners()
	var count := 0
	for depth in [12., 18., 26., 40.]:
		for width in [72., 90., 150.]:
			var a := TerminalLane.new(-8.7)
			var b := TerminalLane.new(8.7)
			var groups := [[a, TerminalLane.new(-15.9)], [b, TerminalLane.new(15.9)]]
			var open_mesh := PackedVector3Array()
			var open_posts := PackedFloat32Array()
			for closed: Array in [[], [a], [b], [a, b], []]:
				var plan := Plan.new()
				plan.build(
					StreetPlan.new(),
					StreetPlan.new(),
					Vector3.ZERO,
					Vector3.BACK * depth,
					Vector3.BACK,
					Plan.service_gates(groups, closed),
					width * .5
				)
				var p := plan.apron
				var mesh := MeshBuilder.new()
				View.build(mesh, GlowBuilder.new(), plan)
				check(
					(
						p.readers
						== (PackedFloat32Array(
							[-15.9 if a in closed else -8.7, 15.9 if b in closed else 8.7]
						))
					),
					"Closed readers excluded"
				)
				check(p.exit == Layout.EXIT_V and p.stop > depth, "Central exit clear")
				check(
					(
						is_equal_approx(p.rows[-1].x, depth)
						and is_equal_approx(p.rows[-1].z, width * .5)
					),
					"Pavement reaches lot"
				)
				check(
					p.posts[0] < p.readers[0] - 2 and p.posts[1] > p.readers[1] + 2,
					"Supports clear lanes"
				)
				check(not mesh.verts.is_empty(), "Built apron")
				if open_mesh.is_empty():
					open_mesh = mesh.verts
					open_posts = p.posts
				else:
					check(p.posts == open_posts, "Stable supports")
					check((open_mesh == mesh.verts) == closed.is_empty(), "Restore reader geometry")
				count += 1
	print("Closure layouts ", count)
	finish()


func _check_street_corners() -> void:
	var plan := Plan.new()
	plan.build(StreetPlan.new(), StreetPlan.new(), Vector3.ZERO, Vector3.BACK * 26, Vector3.BACK)
	var directions := PackedVector3Array(
		[Vector3.LEFT, Vector3.BACK, Vector3.RIGHT, Vector3.FORWARD]
	)
	var mouths := PackedVector3Array()
	var styles: Array[int] = []
	for direction in directions:
		mouths.append(direction * 9.0)
		styles.append(RoadMesh.Style.CORE_WALK)
	for pilot in [false, true]:
		var mesh := MeshBuilder.new()
		RoadMesh.junction(
			mesh, Vector3.ZERO, mouths, directions, styles, Color.WHITE, 1, plan if pilot else null
		)
		var sidewalk := false
		for i in mesh.verts.size():
			if mesh.verts[i].z < 0 and mesh.uv2s[i].x > 0 and plan.apron.contains(mesh.verts[i]):
				sidewalk = true
		check(sidewalk != pilot, "Only the pilot paves the opposite kerbs inside its footprint")
		for coord in mesh.uv2s:
			check(coord.x >= 0. and coord.x <= 1., "Keep the terminal apron paved")
		var street := MeshBuilder.new()
		RoadMesh.junction(
			street,
			Vector3.ZERO,
			mouths,
			directions,
			styles,
			Color.WHITE,
			-1,
			plan if pilot else null
		)
		var mouths_found := 0
		for i in range(0, street.verts.size(), 3):
			var a := street.uv2s[i]
			if a.x <= 1.:
				continue
			check(pilot and a == Vector2(2., 0.), "Only pilot streets clear the grassy hub")
			var b := street.uv2s[i + 1]
			var c := street.uv2s[i + 2]
			check(b.x == 3. and c.x == 3., "Tracks reach the rim")
			if b.y * c.y < 0.:
				mouths_found += 1
				var arm := int(street.uvs[i].y) - 1
				var middle := (street.verts[i + 1] + street.verts[i + 2]) * .5
				check(
					arm >= 0 and arm < mouths.size() and middle.distance_to(mouths[arm]) < .04,
					"Mouth retains original street after angular sorting"
				)
				check(
					is_equal_approx(b.y, -c.y) and is_equal_approx(absf(b.y), RoadMesh.PILOT_HALF),
					"Tracks meet road centre and match width"
				)
		check(mouths_found == (mouths.size() if pilot else 0), "Connect every street exactly once")


func _check_gravel() -> void:
	const Street = preload("res://scripts/world/street_view.gd")
	const STAGE = TownStreetSurface.Stage
	var lane := Street.create(0, 0, BoxMesh.new())
	var lamps := Node3D.new()
	lamps.name = "Lamps"
	lane.add_child(lamps)
	var road: MeshInstance3D = lane.get_node("Road")
	var crossing := MeshInstance3D.new()
	var joins := {Vector2i.ZERO: [crossing, [0, 1]]}
	for pilot in [true, false]:
		for stage in [STAGE.DIRT, STAGE.GRAVEL, STAGE.PAVED, STAGE.HIDDEN]:
			var wide: bool = pilot and stage == STAGE.GRAVEL
			Street.set_stage(lane, stage, pilot)
			Street.refresh_junctions(0, joins, PackedInt32Array([stage, STAGE.HIDDEN]), pilot)
			check(
				road.get_instance_shader_parameter("two_way_gravel") == wide,
				"Only pilot gravel expands"
			)
			check(
				crossing.get_instance_shader_parameter("two_way_gravel") == wide,
				"Same gravel at the junction"
			)
			check(lamps.visible == (stage == STAGE.PAVED), "Gravel remains unpaved")
			check(
				lane.visible == (stage >= 0) and crossing.visible == lane.visible,
				"Respect closed roads"
			)
	for stage in [STAGE.DIRT, STAGE.PAVED, STAGE.HIDDEN]:
		Street.set_stage(lane, stage, true, true)
		Street.refresh_junctions(
			0, joins, PackedInt32Array([stage, STAGE.HIDDEN]), true, null, true
		)
		for part: MeshInstance3D in [road, crossing]:
			check(
				part.get_instance_shader_parameter("two_way_gravel") == (stage == STAGE.DIRT),
				"Wide dirt clears on paving or closure"
			)
	lane.free()
	crossing.free()
