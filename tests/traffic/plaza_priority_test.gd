extends "res://tests/rule_test_case.gd"
## Simultaneous stop-line arrivals must give the same stream the crossing.
const Samples = preload("res://tests/traffic/vehicle_contact_samples.gd")
const Plan = preload("res://scripts/map/terminal_junction.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	_check_reader_trailer()
	_check_reader_swing()
	_check_queue(false)
	_check_queue(true)
	for reverse in [false, true]:
		for model in ["suv_ev", "truck_box", "sedan_compact"]:
			_check_rigid_entry(model, reverse)
		for rate in [30, 60]:
			_check_opposing_turns(reverse, rate)
		for outbound_first in [false, true]:
			for compact in [false, true]:
				exercise(reverse, outbound_first, compact)
		for compact in [false, true]:
			for fps in [30, 60]:
				_check_inbound_tail(compact, reverse, fps)
				var live := check_tail(compact, reverse, fps, false)
				var restored := check_tail(compact, reverse, fps, true)
				check(live == restored, "Motion restore preserves the trailer release tick")
	_check_parallel_street(false)
	_check_parallel_street(true)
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
	var held: float = follower.drive_motion().held
	check(held > 0, "The queue has accumulated wait time")
	follower.advance_service(0.0)
	check(follower.drive_motion().held == held, "Pause preserves time waiting behind the exit")
	var before := follower.position.z
	for i in 15:
		lead.advance_service(1.0 / 30.0)
		follower.advance_service(1.0 / 30.0)
	check(follower.position.z < before, "Resume as the queue clears")
	follower.free()
	lead.free()


## Seed 123, Bramble Bay 2832. The first tractor turns into its reader
## while the log truck approaches the exposed side of its trailer.
func _check_inbound_tail(compact: bool, reverse: bool, fps: int) -> void:
	var site := MapData.Town.new()
	var plan := Plan.new()
	site.plaza = plan
	plan.compact = compact
	plan.depth = 12 if compact else 26
	plan.square_frame = Transform3D.IDENTITY
	plan.apron = Plan.Apron.new(plan.depth, 36, Plan.standard_gates(), compact)
	var traffic := RoadTraffic.new()
	var frame := Node3D.new()
	root.add_child(frame)
	var lead := VehicleFactory.from_parts(true, "tractor_day", 0, "trailer_van", 0)
	var next := VehicleFactory.from_parts(true, "tractor_midroof", 0, "trailer_logs", 0)
	var order: Array[Vehicle] = [lead, next]
	if reverse:
		order.reverse()
	for car in order:
		car.road_traffic = traffic
		frame.add_child(car)
		var axis := Vector3.BACK if car == lead else Vector3.RIGHT
		car.position = axis * (10 if car == lead else -14)
		car.rotation.y = atan2(axis.x, axis.z)
		car.straighten()
		car.drive(PackedVector3Array([axis * 50, axis * 100]))
		car.approach(site)
		car.entering_lot = true
	var hits := 0
	var waits := 0
	for tick in fps / 2:
		var before := next.position
		for car in order:
			car.advance_service(4.0 / fps)
		if Samples.surfaces_intersect(next, lead):
			hits += 1
		if next.position == before:
			waits += 1
	check(hits == 0, "Inbound tractor clears the turning trailer")
	check(
		waits > 0 and next.position.x > 0 and lead.position.z > 30,
		"Wait for the tail and then release both rigs"
	)
	frame.free()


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


## Seed 123, Northpoint 1455. The sedan crosses the pickup's rear between
## physics ticks while turning toward a different reader.
func _check_opposing_turns(reverse: bool, rate: int) -> void:
	var site := MapData.Town.new()
	site.plaza = Plan.new()
	site.plaza.square_frame = (
		Transform3D(Basis(Vector3.UP, -.06712), Vector3(-2009.08, 3.6, 275.01)).affine_inverse()
	)
	var frame := Node3D.new()
	root.add_child(frame)
	var traffic := RoadTraffic.new()
	var pickup := VehicleFactory.from_parts(false, "pickup_fullsize", 0)
	var sedan := VehicleFactory.from_parts(false, "sedan_nineties", 0)
	var order: Array[Vehicle] = [pickup, sedan]
	if reverse:
		order.reverse()
	for car in order:
		car.road_traffic = traffic
		frame.add_child(car)
		var lead := car == pickup
		car.position = (
			Vector3(-2016.557, 3.731919, 276.6999)
			if lead
			else Vector3(-2008.994, 4.101784, 272.4136)
		)
		car.rotation.y = atan2(.898128, .439734) if lead else atan2(-.976942, .213506)
		var turns := (
			PackedVector3Array(
				[
					Vector3(-2014.081, 3.651061, 278.6824),
					Vector3(-2012.784, 3.610163, 281.576),
					Vector3(-2012.591, 3.6, 284.761),
					Vector3(-2013.665, 3.6, 300.7621)
				]
			)
			if lead
			else PackedVector3Array(
				[
					Vector3(-2012.02, 3.940559, 273.4224),
					Vector3(-2014.7, 3.79494, 275.1447),
					Vector3(-2016.714, 3.686034, 277.6112),
					Vector3(-2019.652, 3.6, 300.3597)
				]
			)
		)
		car.drive(turns.duplicate())
		car.path = turns
		car.approach(site)
		car.entering_lot = true
	var hits := 0
	for tick in rate / 2:
		var a := pickup.transform
		var b := sedan.transform
		for car in order:
			if not car.path.is_empty():
				car.advance_service(4.0 / rate)
		var end_a := pickup.transform
		var end_b := sedan.transform
		if tick == 0:
			check(end_a.origin != a.origin, "Pickup clears the square first")
		for sample in range(1, 13):
			pickup.transform = a.interpolate_with(end_a, sample / 12.0)
			sedan.transform = b.interpolate_with(end_b, sample / 12.0)
			if Samples.surfaces_intersect(pickup, sedan):
				hits += 1
		pickup.transform = end_a
		sedan.transform = end_b
	check(hits == 0, "Opposing turns clear between ticks %s %d: %d hits" % [reverse, rate, hits])
	check(pickup.path.is_empty() and sedan.path.is_empty(), "Both reach their readers promptly")
	frame.free()


## A feeder street can run alongside the lot at the same depth as the
## readers. It can share a spatial cell with the crossing without entering it.
func _check_parallel_street(indexed: bool) -> void:
	var site := MapData.Town.new()
	var plan := Plan.new()
	site.plaza = plan
	plan.compact = true
	plan.depth = 26
	plan.square_frame = Transform3D.IDENTITY
	plan.apron = Plan.Apron.new(plan.depth, 36, Plan.standard_gates(), true)
	var traffic := RoadTraffic.new()
	var frame := Node3D.new()
	root.add_child(frame)
	if indexed:
		for i in RoadTraffic.MIN_INDEXED_FLEET:
			var distant := VehicleFactory.from_parts(false, "sedan_modern", 0)
			distant.road_traffic = traffic
			frame.add_child(distant)
			distant.position = Vector3(400, 0, i * 10)
			distant.drive(PackedVector3Array([distant.position + Vector3.RIGHT]))
	var incoming := VehicleFactory.from_parts(false, "sedan_exec", 0)
	var outgoing := VehicleFactory.from_parts(false, "minivan_bold", 0)
	for car: Vehicle in [incoming, outgoing]:
		car.road_traffic = traffic
		frame.add_child(car)
		var inbound := car == incoming
		car.position = (
			Vector3(120, 0, 35)
			if inbound
			else Vector3(2.4, 0, plan.apron.stop + car.center_offset + car.length * .5)
		)
		car.rotation.y = -PI * .5 if inbound else PI
		car.drive(
			PackedVector3Array([Vector3(80, 0, 35) if inbound else Vector3(2.4, 0, -30)]),
			Callable() if inbound else car.finish_road_exit
		)
		car.approach(site)
		car.entering_lot = inbound
	var start := outgoing.position
	check(incoming in traffic.nearby(start, 4900), "Exercise a broad-phase candidate")
	outgoing.advance_service(1.0 / 30)
	check(outgoing.position.z < start.z, "Distant traffic must not reserve the crossing")
	frame.free()


## A compact booth exit crosses the trailer before its cab reaches the reader.
func _check_reader_trailer() -> void:
	var site := MapData.Town.new()
	site.plaza = Plan.new()
	site.plaza.compact = true
	site.plaza.depth = 12
	site.plaza.square_frame = Transform3D.IDENTITY
	site.plaza.apron = Plan.Apron.new(12, 36, Plan.standard_gates(), true)
	var traffic := RoadTraffic.new()
	var rig := VehicleFactory.from_parts(true, "tractor_aero", 1, "trailer_container", 1)
	var suv := VehicleFactory.from_parts(false, "suv_crossover", 0)
	var frame := Node3D.new()
	root.add_child(frame)
	for car: Vehicle in [rig, suv]:
		frame.add_child(car)
		car.road_traffic = traffic
		car.position = Vector3(9, 0, 21) if car == rig else Vector3(0, 0, 15)
		car.rotation.y = 0 if car == rig else PI * .5
		car.straighten()
		var route := PackedVector3Array([Vector3(9, 0, 32), Vector3(9, 0, 60)])
		car.drive(route if car == rig else PackedVector3Array([Vector3(22, 0, 15)]))
		car.approach(site)
		car.entering_lot = true
	for tick in 8:
		suv.advance_service(4.0 / 30)
	check(suv.position.x < 5, "Hold before the trailer at the adjacent reader")
	for tick in 12:
		rig.advance_service(4.0 / 30)
		suv.advance_service(4.0 / 30)
	check(suv.position.x > 12, "Release after the trailer clears")
	frame.free()


## Northpoint 4340. The long truck turns away, sweeping its tail across
## the next reader before the compact sedan starts its opposite turn.
func _check_reader_swing() -> void:
	var site := MapData.Town.new()
	site.plaza = Plan.new()
	site.plaza.trial_bend_following = true
	var frame := Node3D.new()
	root.add_child(frame)
	var traffic := RoadTraffic.new()
	var truck := VehicleFactory.from_parts(true, "truck_box", 0)
	var car := VehicleFactory.from_parts(false, "sedan_compact", 0)
	for v: Vehicle in [truck, car]:
		frame.add_child(v)
		v.road_traffic = traffic
		v.position = (
			Vector3(-2013.75, 3.6, 302.11) if v == truck else Vector3(-2019.39, 3.6, 296.47)
		)
		v.rotation.y = -.00086 if v == truck else -.06711
		var path := PackedVector3Array(
			(
				[
					Vector3(-2013.746, 3.6, 302.243),
					Vector3(-2013.707, 3.6, 302.4951),
					Vector3(-2013.628, 3.6, 302.7157),
					Vector3(-2013.51, 3.6, 302.9049),
					Vector3(-2013.352, 3.6, 303.0627),
					Vector3(-2013.155, 3.6, 303.1889),
					Vector3(-2012.918, 3.6, 303.2837),
					Vector3(-2012.641, 3.6, 303.347),
					Vector3(-1988.096, 3.6, 307.2914)
				]
				if v == truck
				else [
					Vector3(-2019.652, 3.6, 300.3597),
					Vector3(-2021.007, 3.6, 302.8738),
					Vector3(-2034.192, 3.6, 304.1933)
				]
			)
		)
		v.drive(path.duplicate())
		v.path = path
		v.approach(site)
		v.entering_lot = true
	var scan := preload("res://tests/traffic/junction_windows.gd").new(30)
	scan.sweep = scan.Sweep.new()
	scan.sweep.check_meshes = true
	var cars: Array[Vehicle] = [car, truck]
	scan.inspect(1, cars)
	for tick in range(2, 30):
		for v in cars:
			if not v.path.is_empty():
				v.advance_service(4. / 30.)
		scan.inspect(tick, cars)
	check(
		scan.sweep.pairs > 0 and scan.sweep.contacts == 0 and scan.observations == 0,
		"Leave space for the swinging rear"
	)
	check(truck.path.is_empty() and car.path.is_empty(), "Both reader turns finish")
	frame.free()
