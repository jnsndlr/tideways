extends "res://tests/rule_test_case.gd"

const TruckCorner = preload("res://scripts/map/truck_corner.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_lamp_grade()
	for yaw in [0., .69, 2.1]:
		for reverse in [true, false]:
			_check_corner(yaw, reverse)
	var plain := SessionLaunchOptions.new([])
	var trial := SessionLaunchOptions.new(["--uphill-roads"])
	var generator := MapGenerator.new()
	plain.prepare_roads(generator, 123)
	check(generator.approach_site.is_empty(), "ordinary seed 123 untouched")
	trial.prepare_roads(generator, 777)
	check(generator.approach_site.is_empty(), "unrelated seed untouched")
	trial.prepare_roads(generator, 123)
	var region := generator.generate(123)
	trial.prepare_terminal_pilot(region)
	trial.prepare_roads(generator, 777)
	check(generator.approach_site.is_empty(), "pilot cannot carry into another seed")
	var count := 0
	for town in region.dock_towns():
		if not town.plaza:
			continue
		count += 1
		check(town.name == "Bramble Bay", "only requested town")
		var street := town.street_plan
		var corner := street.truck_corner
		check(corner != null, "uphill connector replaces overlapping feeder")
		if not corner:
			continue
		check(
			street.edges[corner.feeder].pts[0].is_equal_approx(street.square_position()),
			"feeder starts at terminal"
		)
		check(
			street.edges[corner.exit_edge].a == street.edges[corner.feeder].b,
			"graded edge IDs agree"
		)
		_check_grades(town, corner)
		_check_priority(town, corner.center)
		var last := -INF
		for row: Vector3 in town.plaza.apron.rows:
			check(row.y < row.z and row.x > last, "ordered positive width pavement")
			last = row.x
	check(count == 1, "pilot remains isolated")
	var pair := SessionLaunchOptions.new(["--terminal-pair", "--uphill-roads"])
	pair.prepare_terminal_pilot(region)
	var checked := 0
	for town in region.terminal_towns():
		if town.plaza:
			_guides(town)
			checked += 1
	check(checked == 2, "Both entrances inspected")
	finish()


func _check_corner(yaw: float, reorder: bool) -> void:
	var pivot := Vector3(127., 8., -119.)
	var direction := Vector3.RIGHT.rotated(Vector3.UP, yaw)
	var side := direction.cross(Vector3.UP)
	var feeder: Dictionary = {
		a = 7, b = 2, pts = PackedVector3Array([pivot - direction * 60., pivot])
	}
	var turn: Dictionary = {a = 2, b = 4, pts = PackedVector3Array([pivot, pivot + side * 75.])}
	var straight: Dictionary = {
		a = 2, b = 1, pts = PackedVector3Array([pivot, pivot + direction * 45.])
	}
	var edges: Array[Dictionary] = [straight, feeder, turn]
	if reorder:
		edges.reverse()
	var corner: TruckCorner = TruckCorner.at_node(edges, 2, pivot, 7)
	check(corner != null, "right turn detected")
	if not corner:
		return
	check(
		edges[corner.feeder] == feeder and edges[corner.exit_edge] == turn,
		"turn survives renumbering"
	)
	check(corner.shoulder_side(turn.pts) == 1, "outbound side")
	check(corner.shoulder_side(straight.pts) == 0, "unrelated arm unchanged")
	for edge: Dictionary in [feeder, turn]:
		var first: int = edge.a
		edge.a = edge.b
		edge.b = first
		edge.pts.reverse()
	var flipped: TruckCorner = TruckCorner.at_node(edges, 2, pivot, 7)
	check(
		flipped != null and flipped.shoulder_side(turn.pts) == -1,
		"reverse station order keeps physical shoulder"
	)
	check(corner.shoulder(43.) == 0., "taper ends on street")
	var offset := corner.flare(0., side)
	check(
		offset.is_equal_approx(side.cross(Vector3.UP) * corner.shoulder(TruckCorner.REACH)),
		"continuous rim"
	)
	check(corner.flare(1., side).length() < .0001, "feeder rim unchanged")
	check(
		corner.setback(edges.find(straight), Vector2(pivot.x, pivot.z)) == 0.,
		"no unrelated lot setback"
	)
	check(
		TruckCorner.at_node([feeder, straight], 2, pivot, 7) == null,
		"through road needs no shoulder"
	)


func _check_grades(town: MapData.Town, corner: TruckCorner) -> void:
	var before := town.street_plan.edges.duplicate(true)
	var visible := StreetJunctionPlan.visible_plan(town)
	var arms := 0
	for i in visible.edges.size():
		var edge := visible.edges[i]
		if corner.node not in [edge.a, edge.b]:
			continue
		arms += 1
		var line: PackedVector3Array = edge.pts
		var original: PackedVector3Array = before[i].pts
		check(line.size() == original.size() and line.size() > 1, "approach keeps every station")
		if line.size() != original.size() or line.size() < 2:
			continue
		check(line[0] == original[0] and line[-1] == original[-1], "junction heights stay pinned")
		var mouth := RoadGeometry.point_along(line, edge.b == corner.node, 10.)
		var tolerance := .14 if i == corner.feeder else .01
		check(absf(mouth.y - corner.center.y) < tolerance, "gentle approach on arm " + str(i))
		for j in line.size():
			check(
				line[j].x == original[j].x and line[j].z == original[j].z,
				"preserve street footprint"
			)
			if j == 0:
				continue
			var step := line[j] - line[j - 1]
			var limit := Vector2(step.x, step.z).length() * MapGenerator.ROAD_GRADE_STEEP
			check(absf(step.y) <= limit + .0005, "no displaced grade spike on arm " + str(i))
	check(arms == 4, "test both directions of all four Bramble approaches")
	check(before == town.street_plan.edges, "visible grades leave driving data unchanged")


func _check_priority(town: MapData.Town, center: Vector3) -> void:
	const Street = preload("res://scripts/sim/street_priority.gd")
	const Plaza = preload("res://scripts/sim/plaza_priority.gd")
	var other := VehicleFactory.from_parts(true, "truck_tank", 0)
	root.add_child(other)
	other.plaza = town.plaza
	other.global_position = center + Vector3.RIGHT
	var nose := center + Vector3.BACK * 12.
	check(
		Street.yield_at_bend(true, nose, Vector3.FORWARD, other, Vector3.RIGHT),
		"departing truck clears first"
	)
	check(
		not Street.yield_at_bend(true, nose, Vector3.FORWARD, other, Vector3.LEFT),
		"approaching truck does not own crossing"
	)
	check(
		Street.yield_at_bend(false, nose, Vector3.FORWARD, other, Vector3.BACK),
		"wait for opposing long truck"
	)
	check(
		not Street.yield_at_bend(false, nose, Vector3.BACK, other, Vector3.FORWARD),
		"never stop after crossing"
	)
	other.free()
	var box := VehicleFactory.from_parts(true, "truck_box", 0)
	box.plaza = town.plaza
	var heading := Vector3(1., 0., .65).normalized()
	var front := center + heading * 5.
	var room := Street.tail_room(
		nose, Vector3.FORWARD, box, front, front - heading * box.length, heading
	)
	check(is_equal_approx(room, 12. - RoadGeometry.HALF_WIDTH), "hold before truck tail")
	check(
		is_inf(
			Street.tail_room(
				nose,
				Vector3.FORWARD,
				box,
				center + heading * (box.length + 4.),
				center + heading * 4.,
				heading
			)
		),
		"release after tail clears"
	)
	box.free()
	check(Plaza.turning_in(Vector3.ZERO, Vector3.ZERO, 2), "hold during turn")
	check(not Plaza.turning_in(Vector3.ZERO, Vector3.ZERO, 1), "release on final leg")
	check(
		not Plaza.turning_in(Vector3.RIGHT * Plaza.RADIUS, Vector3.ZERO, 2),
		"approach has no reservation"
	)


func _guides(town: MapData.Town) -> void:
	const View = preload("res://scripts/world/northpoint_plaza.gd")
	var road := preload("res://scripts/world/road_surface.gd").new()
	var paint := MeshBuilder.new()
	paint.xform = town.lot_xform()
	View.build_guides(paint, town.plaza, road)
	check(paint.verts.is_empty(), "No paint outside pavement")
	var pavement := MeshBuilder.new()
	pavement.xform = paint.xform
	var asphalt := MeshBuilder.new()
	View.build(pavement, GlowBuilder.new(), town.plaza, town, road, asphalt)
	var mesh := View.street_finish(asphalt)
	check(
		mesh.surface_get_material(0).get_shader_parameter("soft_wear") == true,
		"Pilot uses soft asphalt"
	)
	check(
		RoadMesh.material().get_shader_parameter("soft_wear") == false, "Default streets unchanged"
	)
	check(
		mesh.surface_get_material(0).shader.resource_path == RoadMesh.SHADER_PATH,
		"Shared street material"
	)
	check(
		asphalt.uv2s.size() == asphalt.verts.size() and not asphalt.is_empty(),
		"Apron street coordinates"
	)
	View.build_guides(paint, town.plaza, road)
	check(
		paint.verts.size() >= 6 and paint.verts.size() % 6 == 0,
		"Short guide dashes at " + town.name
	)
	for point in paint.verts:
		check(absf(point.y - road.height(point) - .035) < .001, "Guide follows road grade")

	var readers: PackedFloat32Array = town.plaza.apron.readers
	var expected := 0
	var local := paint.xform.affine_inverse() * paint.verts
	for i in range(1, readers.size()):
		if readers[i] - readers[i - 1] > Layout.LANE_WIDTH + .1:
			continue
		var mid := (readers[i] + readers[i - 1]) * .5
		for point in local.slice(expected, expected + 6):
			check(absf(absf(point.x - mid) - .08) < .001, "Guide stays between booths")
			check(
				Layout.LOT_BACK - point.z <= (9. if town.plaza.compact else 21.),
				"Turn remains open"
			)
		expected += 6
	check(local.size() == expected, "One short guide per divider")


func _lamp_grade() -> void:
	var line := PackedVector3Array([Vector3.ZERO, Vector3(30, 5, 40)])
	for path in [line, PackedVector3Array([line[1], line[0]])]:
		var spots := TownGround.street_lamp_spots(path, Vector3(90, 0, 90))
		var grade: Vector2 = spots[0][2]
		check(grade.is_equal_approx(Vector2(.06, .08)), "Lamp follows incline in either direction")
		var lights := GlowBuilder.new()
		lights.pool(Vector3.ZERO, GlowBuilder.SODIUM, 15., .22, -1., 0., grade)
		var data: PackedFloat32Array = lights.commit().surface_get_arrays(0)[Mesh.ARRAY_CUSTOM1]
		check(
			Vector2(data[0], data[1]).is_equal_approx(grade) and data[2] == 15.,
			"Light slope and radius reach shader"
		)
