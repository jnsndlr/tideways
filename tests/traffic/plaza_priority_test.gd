extends "res://tests/rule_test_case.gd"
## Simultaneous stop-line arrivals must give the same stream the crossing.
const Samples = preload("res://tests/traffic/vehicle_contact_samples.gd")
const Plan = preload("res://scripts/map/terminal_junction.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	_check_queue(false)
	_check_queue(true)
	for reverse in [false, true]:
		for model in ["suv_ev", "truck_box", "sedan_compact"]:
			_check_rigid_entry(model, reverse)
		for outbound_first in [false, true]:
			for compact in [false, true]:
				exercise(reverse, outbound_first, compact)
		for compact in [false, true]:
			for fps in [30, 60]:
				var live := check_tail(compact, reverse, fps, false)
				var restored := check_tail(compact, reverse, fps, true)
				check(live == restored, "Motion restore preserves the trailer release tick")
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


## A follower must never use deadlock recovery to drive through the
## vehicle waiting for a shared crossing, even after multiple timeouts.
func _check_queue(inbound: bool) -> void:
	var site := MapData.Town.new()
	var plan := Plan.new()
	site.plaza = plan
	plan.compact = true
	plan.depth = 26
	plan.square_frame = Transform3D.IDENTITY
	plan.apron = Plan.Apron.new(26, 36, Plan.standard_gates(), true)
	var traffic := RoadTraffic.new()
	var lead := VehicleFactory.from_parts(false, "sedan_exec", 0)
	var follower := VehicleFactory.from_parts(false, "sedan_modern", 0)
	for car: Vehicle in [lead, follower]:
		car.road_traffic = traffic
		root.add_child(car)
		car.position.z = 50 if car == lead else 62
		car.rotation.y = PI
		car.drive(
			PackedVector3Array([Vector3(0, 0, -40), Vector3(0, 0, -65)]),
			Callable() if inbound else car.finish_road_exit
		)
		car.approach(site)
		car.entering_lot = inbound
	if not inbound:
		follower.leader = lead
	for i in 300:
		follower.advance_service(1.0 / 30.0)
	check(
		follower.position.z >= lead.position.z + (follower.length + lead.length) * .5,
		"Queue without creeping through stopped traffic"
	)
	var before := follower.position.z
	for i in 15:
		lead.advance_service(1.0 / 30.0)
		follower.advance_service(1.0 / 30.0)
	check(follower.position.z < before, "Resume as the queue clears")
	follower.free()
	lead.free()


## Hold a long departure with the cab clear but its trailer still in the
## crossing. The incoming rig must wait through deadlock recovery, then move
## as soon as the rear is clear, regardless of the order drivers update.
func check_tail(compact: bool, reverse: bool, fps: int, reopen: bool) -> int:
	var site := MapData.Town.new()
	var plan := Plan.new()
	site.plaza = plan
	plan.square_frame = Transform3D.IDENTITY
	plan.depth = 12 if compact else 26
	plan.compact = compact
	plan.apron = Plan.Apron.new(plan.depth, 36, Plan.standard_gates(), compact)
	var traffic := RoadTraffic.new()
	var incoming := VehicleFactory.from_parts(true, "tractor_classic", 1, "trailer_carhauler", 1)
	var outgoing := VehicleFactory.from_parts(true, "tractor_day", 2, "trailer_container", 5)
	var frame := Node3D.new()
	root.add_child(frame)
	var order := [outgoing, incoming] if reverse else [incoming, outgoing]
	for car: Vehicle in order:
		car.road_traffic = traffic
		frame.add_child(car)
		var inbound := car == incoming
		var axis := Vector3.RIGHT if inbound else Vector3.BACK
		var stop := (25.0 if compact else 21.0) if inbound else -14.0
		car.position = axis * (stop + car.center_offset + car.length * .5)
		car.rotation.y = atan2(-axis.x, -axis.z)
		car.straighten()
		car.drive(
			PackedVector3Array([-axis * 150]), Callable() if inbound else car.finish_road_exit
		)
		car.approach(site)
		car.entering_lot = inbound
	var start := incoming.position
	var limit := -25.0 if compact else -6.0
	var dt := 1.0 / fps
	var label := "compact=%s reverse=%s fps=%d" % [compact, reverse, fps]
	check(outgoing.tail_position().z > 0, "Trailer spans crossing " + label)
	for i in fps * 6:
		incoming.advance_service(dt)
	check(incoming.position == start, "Held until tail clears " + label)
	if reopen:
		var previous := outgoing.tail_position()
		var saved := VehicleMotionSnapshot.capture(outgoing)
		var index := order.find(outgoing)
		outgoing.free()
		outgoing = VehicleFactory.from_parts(true, "tractor_day", 2, "trailer_container", 5)
		check(VehicleMotionSnapshot.restore(saved, outgoing), "Restore departing trailer")
		outgoing.resume_drive(outgoing.finish_road_exit)
		outgoing.approach(site)
		outgoing.road_traffic = traffic
		frame.add_child(outgoing)
		order[index] = outgoing
		check(previous.distance_to(outgoing.tail_position()) < .001, "Restore the trailer tail")
	var released := -1
	var hits := 0
	var clear_tick := -1
	for tick in fps * 4:
		for car: Vehicle in order:
			var held := outgoing.tail_position().z > limit
			if car == incoming and not held and clear_tick < 0:
				clear_tick = tick
			car.advance_service(dt)
			if car == incoming and released < 0 and incoming.position != start:
				check(not held, "Premature release " + label)
				released = tick
		if Samples.surfaces_intersect(outgoing, incoming):
			hits += 1
	check(released >= 0 and incoming.position.x < 0, "Release after clearance " + label)
	check(hits == 0, "No contact " + label)
	check(released == clear_tick, "Release on first clear update " + label)
	frame.free()
	return released


## Bramble Bay has one shared aisle. A rigid arrival reaches the left
## stop line while a departing vehicle is already inside the crossing.
func _check_rigid_entry(model: String, reverse: bool) -> void:
	var site := MapData.Town.new()
	var plan := Plan.new()
	site.plaza = plan
	plan.compact = true
	plan.depth = 12
	plan.square_frame = Transform3D.IDENTITY
	plan.apron = Plan.Apron.new(12, 36, Plan.standard_gates(), true)
	var traffic := RoadTraffic.new()
	var incoming := VehicleFactory.from_parts(model == "truck_box", model, 0)
	var outgoing := VehicleFactory.from_parts(false, "sedan_boxy", 0)
	var frame := Node3D.new()
	root.add_child(frame)
	for car: Vehicle in [incoming, outgoing]:
		frame.add_child(car)
		car.road_traffic = traffic
		if car == incoming:
			car.position.x = -26.0 - car.length * .5 - car.center_offset
			car.rotation.y = PI * .5
			car.drive(PackedVector3Array([Vector3(60, 0, 0)]))
		else:
			car.position.z = 17
			car.rotation.y = PI
			car.drive(PackedVector3Array([Vector3(0, 0, -80)]), car.finish_road_exit)
		car.approach(site)
		car.entering_lot = car == incoming
	var start := incoming.position.x
	for tick in 9:
		for car: Vehicle in [incoming, outgoing] if reverse else [outgoing, incoming]:
			car.advance_service(4.0 / 30)
	check(
		is_equal_approx(incoming.position.x, start + 1.0),
		model + " stops before the occupied crossing"
	)
	for tick in 18:
		outgoing.advance_service(4.0 / 30)
		incoming.advance_service(4.0 / 30)
	check(incoming.position.x > start + 10, model + " resumes once the tail clears")
	frame.free()
