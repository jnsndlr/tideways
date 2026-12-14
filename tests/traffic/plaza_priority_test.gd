extends "res://tests/rule_test_case.gd"
## Simultaneous stop-line arrivals must give the same stream the crossing.
const Plan = preload("res://scripts/map/terminal_junction.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	for reverse in [false, true]:
		for outbound_first in [false, true]:
			for compact in [false, true]:
				exercise(reverse, outbound_first, compact)
	finish()


func exercise(reverse: bool, outbound_first: bool, compact: bool) -> void:
	var site := MapData.Town.new()
	var plan := Plan.new()
	plan.square_frame = Transform3D.IDENTITY
	plan.depth = 12 if compact else 26
	plan.compact = compact
	plan.apron = Plan.Apron.new(plan.depth, 36, Plan.standard_gates(), compact)
	site.plaza = plan
	var traffic := RoadTraffic.new()
	var incoming := VehicleFactory.from_parts(true, "tractor_classic", 1, "trailer_carhauler", 1)
	var outgoing := VehicleFactory.from_parts(false, "sedan_modern", 3)
	var frame := Node3D.new()
	root.add_child(frame)
	for car: Vehicle in [outgoing, incoming] if reverse else [incoming, outgoing]:
		car.road_traffic = traffic
		frame.add_child(car)
		var inbound := car == incoming
		var axis := Vector3.RIGHT if inbound else Vector3.BACK
		var stop: float = (25.0 if compact else 21.0) if inbound else plan.apron.stop
		car.position = axis * (stop + car.center_offset + car.length * .5)
		car.rotation.y = atan2(-axis.x, -axis.z)
		car.straighten()
		car.drive(
			PackedVector3Array([-axis * 100]), Callable() if inbound else car.finish_road_exit
		)
		car.approach(site)
		car.entering_lot = inbound
	var a := incoming.position
	incoming.advance_service(0.0)
	outgoing.advance_service(0.0)
	check(incoming.position == a, "Paused traffic stays at the line")
	var b := outgoing.position
	for car: Vehicle in [outgoing, incoming] if outbound_first else [incoming, outgoing]:
		car.advance_service(.01)
	check(
		incoming.position == a and outgoing.position != b,
		"An exit wins a simultaneous arrival in either order"
	)
	var saved := VehicleMotionSnapshot.capture(outgoing)
	outgoing.free()
	var resumed := VehicleFactory.from_parts(false, "sedan_modern", 3)
	check(VehicleMotionSnapshot.restore(saved, resumed), "Restore the exit inside the crossing")
	resumed.resume_drive(resumed.finish_road_exit)
	resumed.approach(site)
	resumed.road_traffic = traffic
	frame.add_child(resumed)
	incoming.advance_service(.01)
	check(incoming.position == a, "The restored exit still holds the crossing")
	if reverse:
		resumed.drive(PackedVector3Array([Vector3(0, 0, 100)]))
	else:
		resumed.free()
	incoming.advance_service(.01)
	check(incoming.position != a, "Removing the exit releases the waiting truck")
	frame.free()
