extends "res://tests/support/company_snapshot_case.gd"
## Gull Rock, seed 777. The sedan can cross the departure lane in the
## same tick it finishes turning. Save before it commits to the crossing.
const Contacts = preload("res://tests/traffic/vehicle_contact_samples.gd")


func _initialize() -> void:
	run.call_deferred()


func network() -> Simulation:
	var region := TinyRegion.build()
	var site := region.map.towns[0]
	site.trial_exit_bends = true
	site.trial_gate_yield = true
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
	truck.position = Vector3(.56343, 3.6, -154.3115)
	truck.rotation.y = atan2(.425, .905)
	truck.speed = 20.
	truck.drive(PackedVector3Array([Vector3(33, 3.6, -85.24)]), truck.finish_road_exit)
	truck.approach(port.town)
	var lane: TerminalLane = port.lanes[sedan.dest][0]
	lane.reserve_arrival(sedan.get_instance_id(), sedan.slots, false)
	port.depart_for_lot(
		sedan,
		lane,
		PackedVector3Array(
			[
				Vector3(24.4586, 3.6, -114.7159),
				Vector3(15.10712, 3.6, -134.6315),
				Vector3(14.08704, 3.6, -136.8039),
				Vector3(-23.05, 3.6, -122.02)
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
	var stop := sedan.position
	var copy := CompanySnapshot.restore(_save(live), network, VehicleFactory.from_parts)
	check(copy != null, "Reopen at the booth crossing")
	if copy:
		var restored := copy.traffic.get_children()
		check(restored.size() == 2, "Both vehicles reopen")
		if restored.size() == 2:
			for tick in int(fps * .45):
				advance(pair, reverse, dt)
				advance(restored, reverse, dt)
				if tick == 0:
					check(sedan.position.is_equal_approx(stop), "Wait before crossing")
				for i in 2:
					check(
						pair[i].position.distance_to(restored[i].position) < .001,
						"Same motion after Continue"
					)
			check(
				sedan.position.x < 9 and truck.position.z > -131, "Both drivers clear the crossing"
			)
		copy.free()
	live.free()


func advance(pair: Array, reverse: bool, dt: float) -> void:
	for i in [1, 0] if reverse else [0, 1]:
		pair[i].advance_service(dt)
		check(not Contacts.surfaces_intersect(pair[0], pair[1]), "Both drivers remain clear")
