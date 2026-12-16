extends "res://tests/support/company_snapshot_case.gd"
## Opposing drivers at the seed 777 Gull Rock bend.
const Contacts = preload("res://tests/traffic/vehicle_contact_samples.gd")


func _initialize() -> void:
	run.call_deferred()


func network() -> Simulation:
	var region := TinyRegion.build()
	var site := region.map.towns[0]
	site.trial_exit_bends = true
	site.trial_exit_fold = true
	site.trial_inbound_merge = true
	site.trial_trim_fold = true
	return region.start(root)


func run() -> void:
	_check_swing()
	_check_yield()
	for reverse in [false, true]:
		for fps in [30, 60]:
			replay(reverse, fps)
	finish()


func replay(reverse: bool, fps: int) -> void:
	var live := network()
	_empty_queues(live)
	var port: Terminal = live.terminals[0]
	var truck := VehicleFactory.from_parts(true, "truck_box", 0)
	var sedan := VehicleFactory.from_parts(false, "sedan_boxy", 0)
	for car: Vehicle in [truck, sedan]:
		car.road_traffic = live.road_traffic
		live.traffic.add_child(car)
		car.dest = port.lane_keys()[0]
	sedan.position = Vector3(20.6, 6.4, -81)
	sedan.rotation.y = -.033
	sedan.speed = 24.
	sedan.drive(
		PackedVector3Array(
			[Vector3(20., 8.6, -58.), Vector3(28., 8.7, -56.), Vector3(90., 10., -40.)]
		),
		sedan.finish_road_exit
	)
	sedan.approach(port.town)
	var lane: TerminalLane = port.lanes[truck.dest][0]
	lane.reserve_arrival(truck.get_instance_id(), truck.slots, false)
	port.depart_for_lot(
		truck,
		lane,
		PackedVector3Array(
			[
				Vector3(50., 9., -57.),
				Vector3(26., 8.6, -62.),
				Vector3(27., 4., -105.),
				Vector3(27., 4., -120.),
				Vector3(27., 4., -140.)
			]
		)
	)
	var pair := live.traffic.get_children()
	var dt := 4. / fps
	var waiting := false
	for tick in int(fps * .3):
		var previous := sedan.position
		advance(pair, reverse, dt)
		if previous.is_equal_approx(sedan.position):
			waiting = true
			break
	check(waiting and sedan.path.size() > 1, "Wait before entering the crossing")
	var copy := CompanySnapshot.restore(_save(live), network, VehicleFactory.from_parts)
	check(copy != null, "Reopen at the street bend")
	if copy:
		var restored := copy.traffic.get_children()
		check(restored.size() == 2, "Both vehicles reopen")
		if restored.size() == 2:
			for tick in int(fps * .65):
				advance(pair, reverse, dt)
				advance(restored, reverse, dt)

				for i in 2:
					check(
						pair[i].position.distance_to(restored[i].position) < .001,
						"Same motion after Continue"
					)
			check(
				sedan.position.x > 32 and truck.position.z < -74, "Both drivers clear the crossing"
			)
		copy.free()
	live.free()


func advance(pair: Array, reverse: bool, dt: float) -> void:
	for i in [1, 0] if reverse else [0, 1]:
		pair[i].advance_service(dt)
		check(not Contacts.surfaces_intersect(pair[0], pair[1]), "Both drivers remain clear")


func _check_swing() -> void:
	const Turn = preload("res://scripts/sim/street_turn.gd")
	var path := PackedVector3Array(
		[
			Vector3(90, 0, -50),
			Vector3(40, 0, -50),
			Vector3(8, 0, -50),
			Vector3(0, 0, -50),
			Vector3(0, 0, -49),
			Vector3(0, 0, -48),
			Vector3(0, 0, -20),
			Vector3.ZERO
		]
	)
	var original := path.duplicate()
	var right := Turn.keep_right(original)
	Turn.allow_truck_swing(path, Vector3.ZERO)
	check(path[0] == original[0] and path[-1] == original[-1], "Keep both ends of the truck route")
	check(path[1].is_equal_approx(original[1].lerp(right[1], .35)), "Leave the uphill block alone")
	check(path[3].distance_to(original[3].lerp(right[3], .35)) > .2, "Ease the sharp inside turn")
	check(
		path[6].is_equal_approx(original[6].lerp(right[6], .35 * smoothstep(16., 32., 20.))),
		"Preserve the taper to the square"
	)


func _check_yield() -> void:
	const Priority = preload("res://scripts/sim/street_priority.gd")
	var car := VehicleFactory.from_parts(false, "suv_nineties", 0)
	var sedan := VehicleFactory.from_parts(false, "sedan_luxury", 0)
	var site := MapData.Town.new()
	site.street_plan = StreetPlan.new()
	site.street_plan.nodes = PackedVector3Array([Vector3.ZERO])
	site.trial_inbound_merge = true
	car.exit_site = site
	car.position = Vector3(-8, 0, 0)
	car.path = PackedVector3Array([Vector3(8, 0, 0)])
	sedan.position = Vector3(0, 0, -17)
	sedan.path = PackedVector3Array([Vector3(0, 0, 8)])
	check(is_inf(Priority.crossing_room(car, sedan)), "Ordinary crossing keeps existing order")
	site.trial_exit_fold = true
	check(
		is_zero_approx(Priority.crossing_room(car, sedan)),
		"Wait outside the opposing sedan's sweep"
	)
	sedan.position = Vector3(0, 0, 6)
	check(is_inf(Priority.crossing_room(car, sedan)), "Release after the sedan clears")
	car.free()
	sedan.free()
