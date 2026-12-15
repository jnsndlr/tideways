extends "res://tests/rule_test_case.gd"
## Bramble Bay inbound legs around seed 123 frame 5254. The first
## driver doubles back across the straight on the way to a different gate.

const Samples = preload("res://tests/traffic/vehicle_contact_samples.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	for lead in ["truck_tank", "pickup_trail"]:
		for reverse in [false, true]:
			exercise(lead, reverse)
	finish()


func exercise(lead: String, reverse: bool) -> void:
	var frame := Node3D.new()
	root.add_child(frame)
	if reverse:
		frame.rotation.y = 0.7
	var traffic := RoadTraffic.new()
	var first := VehicleFactory.from_parts(lead == "truck_tank", lead, 0)
	var second := VehicleFactory.from_parts(
		false, "pickup_fullsize" if lead == "truck_tank" else "suv_offroad", 0
	)
	var order := [second, first] if reverse else [first, second]
	for car: Vehicle in order:
		car.road_traffic = traffic
		frame.add_child(car)
		car.position = (
			Vector3(-462.21, 9.23, -281.34) if car == first else Vector3(-451.23, 10, -285.2)
		)
		car.rotation.y = atan2(-.95, .316)
		var path := PackedVector3Array(
			[
				Vector3(-463.03, 9.18, -281.07),
				Vector3(-472.51, 9, -278.14),
				Vector3(-469.67, 9, -276.94)
			]
		)
		if car == first:
			path.append_array(
				PackedVector3Array(
					[
						Vector3(-459.92, 9, -284.21),
						Vector3(-464.49, 9, -293.10),
						Vector3(-471.75, 9, -294.76)
					]
				)
			)
		else:
			path.append_array(
				PackedVector3Array([Vector3(-475.16, 9, -287.61), Vector3(-487.23, 9, -286.80)])
			)
		car.drive(path)
		car.entering_lot = true
	var hits := 0
	var held := false
	for tick in 100:
		var before := second.position
		for car: Vehicle in order:
			if car.path.size() > 0:
				car.advance_service(1.0 / 30.0)
		if Samples.surfaces_intersect(first, second):
			hits += 1
		if not second.path.is_empty() and before == second.position:
			held = true
	check(held, "The follower yields before the return turn")
	check(hits == 0, "Both bodies clear through the " + lead + " turn")
	check(first.path.is_empty() and second.path.is_empty(), "Both drivers clear the turn")
	frame.free()
