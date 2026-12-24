extends "res://tests/rule_test_case.gd"

const Samples = preload("res://tests/traffic/vehicle_contact_samples.gd")
const TruckCorner = preload("res://scripts/map/truck_corner.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_lamp_grade()
	for yaw in [0., .69, 2.1]:
		for reverse in [true, false]:
			_check_corner(yaw, reverse)
	var plain := SessionLaunchOptions.new([])
	var trial := SessionLaunchOptions.new(["--old-right-of-way", "--uphill-roads"])
	var generator := MapGenerator.new()
	plain.prepare_roads(generator, 123)
	check(generator.approach_site.is_empty(), "ordinary seed 123 untouched")
	trial.prepare_roads(generator, 777)
	check(generator.approach_site.is_empty(), "unrelated seed untouched")
	trial.prepare_roads(generator, 123)
	var region := generator.generate(123)
	await TownOpening.prepare_without_scenery(region, generator.terrain)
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
		for fps in [30, 60]:
			for truck_first in [true, false]:
				_tanker_turn(town, fps, truck_first)
				_truck_merge(town, fps, truck_first, false)
				_truck_merge(town, fps, truck_first, true)
		var last := -INF
		for row: Vector3 in town.plaza.apron.rows:
			check(row.y < row.z and row.x > last, "ordered positive width pavement")
			last = row.x
	check(count == 1, "pilot remains isolated")
	_check_bramble_turn(region)
	var pair := SessionLaunchOptions.new(
		["--old-right-of-way", "--terminal-pair", "--uphill-roads"]
	)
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
	var start := pivot + side * TruckCorner.REACH + side.cross(Vector3.UP) * RoadMesh.HALF
	var end := pivot - direction * TruckCorner.REACH + direction.cross(Vector3.UP) * RoadMesh.HALF
	var widened := start + side.cross(Vector3.UP) * corner.shoulder(TruckCorner.REACH)
	var first := corner.rounded_edge(start, side, end, -direction, 0.)
	var last := corner.rounded_edge(start, side, end, -direction, 1.)
	check(first.is_equal_approx(widened), "Meet the widened shoulder")
	check(last.is_equal_approx(end), "Keep the feeder rim unchanged")
	var after := corner.rounded_edge(start, side, end, -direction, .01)
	var before := corner.rounded_edge(start, side, end, -direction, .99)
	check((after - first).normalized().dot(-side) > .99, "Leave the shoulder smoothly")
	check((last - before).normalized().dot(-direction) > .99, "Meet the feeder smoothly")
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


## Seed 123, uphill roads alone. Replay the two remaining rounded paths
## from frame 5197 in the terminal frame, before the tanker centre enters.
func _tanker_turn(town: MapData.Town, fps: int, truck_first: bool) -> void:
	var world: Transform3D = town.plaza.square_frame.affine_inverse()
	var frame := Node3D.new()
	root.add_child(frame)
	var traffic := RoadTraffic.new()
	var tanker := VehicleFactory.from_parts(true, "truck_tank", 0)
	var van := VehicleFactory.from_parts(false, "minivan_family", 0)
	var inbound := PackedVector3Array(
		[
			Vector3(-99.012, 10.012, -29.045),
			Vector3(-98.668, 10.201, -27.109),
			Vector3(-98.212, 10.269, -25.190),
			Vector3(-97.079, 10.266, -23.024),
			Vector3(-94.482, 10.173, -21.823),
			Vector3(-90.679, 9.862, -20.734),
			Vector3(-88.787, 9.624, -20.188),
			Vector3(-83.117, 8.818, -18.517),
			Vector3(-45.563, 3.420, -5.611)
		]
	)
	var outbound := PackedVector3Array(
		[
			Vector3(-89.384, 9.844, -25.350),
			Vector3(-92.186, 10.088, -26.123),
			Vector3(-94.961, 10.181, -26.979),
			Vector3(-97.647, 10.064, -28.028),
			Vector3(-100.295, 9.803, -29.173),
			Vector3(-102.936, 9.463, -30.314),
			Vector3(-132.325, 5.234, -42.999)
		]
	)
	for car: Vehicle in [tanker, van]:
		var incoming := car == tanker
		car.road_traffic = traffic
		car.position = (
			world
			* (Vector3(-100.211, 9.119, -35.785) if incoming else Vector3(-88.145, 9.693, -24.993))
		)
		var direction := (
			world.basis * (Vector3(.175, 0, .985) if incoming else Vector3(-.961, 0, -.277))
		)
		car.rotation.y = atan2(direction.x, direction.z)
		car.path = world * (inbound if incoming else outbound)
		car.approach(town)
		car.entering_lot = incoming
		frame.add_child(car)
		car.resume_drive(Callable() if incoming else car.finish_road_exit)
	var held := false
	var hits := 0
	for tick in fps / 3:
		var previous := van.position
		for car: Vehicle in [tanker, van] if truck_first else [van, tanker]:
			car.advance_service(4. / fps)
		held = held or van.position.is_equal_approx(previous)
		if Samples.surfaces_intersect(tanker, van):
			hits += 1
	var label := "Tanker turn %d FPS truck first %s" % [fps, truck_first]
	check(hits == 0, label + " no contact")
	check(held, label + " van yields")
	check(
		(
			(town.plaza.square_frame * van.position).x < -102.
			and (town.plaza.square_frame * tanker.position).x > -87.
		),
		label + " both clear"
	)
	frame.free()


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
	check(
		is_equal_approx(room, 12. - RoadGeometry.HALF_WIDTH - Vehicle.FOLLOW_GAP),
		"Leave room for the rotating box truck"
	)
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
	# A minivan can enter the diagonal approach while a pickup is still
	# short of the centre. Protect the pickup's whole crossing.
	var pickup := VehicleFactory.from_parts(false, "pickup_midsize", 0)
	pickup.plaza = town.plaza
	var entry := center + Vector3(6, 0, 5)
	var direction := Vector3(-.6, 0, -.8)
	var front_edge := center + Vector3(-4, 0, 2)
	var back := front_edge - Vector3.RIGHT * pickup.length
	var allowed := Street.tail_room(entry, direction, pickup, front_edge, back, Vector3.RIGHT, 6.)
	check(allowed < 1., "Short arrival waits before an oblique crossing")
	var just_past := center + Vector3(8, 0, 2)
	check(
		is_equal_approx(
			Street.tail_room(
				entry,
				direction,
				pickup,
				just_past + Vector3.RIGHT * pickup.length,
				just_past,
				Vector3.RIGHT,
				6.
			),
			allowed
		),
		"Keep the near edge clear while the pickup rear is still within the gap"
	)
	var clear := center + Vector3(10, 0, 2)
	check(
		is_inf(
			Street.tail_room(
				entry,
				direction,
				pickup,
				clear + Vector3.RIGHT * pickup.length,
				clear,
				Vector3.RIGHT,
				6.
			)
		),
		"Short arrival resumes when the pickup clears"
	)
	check(
		is_inf(Street.tail_room(entry, direction, pickup, front_edge, back, Vector3.RIGHT, 11.)),
		"A tanker retains its own priority"
	)
	pickup.free()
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


## Seed 123 frame 2452, before the tanker turns into the box truck's lane.
func _truck_merge(town: MapData.Town, fps: int, tanker_first: bool, committed: bool) -> void:
	var traffic := RoadTraffic.new()
	var frame := Node3D.new()
	root.add_child(frame)
	var tank := VehicleFactory.from_parts(true, "truck_tank", 0)
	tank.position = Vector3(-300.446, 15.92734, -174.8344)
	tank.rotation.y = 2.0032313
	tank.path = PackedVector3Array(
		[
			Vector3(-290.6368, 16.65335, -179.362),
			Vector3(-289.751, 16.68451, -179.7787),
			Vector3(-288.8948, 16.70675, -180.2434),
			Vector3(-288.0977, 16.71115, -180.804),
			Vector3(-287.3236, 16.70657, -181.4178),
			Vector3(-286.9311, 16.70143, -181.7786),
			Vector3(-286.6345, 16.6912, -182.1625),
			Vector3(-286.4338, 16.67589, -182.5696),
			Vector3(-286.3291, 16.65549, -182.9997),
			Vector3(-286.3202, 16.63001, -183.453),
			Vector3(-286.4073, 16.59945, -183.9294),
			Vector3(-286.5902, 16.5638, -184.4289),
			Vector3(-286.5915, 16.5636, -184.4316),
			Vector3(-287.4944, 16.39691, -186.1635),
			Vector3(-288.584, 16.16457, -187.7764),
			Vector3(-310.0799, 11.34681, -215.9994),
			Vector3(-313.6873, 10.86855, -220.7357),
			Vector3(-317.3047, 11.04856, -225.4851),
			Vector3(-325.033, 12.1348, -235.6319)
		]
	)
	var box := VehicleFactory.from_parts(true, "truck_box", 0)
	box.position = Vector3(-280.657, 17.5315, -173.9502)
	box.rotation.y = 3.6161847
	box.path = PackedVector3Array(
		[
			Vector3(-283.1906, 17.03107, -178.8815),
			Vector3(-284.1513, 16.87109, -180.747),
			Vector3(-285.1174, 16.76965, -182.6139),
			Vector3(-285.1174, 16.76965, -182.6139),
			Vector3(-286.1598, 16.64502, -184.4295),
			Vector3(-287.3497, 16.41549, -186.1412),
			Vector3(-309.787, 11.40864, -215.6127),
			Vector3(-313.6879, 10.89438, -220.7359),
			Vector3(-317.5999, 11.09005, -225.8727),
			Vector3(-325.033, 12.1348, -235.6319),
			Vector3(-325.6289, 12.20572, -236.4143)
		]
	)

	if committed:
		tank.position = Vector3(-295.6145, 16.28493, -177.0644)
		box.position = Vector3(-278.2297, 18.01096, -169.2255)
	var leader := tank if committed else box
	var follower := box if committed else tank
	for car: Vehicle in [tank, box]:
		car.road_traffic = traffic
		car.approach(town)
		car.entering_lot = true
		frame.add_child(car)
		car.resume_drive(Callable())
	var through := box.path
	var dir := follower.basis.z
	var axis := leader.basis.z
	check(is_finite(Vehicle.StreetPriority.merge_room(follower, leader, dir, axis)), "shared exit")
	box.path = PackedVector3Array([through[1], through[1] + Vector3.RIGHT * 30.])
	check(is_inf(Vehicle.StreetPriority.merge_room(follower, leader, dir, axis)), "separate exits")
	box.path = through
	var hits := 0
	var yielded := false
	for tick in fps * 2 / 3:
		var before := follower.position
		for car: Vehicle in [tank, box] if tanker_first else [box, tank]:
			car.advance_service(4. / fps)
		if follower.position.distance_to(before) < .8 * 4. * follower.speed / fps:
			yielded = true
		if Samples.surfaces_intersect(tank, box):
			hits += 1
	var label := "Bramble merge %d FPS first %s lead %s" % [fps, tanker_first, committed]
	check(hits == 0 and yielded, label + " follower yields without contact")
	check(leader.position.z < follower.position.z and follower.position.z < -195., label)
	frame.free()


## The offset lane once crossed itself on the way to the reader at frame 1131.
func _check_bramble_turn(region: MapData) -> void:
	const Admissions = preload("res://scripts/sim/plaza_admissions.gd")
	var turn := Vector3(-271.52, 19.49, -305.61)
	for town in region.dock_towns():
		if town.name != "Bramble Bay":
			continue
		check(not town.trial_trim_approach, "The uphill road alone keeps the original turn")
		var before := Admissions.new()
		var old_exits: Array[PackedVector3Array] = []
		before.refresh(town, old_exits)
		(
			SessionLaunchOptions
			. new(["--old-right-of-way", "--uphill-roads", "--bramble-turns"])
			. prepare_terminal_pilot(region)
		)
		var after := Admissions.new()
		var exits: Array[PackedVector3Array] = []
		after.refresh(town, exits)
		check(
			exits == old_exits and after.paths.size() == before.paths.size(),
			"Same exits and readers"
		)
		for model in ["van_retro", "sedan_luxury"]:
			for reverse in [false, true]:
				_passing_car(town, model, reverse)
		var found := false
		for i in before.paths.size():
			var original := before.paths[i]
			for p in original:
				if p.distance_to(turn) > .2:
					continue
				found = true
				var path := after.paths[i]
				var join := Vector3(-272.28, 19.56, -307.13)
				var inside := false
				for point in path:
					if point.distance_to(join) < 1.:
						inside = point.x < join.x - .5 and point.z < join.z - .25
				check(inside, "Give the box truck tail clearance toward the van")
				check(original[0] == path[0] and original[-1] == path[-1], "Keep route endpoints")
				check(
					not path.has(p) and after.turn_distance.get(i, 0.) > 0.,
					"Remove the fold and retain its travel time"
				)
		check(found, "Exercise the Bramble box truck turn")


## Frame 1145. Both sampled endpoints were clear, but the rear corner
## swept through the passing van. Repeat with the sedan from frame 3431.
func _passing_car(town: MapData.Town, model: String, reverse: bool) -> void:
	const Sweep = preload("res://tests/traffic/junction_sweep.gd")
	var frame := Node3D.new()
	root.add_child(frame)
	var traffic := RoadTraffic.new()
	var truck := VehicleFactory.from_parts(true, "truck_box", 0)
	var passing := VehicleFactory.from_parts(false, model, 0)
	var cars: Array[Vehicle] = [truck, passing]
	if reverse:
		cars.reverse()
	truck.position = Vector3(-274.3623, 19.67392, -311.3034)
	truck.rotation.y = atan2(.479288, 1.165282)
	truck.drive(PackedVector3Array([Vector3(-273., 19.6, -307.5), Vector3(-300., 19., -305.)]))
	truck.entering_lot = true
	passing.position = Vector3(-269.0745, 19.61407, -310.886)
	passing.rotation.y = atan2(-.449642, -1.177039)
	passing.drive(
		PackedVector3Array([Vector3(-270.9164, 19.72583, -315.4834), Vector3(-282., 19., -343.)]),
		passing.finish_road_exit
	)
	for car in cars:
		car.road_traffic = traffic
		car.approach(town, car == truck)
		frame.add_child(car)
	var sweep := Sweep.new()
	sweep.check_meshes = true
	var start := truck.position
	var held := false
	for tick in 8:
		sweep.inspect(tick, cars, func(_p): return "Bramble", func(v): return v.model)
		check(not Samples.surfaces_intersect(truck, passing), "Clear endpoints")
		var before := truck.position
		for car in cars:
			car.advance_service(4. / 30.)
		held = held or truck.position == before
	check(
		held and truck.position.x < start.x - 4., "Truck yields then completes turn past " + model
	)
	check(sweep.contacts == 0, "Keep tail clear between ticks past " + model)
	frame.free()
