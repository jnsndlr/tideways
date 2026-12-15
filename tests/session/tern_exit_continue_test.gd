extends "res://tests/support/company_snapshot_case.gd"


func _initialize() -> void:
	_run.call_deferred()


func _open_company() -> WorldSession:
	RegionEntryState.prepare_sandbox(123)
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
	_empty_queues(sim)
	var car := VehicleFactory.from_parts(true, "tractor_day", 0, "trailer_van", 0)
	car.road_traffic = sim.road_traffic
	sim.traffic.add_child(car)
	var drives := _routes(port)
	_check_routes(port, drives)
	var route: PackedVector3Array = drives[0]
	_check_wheels(game.builder.grounding, route)
	car.position = route[0]
	var ahead := route[1] - route[0]
	car.rotation.y = atan2(ahead.x, ahead.z)
	car.straighten()
	car.drive(route, car.finish_road_exit)
	car.approach(port.town)
	var port_merge: bool = port.town.trial_merge
	for tick in 400:
		if car.position.x > 425.:
			break
		car.advance_service(1. / 30.)
	check(car.position.x > 425. and car.tail_position().x < 425., "Save during turn")
	var saved := _save(sim)
	check(not saved.is_empty(), "Save company")
	var tail := car.tail_position()
	var cab := car.position
	for tick in 30:
		car.advance_service(1. / 30.)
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
			check(truck.trial_merge == port_merge, "Restore the same terminal driving rules")
			check(truck.position.distance_to(cab) < .001, "Cab restored")
			check(truck.tail_position().distance_to(tail) < .001, "Trailer restored")
			for tick in 30:
				truck.advance_service(1. / 30.)
			check(truck.position.distance_to(expected) < .001, "Cab follows same turn")
			check(
				truck.tail_position().distance_to(expected_tail) < .001, "Trailer follows same turn"
			)
	reopened.free()
	finish()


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
	check(changed == [0, 1, 2, 3, 10], "Only the hairpin exits move")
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
			var tyres := {}
			for body: MeshInstance3D in [car.get_child(0), car.trailer.get_child(0)]:
				tyres[body] = preload("res://tools/tyre_samples.gd").patches(body.mesh)
			var before := samples
			for tick in 900:
				if car.path.is_empty() or car.position.x > 500.:
					break
				car.advance_service(1. / 30.)
				ground.fit(car, car.get_child(0))
				for body: MeshInstance3D in tyres:
					var bogie := body.get_node_or_null("Bogie") as Node3D
					var pose := bogie.global_transform if bogie else body.global_transform
					for point: Vector3 in tyres[body]:
						var p := pose * point
						if p.x < 396. or p.x > 472.:
							continue
						samples += 1
						var height: float = ground.surface.height(p)
						if not is_finite(height):
							misses += 1
						else:
							worst = maxf(worst, absf(p.y - height))
			check(
				samples > before and car.position.x > 490.,
				"Cross merge with " + cab + " and " + tow
			)
			car.free()
	print("Tern tyre samples ", samples, " missed ", misses, " worst ", worst)
	check(misses == 0 and worst <= .20, "All tyres supported through the merge")
