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
