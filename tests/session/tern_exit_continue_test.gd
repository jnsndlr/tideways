extends "res://tests/support/company_snapshot_case.gd"

var bypass := "--tern-bypass" in OS.get_cmdline_user_args()


func _initialize() -> void:
	_run.call_deferred()


func _open_company() -> WorldSession:
	RegionEntryState.prepare_sandbox(777 if bypass else 123)
	var game: WorldSession = load(Scenes.SANDBOX).instantiate()
	root.add_child(game)
	game.process_mode = Node.PROCESS_MODE_DISABLED
	return game


func _port(sim: Simulation) -> Terminal:
	for term: Terminal in sim.terminals.values():
		if term.town.name == "Tern Island":
			return term
	return null


func _routes(port: Terminal) -> Array[PackedVector3Array]:
	var arrivals: Array[PackedVector3Array] = []
	var exits: Array[PackedVector3Array] = []
	Terminal.Drives.new().rebuild(port.town, arrivals, exits)
	return exits


func _run() -> void:
	var game := _open_company()
	var sim := game.sim
	var port := _port(sim)
	if not port or not port.town.exit_connector:
		check(false, "Tern Island must have the exit enabled")
		game.free()
		finish()
		return
	_check_pavement(game.builder, port.town)
	_empty_queues(sim)
	var car := VehicleFactory.from_parts(true, "tractor_day", 0, "trailer_van", 0)
	car.road_traffic = sim.road_traffic
	sim.traffic.add_child(car)
	var patches := _patches(car)
	var drives := _routes(port)
	_check_routes(port, drives)
	var route: PackedVector3Array = drives[1 if bypass else 0]
	_check_wheels(game.builder.grounding, route)
	car.position = route[0]
	var ahead := route[1] - route[0]
	car.rotation.y = atan2(ahead.x, ahead.z)
	car.straighten()
	car.drive(route, car.finish_road_exit)
	car.approach(port.town)
	var port_merge: bool = port.town.trial_merge
	var save_x := 1807. if bypass else 425.
	for tick in 400:
		if car.position.x > save_x:
			break
		car.advance_service(1. / 30.)
	check(car.position.x > save_x and car.tail_position().x < save_x, "Save during turn")
	var first := _tyres(car, patches)
	var saved := _save(sim)
	check(not saved.is_empty(), "Save company")
	var tail := car.tail_position()
	var cab := car.position
	for tick in 30:
		car.advance_service(1. / 30.)
	var later := _tyres(car, patches)
	var expected := car.position
	var expected_tail := car.tail_position()
	game.free()
	RegionEntryState.pending_save = {"snapshot": saved}
	var reopened := _open_company()
	if not reopened.sim:
		check(false, "Scene Continue")
	else:
		var restored := _port(reopened.sim)
		check(_routes(restored) == drives, "Same exit routes")
		check(_save(reopened.sim) == saved, "Identical company")
		var traffic := reopened.sim.traffic.get_children()
		check(traffic.size() == 1, "One active truck")
		if traffic.size() == 1:
			var truck: Vehicle = traffic[0]
			_check_pose(truck, patches, first, "before the first tick")
			check(truck.trial_merge == port_merge, "Restore the same terminal driving rules")
			check(truck.position.distance_to(cab) < .001, "Cab restored")
			check(truck.tail_position().distance_to(tail) < .001, "Trailer restored")
			for tick in 30:
				truck.advance_service(1. / 30.)
			_check_pose(truck, patches, later, "after one second")
			check(truck.position.distance_to(expected) < .001, "Cab follows same turn")
			check(
				truck.tail_position().distance_to(expected_tail) < .001, "Trailer follows same turn"
			)
	reopened.free()
	finish()


## Read the full mesh before grounding separates the tandem from the trailer.
func _patches(car: Vehicle) -> Array[PackedVector3Array]:
	var result: Array[PackedVector3Array] = []
	for body: MeshInstance3D in [car.get_child(0), car.trailer.get_child(0)]:
		var points := preload("res://tools/tyre_samples.gd").patches(body.mesh)
		check(not points.is_empty(), "Exercise actual tyre vertices")
		result.append(points)
	return result


func _tyres(car: Vehicle, patches: Array[PackedVector3Array]) -> PackedVector3Array:
	var result := PackedVector3Array()
	var bodies: Array[Node3D] = [car.get_child(0), car.trailer.get_child(0)]
	for i in bodies.size():
		var bogie := bodies[i].get_node_or_null("Bogie") as Node3D
		var pose := bogie.global_transform if bogie else bodies[i].global_transform
		result.append_array(pose * patches[i])
	return result


func _check_pose(
	car: Vehicle, patches: Array[PackedVector3Array], expected: PackedVector3Array, phase: String
) -> void:
	var actual := _tyres(car, patches)
	var worst := 0.
	for i in actual.size():
		worst = maxf(worst, actual[i].distance_to(expected[i]))
	print("Tyres ", phase, " ", actual.size(), " max change ", worst)
	check(worst < .001, "Continue keeps cab and tandem wheel positions " + phase)


func _check_routes(port: Terminal, drives: Array[PackedVector3Array]) -> void:
	var connector := port.town.exit_connector
	port.town.exit_connector = null
	var previous := _routes(port)
	port.town.exit_connector = connector
	check(drives.size() == previous.size(), "No exits removed")
	var changed: Array[int] = []
	for i in drives.size():
		check(drives[i][-1] == previous[i][-1], "Keep destination %d" % i)
		if drives[i] != previous[i]:
			changed.append(i)
			check(drives[i].slice(1, connector.line.size() + 1) == connector.line, "Shared turn")
	check(changed == ([1, 4, 5, 9] if bypass else [0, 1, 2, 3, 10]), "Only the hairpin exits move")
	for i in range(1, connector.line.size()):
		var step: Vector3 = connector.line[i] - connector.line[i - 1]
		check(
			absf(step.y) <= MapGenerator.ROAD_GRADE_STEEP * Vector2(step.x, step.z).length(),
			"Exit grade"
		)


func _check_wheels(ground: RefCounted, route: PackedVector3Array) -> void:
	var samples := 0
	var misses := 0
	var worst := 0.
	for cab in VehicleSpec.TRACTORS:
		for tow in VehicleSpec.TRAILERS:
			var car := VehicleFactory.from_parts(true, cab, 0, tow, 0)
			root.add_child(car)
			car.position = route[0]
			var ahead := route[1] - route[0]
			car.rotation.y = atan2(ahead.x, ahead.z)
			car.straighten()
			car.drive(route.slice(0, 33))
			var patches := _patches(car)
			var before := samples
			for tick in 900:
				if (
					car.path.is_empty()
					or (car.position.z > -600. if bypass else car.position.x > 500.)
				):
					break
				car.advance_service(1. / 30.)
				ground.fit(car, car.get_child(0))
				for p in _tyres(car, patches):
					if bypass and (p.x < 1784. or p.z > -612.):
						continue
					if not bypass and (p.x < 396. or p.x > 472.):
						continue
					samples += 1
					var height: float = ground.surface.height(p)
					if not is_finite(height):
						misses += 1
					else:
						worst = maxf(worst, absf(p.y - height))
			check(
				samples > before and (car.position.z > -610. if bypass else car.position.x > 490.),
				"Cross merge with " + cab + " and " + tow
			)
			car.free()
	print("Tern tyre samples ", samples, " missed ", misses, " worst ", worst)
	check(misses == 0 and worst <= .08, "All tyres supported through the merge")


## Sample the rendered triangles. Simulation heights alone miss grass above asphalt.
func _check_pavement(builder: WorldBuilder, town: MapData.Town) -> void:
	const Surface = preload("res://scripts/world/road_surface.gd")
	var ground := Surface.new()
	var road := Surface.new()
	var centre: Vector3 = town.exit_connector.line[10] if bypass else town.street_plan.nodes[16]
	for child in builder.root.get_children():
		if (
			child is MeshInstance3D
			and child.name.begins_with("Terrain_")
			and child.mesh
			and (child.global_transform * child.get_aabb()).grow(80.).has_point(centre)
		):
			ground.add(child.global_transform * child.mesh.get_faces())
	if bypass:
		for child in builder.root.get_children():
			if child is MeshInstance3D and child.name.begins_with("ExitConnector"):
				road.add(child.global_transform * child.mesh.get_faces())
		for p: Vector3 in town.exit_connector.line:
			for offset in range(-8, 9):
				var sample := p + Vector3.RIGHT * (.25 * offset)
				var pavement := road.height(sample)
				var terrain := ground.height(sample)
				check(
					is_finite(pavement) and is_finite(terrain) and terrain < pavement,
					"Clear exit at %s" % sample
				)
		return
	for index in [8, 16]:
		var entry: Array = builder.junction_nodes[Vector2i(town.id, index)]
		var junction: MeshInstance3D = entry[0]
		check(junction.visible, "Hillside junction is open")
		road.add(junction.mesh.get_faces())
		for edge: int in entry[1]:
			var street: Node3D = builder.street_nodes.get(Vector2i(town.id, edge))
			if street and street.visible:
				var lane: MeshInstance3D = street.get_node("Road")
				road.add(lane.mesh.get_faces())
	for spot in [Vector3(359, 10, -1380), Vector3(324, 6, -1351)]:
		var worst := -INF
		var samples := 0
		for j in range(-40, 41):
			for i in range(-40, 41):
				var p: Vector3 = spot + Vector3(i * .25, 0, j * .25)
				var pavement := road.height(p)
				var grass := ground.height(p)
				if is_finite(pavement) and is_finite(grass):
					samples += 1
					worst = maxf(worst, grass - pavement)
		print("Tern pavement ", spot, " samples ", samples, " worst cover ", worst)
		check(samples > 2000 and worst < 0., "Clear pavement at %s" % spot)
