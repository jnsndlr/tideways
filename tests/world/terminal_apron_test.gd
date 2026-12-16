extends "res://tests/rule_test_case.gd"
const Plan = preload("res://scripts/map/terminal_junction.gd")
const View = preload("res://scripts/world/northpoint_plaza.gd")


func _initialize() -> void:
	_check_ticket_canopy()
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
	lane.free()
	crossing.free()


## Reproduce the loaded truck crossing the original booth shelf, then
## check all three readers and the exit against the pilot's actual mesh.
func _check_ticket_canopy() -> void:
	const Contacts = preload("res://tests/traffic/vehicle_contact_samples.gd")
	var old := preload("res://assets/models/ferry_ticket_plaza.glb").instantiate()
	var booth := old.find_child("ferry_ticket_plaza", true, false) as MeshInstance3D
	var canopy := View.ticket_canopy(GlowBuilder.new())
	var body := RoadVehicleModel.body_mesh("truck_box", 0)
	var original := Transform3D(Basis.IDENTITY, Vector3(0, Layout.LOT_Y, Layout.TICKET_U))
	var legacy_hit := false
	var clear := true
	var lanes := PackedFloat32Array(Layout.TICKET_LANES)
	lanes.append(Layout.EXIT_V)
	for x in lanes:
		var heading := PI if x == Layout.EXIT_V else 0.
		var basis := Basis(Vector3.UP, heading).scaled(Vector3.ONE * Units.VEHICLE_MODEL_SCALE)
		for offset in range(-12, 12):
			var pose := Transform3D(basis, Vector3(x, Layout.LOT_Y, Layout.TICKET_U + offset))
			if (
				booth
				and Contacts.meshes_intersect(body, original.affine_inverse() * pose, booth.mesh)
			):
				legacy_hit = true
			if Contacts.meshes_intersect(body, pose, canopy):
				clear = false
	old.free()
	check(legacy_hit, "Truck probe reproduces the ticket booth obstruction")
	check(clear, "Box trucks clear all readers and the return lane")

	# Seed 777, frames 207 and 898. The cab is already clear when the rear
	# swings into the first trial's left and right supports respectively.
	var trailer := RoadVehicleModel.body_mesh("trailer_van", 0)
	for turn in [Vector3(-22.449, -.891, -80.475), Vector3(9.033, .894, -80.320)]:
		var yaw := Basis(Vector3.UP, turn.y).scaled(Vector3.ONE * Units.VEHICLE_MODEL_SCALE)
		var pose := Transform3D(yaw, Vector3(turn.x, Layout.LOT_Y, turn.z))
		check(
			not Contacts.meshes_intersect(trailer, pose, canopy), "Trailer swing clears the canopy"
		)
