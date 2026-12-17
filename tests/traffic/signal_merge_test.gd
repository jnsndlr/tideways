extends "res://tests/rule_test_case.gd"
## Seed 777. Minivan behind a dump trailer (1524) and a pickup
## already entering the lane in front of a refrigerated trailer (2492).
const Samples = preload("res://tests/traffic/vehicle_contact_samples.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for fps in [30, 60]:
		for reverse in [false, true]:
			for pickup in [false, true]:
				_compare(fps, reverse, pickup)
	_check_feeder()
	finish()


func _compare(fps: int, reverse: bool, pickup: bool) -> void:
	var sim := Simulation.new(Callable())
	var port := Terminal.new()
	port.sim = sim
	port.town = MapData.Town.new()
	port.town.key = "feeder"
	port.town.trial_signal = true
	port.town.trial_inbound_merge = true
	sim.road_traffic.register_signal(port)
	var frame := Node3D.new()
	root.add_child(frame)
	var van := VehicleFactory.from_parts(false, "pickup_princess" if pickup else "minivan_boxy", 0)
	var rig := VehicleFactory.from_parts(
		true, "tractor_day", 0, "trailer_reefer" if pickup else "trailer_dump", 0
	)
	rig.speed = 20.
	van.position = Vector3(-1869.087, 9.333286, -1501.389)
	rig.position = Vector3(-1867.92, 9.991135, -1526.309)
	van.path = PackedVector3Array(
		[
			Vector3(-1863.906, 9.268136, -1504.4),
			Vector3(-1858.758, 9.205778, -1507.228),
			Vector3(-1852.134, 9.145669, -1510.656),
		]
	)
	rig.path = PackedVector3Array(
		[
			Vector3(-1859.862, 9.546161, -1518.759),
			Vector3(-1855.601, 9.216006, -1514.766),
			Vector3(-1854.18, 9.174656, -1513.436),
		]
	)
	if pickup:
		van.position = Vector3(-1859.473, 9.214439, -1506.835)
		van.path = van.path.slice(1)
		rig.position = Vector3(-1869.863, 10.09841, -1528.129)
	var start := van.position
	for car: Vehicle in [van, rig]:
		(
			car
			. path
			. append_array(
				PackedVector3Array(
					[
						Vector3(-1851.346, 8.943939, -1510.78),
						Vector3(-1814.09, 3.954585, -1475.873),
						Vector3(-1812.663, 3.790862, -1474.535),
						Vector3(-1811.232, 3.681773, -1473.195),
					]
				)
			)
		)
		car.road_traffic = sim.road_traffic
		var heading := car.path[0] - car.position
		car.rotation.y = atan2(heading.x, heading.z)
		car.straighten()
		car.approach(port.town, true)
		car.entering_lot = true
		frame.add_child(car)
	var hits := 0
	for tick in int(.8 * fps):
		for car: Vehicle in [rig, van] if reverse else [van, rig]:
			car.advance_service(4. / fps)
		if Samples.surfaces_intersect(van, rig):
			hits += 1
	check(hits == 0, "Trailer clears %s at %d FPS, reverse %s" % [van.model, fps, reverse])
	check(van.position.distance_to(start) > 25., "Side street clears the merge")
	check(rig.position.z > -1505., "Rig proceeds past the merge")
	frame.free()
	port.free()
	sim.free()


## Two streets converging above the terminal. The right-side offset loops
## through the main lane before returning to it on the frame 1443 approach.
func _check_feeder() -> void:
	var town := MapData.Town.new()
	town.trial_signal = true
	var car := VehicleFactory.from_parts(false, "sedan_boxy", 0)
	var route := PackedVector3Array(
		[
			Vector3(-2052.155, 15.22654, -1447.135),
			Vector3(-2063.732, 17.12065, -1458.149),
			Vector3(-2064.569, 17.30001, -1456.99),
			Vector3(-2064.739, 17.27234, -1455.494),
			Vector3(-2062.772, 17.16362, -1455.598),
			Vector3(-2035.218, 14.66288, -1457.108),
			Vector3(-2019.469, 13.63889, -1458.117),
			Vector3(-1993.88, 11.64577, -1460.223),
		]
	)
	var admissions := preload("res://scripts/sim/plaza_admissions.gd").new()
	admissions.start_arrival(town, car, route, Callable())
	for point in car.path:
		check(point.x > -2062., "Stay on the near side of the crossing")
	check(car.path[-1] == route[-1], "Keep the assigned destination")
	var original := Vehicle.StreetTurn.rounded(route[0], route, Vehicle.TURN_RADIUS)
	var distance := RoadGeometry.length_of(car.path) + car.delay * car.speed
	check(is_equal_approx(distance, RoadGeometry.length_of(original)), "Preserve driving time")
	car.free()
