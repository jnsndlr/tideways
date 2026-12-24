extends "res://tests/support/company_snapshot_case.gd"
## A freight reservation survives Continue even before the truck joins the visible road.
const Plan = preload("res://scripts/map/terminal_junction.gd")


func _initialize() -> void:
	_run.call_deferred()


func _network() -> Simulation:
	var region := TinyRegion.build()
	var town := region.map.towns[0]
	town.plaza = Plan.new()
	town.plaza.build_for_town(town)
	town.freight_entry = preload("res://scripts/map/freight_entry.gd").new(town, Vector3.ZERO)
	return region.start(root)


func _turn_network() -> Simulation:
	var sim := _network()
	sim.terminals[0].town.trial_trim_approach = true
	return sim


func _turn_wait() -> void:
	var live := _turn_network()
	_empty_queues(live)
	var port: Terminal = live.terminals[0]
	var car := VehicleFactory.from_parts(false, "sedan_boxy", 0)
	car.road_traffic = live.road_traffic
	live.traffic.add_child(car)
	car.dest = port.lane_keys()[0]
	for index in port.admissions.paths.size():
		port.admissions.turn_distance[index] = car.speed * .15
	check(port.admissions.request(port, car, 0), "Reserve the turn")
	car.advance_service(.1)
	check(car.pending_entry and is_equal_approx(car.delay, .05), "Wait before entering")
	var saved := _save(live)
	var fresh := CompanySnapshot.restore(saved, _turn_network, VehicleFactory.from_parts)
	check(fresh != null, "Continue while waiting for the turn")
	if fresh:
		check(_save(fresh) == saved, "Same reserved turn")
		for sim in [live, fresh]:
			var driver: Vehicle = sim.traffic.get_child(0)
			var start := driver.position
			driver.advance_service(.1)
			check(driver.visible and not driver.pending_entry, "Enter once")
			check(
				absf(start.distance_to(driver.position) - driver.speed * .05) < .001,
				"Only drive for remaining time"
			)
		check(_save(live) == _save(fresh), "Identical position after release")
		fresh.free()
	live.free()


func _occupied_entry() -> void:
	var live := _turn_network()
	_empty_queues(live)
	var port: Terminal = live.terminals[0]
	var blocker := VehicleFactory.from_parts(false, "sedan_boxy", 0)
	blocker.road_traffic = live.road_traffic
	live.traffic.add_child(blocker)
	blocker.position = port.admissions.paths[0][0]
	blocker.drive(PackedVector3Array([blocker.position + Vector3.BACK * 50.]))
	var car := VehicleFactory.from_parts(false, "sedan_luxury", 0)
	car.road_traffic = live.road_traffic
	live.traffic.add_child(car)
	car.dest = port.lane_keys()[0]
	for i in port.admissions.paths.size():
		port.admissions.turn_distance[i] = car.speed * .05
	check(port.admissions.request(port, car, 0), "Keep demand at an occupied street entrance")
	car.advance_service(.1)
	check(car.pending_entry and not car.visible and car.delay == 0., "Wait off road until clear")
	blocker.free()
	var saved := _save(live)
	var fresh := CompanySnapshot.restore(saved, _turn_network, VehicleFactory.from_parts)
	check(fresh != null, "Continue with an occupied entry reservation")
	if fresh:
		for sim in [live, fresh]:
			var driver: Vehicle = sim.traffic.get_child(0)
			driver.advance_service(.1)
			check(driver.visible and not driver.pending_entry, "Release the waiting sedan")
		check(_save(live) == _save(fresh), "Same lane and position after Continue")
		fresh.free()
	live.free()


func _run() -> void:
	_fork_departure()
	_fork_turn(false)
	_fork_turn(true)
	_occupied_entry()
	_turn_wait()
	var live := _network()
	_empty_queues(live)
	var port: Terminal = live.terminals[0]
	# The same sharp turn feeds every reader. Drive the production admission
	# path, including the travel time to the covered entrance.
	var paths := port.admissions.paths
	paths.clear()
	for gate in port.town.plaza.gates:
		paths.append(
			PackedVector3Array(
				[
					Vector3.LEFT * 80,
					Vector3.LEFT * 4,
					Vector3.ZERO,
					Vector3.FORWARD * 5,
					Vector3.FORWARD * 80,
					port.lot_point(gate, Layout.LOT_BACK)
				]
			)
		)
	port.admissions.street_count = paths.size()
	var rig := VehicleFactory.from_parts(true, "tractor_classic", 1, "trailer_carhauler", 1)
	rig.road_traffic = live.road_traffic
	live.traffic.add_child(rig)
	rig.dest = port.lane_keys()[0]
	check(port.admissions.request(port, rig, 0), "Accept articulated delivery")
	check(rig.pending_entry and rig.delay > .5, "Preserve upstream travel time")
	live.process_mode = Node.PROCESS_MODE_DISABLED
	var lights := NightLights.new()
	root.add_child(lights)
	var cycle := DayCycle.new()
	var camera := CameraRig.new()
	var fixed := MeshInstance3D.new()
	lights.setup(live, camera, cycle, fixed, [])
	cycle.night = 1.
	await process_frame
	await process_frame
	check(fixed.visible, "Night lights are active")
	check(lights.get_child_count() == 0, "No floating lights while the rig waits off road")
	var spawn := rig.position
	var travel := rig.delay
	rig.advance_service(.5)
	var saved := _save(live)
	var fresh := CompanySnapshot.restore(saved, _network, VehicleFactory.from_parts)
	check(fresh != null, "Continue with truck en route")
	if fresh:
		check(_save(fresh) == saved, "One reservation and same remaining time")
		for sim in [live, fresh]:
			var truck: Vehicle = sim.traffic.get_child(0)
			check(
				truck.pending_entry and not truck.visible and truck not in sim.moving_vehicles,
				"No phantom truck"
			)
			var car := VehicleFactory.from_parts(false, "sedan_boxy", 0)
			car.road_traffic = sim.road_traffic
			sim.traffic.add_child(car)
			car.position = spawn
			car.drive(PackedVector3Array([spawn + Vector3.BACK * 50.]))
			for tick in ceili(travel * 10) + 2:
				truck.advance_service(.1)
			check(truck.pending_entry, "Occupied entrance stays blocked")
			car.free()
			truck.advance_service(.1)
			check(
				truck.visible and not truck.pending_entry and truck in sim.moving_vehicles,
				"Release truck once"
			)
		check(_save(live) == _save(fresh), "Identical release")
		fresh.free()
		await process_frame
		var expected := [
			RoadVehicleModel.lights(rig.model), RoadVehicleModel.lights(rig.trailer_model)
		]
		for lamp: MultiMeshInstance3D in lights.get_children():
			check(lamp.visible and lamp.multimesh.visible_instance_count == 1, "One lit instance")
			expected.erase(lamp.multimesh.mesh)
		check(expected.is_empty(), "Both cab and trailer lights appear on release")
	lights.free()
	cycle.free()
	camera.free()
	fixed.free()
	live.free()
	finish()


func _fork_network() -> Simulation:
	var region := TinyRegion.build()
	region.map.towns[0].freight_feed = PackedVector3Array([Vector3.ZERO, Vector3.FORWARD * 64.])
	return region.start(root)


func _fork_turn(occupied: bool) -> void:
	var live := _fork_network()
	live.process_mode = Node.PROCESS_MODE_DISABLED
	_empty_queues(live)
	var port: Terminal = live.terminals[0]
	var rig := VehicleFactory.from_parts(true, "tractor_aero", 0, "trailer_container", 0)
	rig.road_traffic = live.road_traffic
	live.traffic.add_child(rig)
	rig.dest = port.lane_keys()[0]
	var lane: TerminalLane = port.lanes[rig.dest][0]
	var line := PackedVector3Array(
		[
			Vector3.ZERO,
			Vector3.RIGHT * 12,
			Vector3.RIGHT * 24,
			Vector3.RIGHT * 60,
			port.lot_point(lane.v, Layout.LOT_BACK)
		]
	)
	lane.reserve_arrival(rig.get_instance_id(), rig.slots, false)
	var blocker: Vehicle
	if occupied:
		blocker = VehicleFactory.from_parts(false, "sedan_boxy", 0)
		blocker.road_traffic = live.road_traffic
		live.traffic.add_child(blocker)
		blocker.position = Terminal.Drives.freight_approach(port.town.freight_feed, line)[0]
		blocker.drive(PackedVector3Array([blocker.position + Vector3.BACK * 50.]))
	port.depart_for_lot(rig, lane, line)
	if occupied:
		check(rig.pending_entry and not rig.visible, "Hold rig until the arm clears")
		blocker.free()
		var waiting := _save(live)
		var resumed := CompanySnapshot.restore(waiting, _fork_network, VehicleFactory.from_parts)
		check(resumed != null, "Continue at occupied arm")
		if resumed:
			check(_save(resumed) == waiting, "Keep one waiting reservation")
			resumed.free()
		rig.advance_service(.1)
	check(
		(
			rig.visible
			and not rig.pending_entry
			and is_equal_approx(rig.position.z, -32. + (rig.speed * .1 if occupied else 0.))
		),
		"Enter on the paved arm"
	)
	check(Terminal.Drives.freight_approach(PackedVector3Array(), line) == line, "Ordinary road")
	var other := line.slice(1)
	check(
		Terminal.Drives.freight_approach(port.town.freight_feed, other) == other, "Unrelated origin"
	)
	for tick in 12:
		rig.advance_service(.1)
	var saved := _save(live)
	var fresh := CompanySnapshot.restore(saved, _fork_network, VehicleFactory.from_parts)
	check(fresh != null, "Continue on the paved approach")
	if fresh:
		check(_save(fresh) == saved, "Preserve the moving truck and lane")
		for sim in [live, fresh]:
			var driver: Vehicle = sim.traffic.get_child(0)
			for tick in 24:
				driver.advance_service(.1)
			check(
				driver.position.x > 10. and sim.moving_vehicles.count(driver) == 1,
				"Clear fork once"
			)
		check(_save(fresh) == _save(live), "Resume the same truck on the same route")
		fresh.free()
	live.free()


func _fork_departure() -> void:
	var town := MapData.Town.new()
	town.road_main_a = PackedVector3Array([Vector3.LEFT * 80., Vector3.LEFT * 60.])
	town.road_main_b = PackedVector3Array([Vector3.LEFT * 60., Vector3.ZERO])
	var exits: Array[PackedVector3Array] = []
	var arrivals: Array[PackedVector3Array] = []
	var drives := Terminal.Drives.new()
	drives.rebuild(town, arrivals, exits)
	var original := exits[0]
	check(original[-1].length() < 3., "Control road ends at the fork")
	town.freight_feed = PackedVector3Array([Vector3.ZERO, Vector3.BACK * 80.])
	drives.rebuild(town, arrivals, exits)
	check(
		exits[0][-1].distance_to(town.freight_feed[-1]) < 3.,
		"Keep the outbound vehicle through the entire pass"
	)
	var junction := exits[0][1]
	check(junction.x < -3. and junction.z > 3., "Right turn hugs both lanes")
	var delivery := Terminal.Drives.freight_approach(
		town.freight_feed, PackedVector3Array([Vector3.ZERO, Vector3.LEFT * 60.])
	)
	check(is_equal_approx(delivery[0].z, 48.), "Leave trailer room at the far end")
	town.freight_feed[0] = Vector3.RIGHT * 20.
	drives.rebuild(town, arrivals, exits)
	check(exits[0] == original, "Do not extend an unrelated route")
