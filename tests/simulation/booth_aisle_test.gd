extends SceneTree
## Crossing traffic on inbound streets and at the ticket booths.
const Contacts := preload("res://tests/traffic/vehicle_contact_samples.gd")
const STEP := 4.0 / 30.0

var failures := 0
var lot := Node3D.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.add_child(lot)
	_check_order()
	_check_pause()
	_check_same_direction()
	_check_tern_island()
	_check_inbound_rig()
	_check_street_bend()
	_check_split_bend()
	_check_pickup_turn()
	_check_reader_departure()
	_check_lumber_reader()
	_check_reader_swing()
	_check_short_turn_order()
	_check_adjacent_readers()
	_check_parking_handoff()
	_check_lumber_exit()
	_check_gull_gate()
	_check_lumber_trailer()
	_check_committed_crossover()
	_check_short_reader_curve()
	_check_second_reader(false)
	_check_second_reader(true)
	_check_hitch_swing()
	_check_long_exit()
	_check_straightening_exit()
	_check_exit_followers()
	_check_release(true)
	_check_release(false)
	lot.free()
	if failures == 0:
		print("TEST PASSED")
	quit(1 if failures else 0)


func _check_order() -> void:
	var aisle := BoothAisleReservations.new()
	var left := Vector3.LEFT * 9
	var right := Vector3.RIGHT * 9
	var offset := Vector3.BACK * 12
	_expect(aisle.allows(1, left, right), "First arrival takes an empty aisle")
	_expect(not aisle.allows(2, right, left), "Opposing turn waits for the crossing")
	_expect(not aisle.allows(3, left, right), "A later arrival cannot cut ahead of a waiter")
	_expect(aisle.allows(4, right + offset, left + offset), "Independent lanes keep moving")

	var resumed := BoothAisleReservations.new()
	for id in [3, 2, 1]:
		resumed.restore(id + 10, aisle.capture(id))
	_expect(not resumed.allows(12, right, left), "Reversed restoration preserves the first turn")
	resumed.release(11)
	_expect(resumed.allows(12, right, left), "First waiter inherits the aisle")
	_expect(not resumed.allows(13, left, right), "Last waiter still yields")
	_expect(not resumed.allows(14, right, left), "New arrivals join behind restored traffic")
	resumed.release(12)
	_expect(resumed.allows(13, left, right), "Next waiter proceeds on release")


## Seed 123 at Tern Island. With the Bramble approach corrected, a box truck
## crosses the SUV's exit just before a minivan joins from the third booth.
func _check_tern_island() -> void:
	var traffic := RoadTraffic.new()
	var truck := _approach(traffic, "truck_box", -6.0, -6.67, 25.5)
	var suv := _approach(traffic, "suv_nineties", 0.0, -12.0, -27.9)
	var van := _approach(traffic, "minivan_suvish", -12.0, -32.0, -6.3)
	var cars: Array[Vehicle] = [suv, truck, van]
	var clear := true
	for tick in 40:
		for car in cars:
			if car.path.is_empty():
				continue
			car.advance_service(STEP)
			for other in cars:
				if other != car and not other.path.is_empty():
					clear = clear and not Contacts.surfaces_intersect(car, other)
		if tick == 3:
			_expect(suv.position.z < 0.0, "SUV holds before the box truck crosses")
	_expect(clear, "The truck, SUV and minivan never touch during the crossing")
	for car in cars:
		_expect(car.path.is_empty(), "%s reaches its holding lane" % car.model)
		_expect(
			traffic.booth_aisle.capture(car.get_instance_id()).is_empty(), "Finished turn releases"
		)
		car.free()


## Seed 123, just before frame 5115 in booth coordinates. Both drivers turn right.
## The pickup is already crossing the exit as the SUV starts rounding it.
func _check_same_direction() -> void:
	var traffic := RoadTraffic.new()
	var suv := VehicleFactory.from_parts(false, "suv_luxury", 0)
	var pickup := VehicleFactory.from_parts(false, "pickup_midsize", 0)
	for car: Vehicle in [pickup, suv]:
		car.road_traffic = traffic
		lot.add_child(car)
	suv.position = Vector3(-1.19, 0, -10.47)
	suv.drive(PackedVector3Array([Vector3.ZERO]))
	suv.path = PackedVector3Array([Vector3(-1.19, 0, -1.2), Vector3.ZERO, Vector3(17.1, 0, 2.24)])
	pickup.position = Vector3(-15.4, 0, -0.27)
	pickup.rotation.y = atan2(40.51, 2.17)
	pickup.drive(PackedVector3Array([Vector3(31.5, 0, 2.24)]))
	pickup.entering_lot = true
	suv.entering_lot = true
	var clear := true
	for tick in 24:
		for car: Vehicle in [pickup, suv]:
			if not car.path.is_empty():
				car.advance_service(STEP)
		clear = clear and not Contacts.surfaces_intersect(suv, pickup)
	_expect(clear, "SUV yields to the pickup crossing its exit in the same direction")
	_expect(suv.path.is_empty() and pickup.path.is_empty(), "Both right turns finish")
	suv.free()
	pickup.free()


## Seed 777, frame 1290. A van turns into the short space behind a waiting SUV.
func _check_lumber_reader() -> void:
	var traffic := RoadTraffic.new()
	var town := MapData.Town.new()
	town.trial_queue_following = true
	var suv := VehicleFactory.from_parts(false, "suv_crossover", 0)
	var van := VehicleFactory.from_parts(false, "van_overland", 0)
	for car: Vehicle in [suv, van]:
		car.road_traffic = traffic
		lot.add_child(car)
	suv.position = Vector3(6.660, 0, -6.030)
	suv.rotation.y = atan2(.755479, -.655172)
	suv.drive(PackedVector3Array([Vector3(16.84, 0, -14.858)]))
	van.position = Vector3(-7.33, 0, -5.849)
	van.rotation.y = atan2(.729732, .683734)
	van.drive(PackedVector3Array([Vector3(4.944, 0, -2.161)]))
	van.path = PackedVector3Array(
		[
			Vector3(-2.659, 0, -1.474),
			Vector3.ZERO,
			Vector3(.197, 0, -.051),
			Vector3(.391, 0, -.131),
			Vector3(4.944, 0, -2.161)
		]
	)
	for car: Vehicle in [suv, van]:
		car.approach(town, true)
		car.entering_lot = true
	traffic.booth_aisle.allows(suv.get_instance_id(), suv.position, suv.path[-1])
	var clear := true
	for tick in 60:
		if tick >= 42 and not suv.path.is_empty():
			suv.advance_service(STEP)
		if not van.path.is_empty():
			van.advance_service(STEP)
		clear = clear and not Contacts.surfaces_intersect(suv, van)
	_expect(clear, "Van clears SUV when its last turn and exit share a step")
	_expect(suv.path.is_empty() and van.path.is_empty(), "Both reach their lanes")
	suv.free()
	van.free()


## The first turn ends beside the reader, outside the earlier path's
## centreline but inside its clearance. Restoring in reverse keeps priority.
func _check_short_turn_order() -> void:
	var aisle := BoothAisleReservations.new()
	var turn := Vector3.RIGHT * 10.
	var end := Vector3.RIGHT * 30.
	var start := Vector3.BACK * 6.
	var short := Vector3(7., 0., 6.)
	_expect(aisle.allows(1, turn, end), "First reader gets the crossing")
	_expect(not aisle.allows(2, start, short, 5.), "Leave room for the earlier vehicle's side")
	_expect(aisle.allows(3, start, short), "Default reader rules stay unchanged")
	var copy := BoothAisleReservations.new()
	for id in [2, 1]:
		copy.restore(id, aisle.capture(id))
	_expect(not copy.allows(2, start, short, 5.), "Continue keeps the short turn waiting")
	_expect(copy.allows(1, end - Vector3.RIGHT, end), "Earlier vehicle proceeds")
	_expect(copy.allows(2, start, short, 5.), "Release when the earlier vehicle clears")


func _check_pause() -> void:
	var traffic := RoadTraffic.new()
	var truck := _approach(traffic, "truck_box", -6.0, 2.0, 25.5)
	var id := truck.get_instance_id()
	truck.advance_service(0.0)
	_expect(traffic.booth_aisle.capture(id).is_empty(), "Pause cannot claim an aisle")
	truck.advance_service(STEP)
	_expect(not traffic.booth_aisle.capture(id).is_empty(), "First live step claims the aisle")
	truck.free()


func _check_release(despawn: bool) -> void:
	var traffic := RoadTraffic.new()
	var truck := _approach(traffic, "truck_box", -6.0, -6.67, 25.5)
	var suv := _approach(traffic, "suv_nineties", 0.0, -12.0, -27.9)
	truck.advance_service(STEP)
	for tick in 5:
		suv.advance_service(STEP)
	var id := truck.get_instance_id()
	var waiting := suv.position
	_expect(not traffic.booth_aisle.capture(id).is_empty(), "The blocked crossing has a holder")
	if despawn:
		truck.free()
	else:
		truck.drive(PackedVector3Array([truck.position + Vector3.FORWARD * 20.0]))
	_expect(traffic.booth_aisle.capture(id).is_empty(), "Removal or rerouting releases the aisle")
	suv.advance_service(STEP)
	_expect(suv.position.z > waiting.z, "Waiting driver advances when the holder leaves")
	if not despawn:
		truck.free()
	suv.free()


func _approach(
	traffic: RoadTraffic, model: String, booth: float, start: float, lane: float
) -> Vehicle:
	var car := VehicleFactory.from_parts(model == "truck_box", model, 0)
	car.road_traffic = traffic
	lot.add_child(car)
	car.position = Vector3(booth, 0, start)
	car.drive(
		PackedVector3Array([Vector3(booth, 0, 3.6), Vector3(booth, 0, 6.0), Vector3(lane, 0, 8.4)])
	)
	car.entering_lot = true
	return car


func _expect(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


## Seed 123, Northpoint at frame 218. The tractor is already crossing
## the sedan's lane when it appears, with the trailer still behind it.
func _check_inbound_rig() -> void:
	var traffic := RoadTraffic.new()
	var rig := VehicleFactory.from_parts(true, "tractor_day", 0, "trailer_van", 0)
	var sedan := VehicleFactory.from_parts(false, "sedan_ev", 0)
	for car: Vehicle in [sedan, rig]:
		lot.add_child(car)
		car.road_traffic = traffic
	sedan.position = Vector3(0, 0, -8.4)
	rig.position = Vector3(0.56, 0.47, 0)
	var through := Vector3(-0.11, 0.07, 1)
	var across := Vector3(-1, 0.09, 0.28)
	sedan.rotation.y = atan2(through.x, through.z)
	rig.rotation.y = atan2(across.x, across.z)
	rig.straighten()
	sedan.drive(PackedVector3Array([through * 24, through * 48]))
	rig.drive(PackedVector3Array([across * 24, across * 48]))
	sedan.entering_lot = true
	rig.entering_lot = true
	var clear := true
	for tick in 32:
		for car: Vehicle in [sedan, rig]:
			if not car.path.is_empty():
				car.advance_service(STEP)
				clear = clear and not Contacts.surfaces_intersect(sedan, rig)
		if tick == 2:
			_expect(sedan.position.z < -3.0, "The sedan yields to the trailer")
			_expect(rig.position.x < -6.0, "The tractor keeps moving")
	_expect(clear, "The crossing rig clears the sedan")
	_expect(sedan.path.is_empty() and rig.path.is_empty(), "Both vehicles finish the merge")
	sedan.free()
	rig.free()


## Northpoint, frame 419. The sedan is already around the first corner.
## Its follower must still see it while their headings are perpendicular.
func _check_street_bend() -> void:
	var traffic := RoadTraffic.new()
	var sedan := VehicleFactory.from_parts(false, "sedan_ev", 0)
	var suv := VehicleFactory.from_parts(false, "suv_crossover", 0)
	for car: Vehicle in [sedan, suv]:
		lot.add_child(car)
		car.road_traffic = traffic
	sedan.rotation.y = PI
	suv.position = Vector3(-7.75, 0, -0.5)
	suv.rotation.y = PI / 2.0
	var bend := PackedVector3Array(
		[
			Vector3(0, 0, -1),
			Vector3(-1.9, 0, -1),
			Vector3(-4, 0, 2),
			Vector3(-12, 0, 9),
			Vector3(-12, 0, 30),
			Vector3(-20, 0, 34)
		]
	)
	sedan.drive(bend)
	suv.drive(bend)
	suv.path = PackedVector3Array([Vector3(-1, 0, 0)])
	suv.path.append_array(sedan.path)
	sedan.entering_lot = true
	suv.entering_lot = true
	var clear := true
	for tick in 28:
		for car: Vehicle in [sedan, suv]:
			if not car.path.is_empty():
				car.advance_service(STEP)
				if not sedan.path.is_empty():
					clear = clear and not Contacts.surfaces_intersect(sedan, suv)
		if tick == 0:
			_expect(suv.position.x < -6.0, "SUV yields while the sedan crosses its approach")
			_expect(sedan.position.x < -1.0, "The turning sedan keeps moving")
	_expect(clear, "The SUV stays clear of the turning sedan")
	_expect(sedan.path.is_empty() and suv.path.is_empty(), "Both clear the bend without deadlock")
	sedan.free()
	suv.free()


## Northpoint at frame 417. The cars share the bend but head to different booths.
func _check_split_bend() -> void:
	var traffic := RoadTraffic.new()
	var first := VehicleFactory.from_parts(false, "sedan_ev", 0)
	var next := VehicleFactory.from_parts(false, "sedan_ev", 0)
	for car: Vehicle in [first, next]:
		lot.add_child(car)
		car.road_traffic = traffic
	first.position = Vector3(0.2, 0, -1.55)
	first.rotation.y = atan2(-0.64, -0.77)
	next.position = Vector3(-8.45, 0, -0.95)
	next.rotation.y = atan2(0.994, 0.111)
	var bend := PackedVector3Array(
		[
			Vector3(0.18, 0, -1.57),
			Vector3(-0.35, 0, -1.92),
			Vector3(-0.8, 0, -1.38),
			Vector3(-1.2, 0, -0.44),
			Vector3(-1.76, 0, 0.41),
			Vector3(-2.65, 0, 1.47),
			Vector3(-3.64, 0, 2.44),
			Vector3(-4.68, 0, 3.35),
			Vector3(-8.24, 0, 6.21),
		]
	)
	first.drive(bend)
	next.drive(bend)
	first.path = bend.duplicate()
	first.path.append(Vector3(-15, 0, 16))
	next.path = PackedVector3Array([Vector3(-6.3, 0, -0.7), Vector3.ZERO])
	next.path.append_array(bend)
	next.path.append_array(PackedVector3Array([Vector3(-9, 0, 12), Vector3(-9, 0, 18)]))
	first.entering_lot = true
	next.entering_lot = true
	var before := next.position
	next.advance_service(STEP)
	_expect(next.position.distance_to(before) < Vehicle.FOLLOW_GAP, "Yield before the bend")
	for tick in 28:
		for car: Vehicle in [first, next]:
			if not car.path.is_empty():
				car.advance_service(STEP)
				_expect(not Contacts.surfaces_intersect(first, next), "Sedans stay separate")
	_expect(first.path.is_empty() and next.path.is_empty(), "Both booth paths release")
	first.free()
	next.free()


## Seed 123 at Northpoint. The pickup has more route samples left even
## though it entered the turn first. The booths round the turn differently.
func _check_pickup_turn() -> void:
	var traffic := RoadTraffic.new()
	var pickup := VehicleFactory.from_parts(false, "pickup_midsize", 0)
	var suv := VehicleFactory.from_parts(false, "suv_crossover", 0)
	for car: Vehicle in [pickup, suv]:
		lot.add_child(car)
		car.road_traffic = traffic
	pickup.position = Vector3(0.45, 0, -1.25)
	pickup.rotation.y = atan2(-0.64, -0.77)
	suv.position = Vector3(-9.11, 0, -1.02)
	suv.rotation.y = atan2(0.994, 0.111)
	var bend := PackedVector3Array(
		[
			Vector3(0.17, 0, -1.59),
			Vector3(-0.4, 0, -1.9),
			Vector3(-1.26, 0, 0.55),
			Vector3(-2.79, 0, 3.49),
			Vector3(-4.64, 0, 6.41),
			Vector3(-8, 0, 22),
			Vector3(-8, 0, 34)
		]
	)
	var approach := PackedVector3Array(
		[
			Vector3(-6.3, 0, -0.7),
			Vector3.ZERO,
			Vector3(0.18, 0, -1.57),
			Vector3(-0.4, 0, -1.9),
			Vector3(-1, 0, 20),
			Vector3(4, 0, 32)
		]
	)
	pickup.drive(bend)
	suv.drive(approach)
	pickup.path = bend
	suv.path = approach
	pickup.entering_lot = true
	suv.entering_lot = true
	for tick in 28:
		for car: Vehicle in [suv, pickup]:
			if not car.path.is_empty():
				car.advance_service(STEP)
				_expect(not Contacts.surfaces_intersect(pickup, suv), "Pickup clears SUV")
		if tick == 0:
			_expect(suv.position.x < -6.3, "SUV yields before the bend")
			_expect(pickup.position.z > -1.25, "Pickup keeps moving")
	_expect(pickup.path.is_empty() and suv.path.is_empty(), "Both drivers reach their booths")
	pickup.free()
	suv.free()


## Northpoint, tick 1505. A pickup turns away as the next pickup
## approaches the same reader. Neither endpoint alone shows the contact.
func _check_reader_departure() -> void:
	for prior_first in [true, false]:
		var traffic := RoadTraffic.new()
		var lead := VehicleFactory.from_parts(false, "pickup_midsize", 0)
		# Reproduce the 2.65 m step limited by traffic ahead of the lead pickup.
		lead.speed = 2.65 / STEP
		var next := VehicleFactory.from_parts(false, "pickup_midsize", 1)
		var plan = preload("res://scripts/map/terminal_junction.gd").new()
		for car: Vehicle in [lead, next]:
			car.road_traffic = traffic
			car.position = (
				Vector3(-2010.571, 3.6, 304.0646)
				if car == lead
				else Vector3(-2013.469, 3.6, 297.838)
			)
			car.rotation.y = atan2(.963239, .268647) if car == lead else atan2(-.067071, .997748)
			var state := car.drive_motion()
			state.path = (
				PackedVector3Array([Vector3(-2002.463, 3.6, 306.3258)])
				if car == lead
				else PackedVector3Array(
					[
						Vector3(-2013.665, 3.6, 300.7621),
						Vector3(-2013.746, 3.6, 301.9594),
						Vector3(-2015.026, 3.6, 303.1808),
						Vector3(-2041.375, 3.6, 303.7104)
					]
				)
			)
			car.restore_drive_motion(state)
			car.entering_lot = true
			car.plaza = plan
			lot.add_child(car)
		for tick in 15:
			var a := lead.transform
			var b := next.transform
			for car: Vehicle in [lead, next] if prior_first else [next, lead]:
				if not car.path.is_empty():
					car.advance_service(STEP)
			var moved_a := lead.transform
			var moved_b := next.transform
			for i in range(1, 13):
				lead.transform = a.interpolate_with(moved_a, i / 12.0)
				next.transform = b.interpolate_with(moved_b, i / 12.0)
				_expect(
					not Contacts.surfaces_intersect(lead, next),
					"Separate pickups through the turn at tick %d sample %d" % [tick, i]
				)
			lead.transform = moved_a
			next.transform = moved_b
		_expect(lead.path.is_empty() and next.path.is_empty(), "Release both pickups")
		lead.free()
		next.free()


## Seed 123, Lumber Bay. An arrival crosses the stream coming off the ferry.
func _check_lumber_exit() -> void:
	for reverse in [false, true]:
		for rate in [30, 60]:
			var traffic := RoadTraffic.new()
			var pickup := VehicleFactory.from_parts(false, "pickup_trail", 0)
			var truck := VehicleFactory.from_parts(true, "truck_step", 0)
			var cars := [truck, pickup] if reverse else [pickup, truck]
			for car in cars:
				car.road_traffic = traffic
				lot.add_child(car)
			pickup.position = Vector3(-12.785, 0, -79.497)
			pickup.rotation.y = atan2(.998, .064)
			pickup.drive(PackedVector3Array([Vector3(23.1, 0, -77.2)]))
			pickup.entering_lot = true
			truck.position = Vector3(2.4, 0, -64.71)
			truck.rotation.y = PI
			truck.drive(PackedVector3Array([Vector3(2.4, 0, -140)]), truck.finish_road_exit)
			var clear := true
			for tick in rate * 3 / 4:
				for car in cars:
					car.advance_service(4.0 / rate)
					clear = clear and not Contacts.surfaces_intersect(pickup, truck)
			_expect(clear, "Lumber Bay pickup crosses clear of the step truck")
			_expect(pickup.path.is_empty() and truck.position.z < -95, "Both streams resume")
			truck.free()
			pickup.free()


## A queue can hold the aisle beyond the ordinary four-second creep timeout.
func _check_long_exit() -> void:
	var traffic := RoadTraffic.new()
	var pickup := VehicleFactory.from_parts(false, "pickup_trail", 0)
	var truck := VehicleFactory.from_parts(true, "truck_step", 0)
	for car: Vehicle in [pickup, truck]:
		car.road_traffic = traffic
		lot.add_child(car)
	pickup.position = Vector3(-12.785, 0, -79.497)
	pickup.rotation.y = atan2(.998, .064)
	pickup.drive(PackedVector3Array([Vector3(23.1, 0, -77.2)]))
	pickup.entering_lot = true
	truck.position = Vector3(2.4, 0, -78.5)
	truck.rotation.y = PI
	truck.drive(PackedVector3Array([Vector3(2.4, 0, -140)]), truck.finish_road_exit)
	for tick in 50:
		pickup.advance_service(STEP)
	_expect(pickup.position.x < -4, "A delayed exit keeps the aisle past the creep timeout")
	var motion := VehicleMotionSnapshot.capture(pickup)
	pickup.free()
	pickup = VehicleFactory.from_parts(false, "pickup_trail", 0)
	pickup.road_traffic = traffic
	_expect(VehicleMotionSnapshot.restore(motion, pickup), "Restore the waiting pickup")
	pickup.entering_lot = true
	pickup.resume_drive(Callable())
	lot.add_child(pickup)
	var stop := pickup.position
	pickup.advance_service(STEP)
	_expect(pickup.position.is_equal_approx(stop), "Restored pickup still yields to the exit")
	truck.free()
	for tick in 15:
		pickup.advance_service(STEP)
	_expect(pickup.path.is_empty(), "A retired exit releases the crossing")
	pickup.free()


## At frame 5466 the next reader is still occupied when the recovery timer expires.
func _check_exit_followers() -> void:
	var traffic := RoadTraffic.new()
	var lead := VehicleFactory.from_parts(false, "sedan_compact", 0)
	var next := VehicleFactory.from_parts(false, "suv_ev", 2)
	for car: Vehicle in [lead, next]:
		car.road_traffic = traffic
		lot.add_child(car)
	lead.position = Vector3(-11.9685, 0, -79.46945)
	lead.rotation.y = atan2(.998, .054)
	lead.drive(PackedVector3Array([Vector3(30.3, 0, -77.2)]))
	lead.entering_lot = true
	next.position = Vector3(-14.4, 0, -90.24835)
	next.drive(
		PackedVector3Array(
			[Vector3(-14.4, 0, -82), Vector3(-14.4, 0, -79.6), Vector3(37.5, 0, -77.2)]
		)
	)
	next.entering_lot = true
	var clear := true
	for tick in 60:
		next.advance_service(STEP)
		clear = clear and not Contacts.surfaces_intersect(next, lead)
	_expect(clear and next.position.z < -82, "A waiting car keeps the booth behind it clear")
	_expect(next.drive_motion().creep <= 0., "An occupied crossing protects the queue")
	lead.free()
	# Seed 777 at Lumber Bay. A request can remain after the car in front
	# leaves. The reservation alone must not disable timeout recovery.
	_expect(traffic.booth_aisle.has_request(next.get_instance_id()), "Request still recorded")
	var blocker := VehicleFactory.from_parts(false, "sedan_compact", 0)
	blocker.road_traffic = traffic
	lot.add_child(blocker)
	blocker.position = next.position + Vector3.BACK * 6.
	blocker.drive(PackedVector3Array([blocker.position + Vector3.BACK * 20.]))
	for tick in 40:
		next.advance_service(STEP)
		if next.drive_motion().creep > 0.:
			break
	_expect(next.drive_motion().creep > 0., "Clear crossing allows queue recovery")
	blocker.free()
	for tick in 24:
		next.advance_service(STEP)
	_expect(next.path.is_empty(), "The reader reopens after the queue moves")
	next.free()


## The pickup stopped inside the following margin as the cab straightened.
## Its bumper is still outside the crossing until the trailer clears.
func _check_straightening_exit() -> void:
	var traffic := RoadTraffic.new()
	var pickup := VehicleFactory.from_parts(false, "pickup_trail", 0)
	var truck := VehicleFactory.from_parts(true, "tractor_day", 0, "trailer_reefer", 0)
	for car: Vehicle in [pickup, truck]:
		car.road_traffic = traffic
		lot.add_child(car)
	pickup.position = Vector3(-5.315, 0, -79.019)
	pickup.rotation.y = atan2(.998, .064)
	pickup.drive(PackedVector3Array([Vector3(23.1, 0, -77.2)]))
	pickup.entering_lot = true
	truck.position = Vector3(2.4, 0, -82.17)
	truck.rotation.y = PI
	truck.straighten()
	truck.drive(PackedVector3Array([Vector3(2.4, 0, -160)]), truck.finish_road_exit)
	var stop := pickup.position
	pickup.advance_service(STEP)
	_expect(
		pickup.position.is_equal_approx(stop),
		"Following margin cannot release an occupied crossing"
	)
	var clear := true
	for tick in 24:
		truck.advance_service(STEP)
		pickup.advance_service(STEP)
		clear = clear and not Contacts.surfaces_intersect(pickup, truck)
	_expect(clear and pickup.path.is_empty(), "Cross behind the trailer")
	pickup.free()
	truck.free()


## Lumber Bay, seed 777. The cab swings toward the stopped step van
## as it turns out of the adjacent reader, even after its nose clears.
func _check_reader_swing() -> void:
	var town := MapData.Town.new()
	town.trial_queue_following = true
	var traffic := RoadTraffic.new()
	var van := VehicleFactory.from_parts(true, "truck_step", 0)
	var rig := VehicleFactory.from_parts(true, "tractor_day", 0, "trailer_reefer", 0)
	for car: Vehicle in [van, rig]:
		car.road_traffic = traffic
		lot.add_child(car)
	van.position = Vector3(6.150, 0, -6.656)
	van.rotation.y = 2.356614
	van.drive(PackedVector3Array([Vector3(57.654, 0, -58.204)]))
	rig.position = Vector3(-6.617, 0, -7.835)
	rig.rotation.y = .817929
	rig.straighten()
	rig.drive(PackedVector3Array([Vector3(-13.317, 0, 17.542)]))
	rig.path = PackedVector3Array(
		[
			Vector3(-1.025, 0, -2.596),
			Vector3(-0.150, 0, -1.776),
			Vector3(0.044, 0, -1.569),
			Vector3(0.188, 0, -1.357),
			Vector3(0.282, 0, -1.142),
			Vector3(0.326, 0, -0.922),
			Vector3(0.319, 0, -0.697),
			Vector3(0.263, 0, -0.469),
			Vector3(0.157, 0, -0.236),
			Vector3(0.000, 0, 0.000),
			Vector3(-13.317, 0, 17.542)
		]
	)
	for car: Vehicle in [van, rig]:
		car.approach(town, true)
		car.entering_lot = true
	var clear := true
	for tick in 60:
		if tick >= 12 and not van.path.is_empty():
			van.advance_service(STEP)
		if not rig.path.is_empty():
			rig.advance_service(STEP)
		clear = clear and not Contacts.surfaces_intersect(rig, van)
	_expect(clear, "The turning cab clears the waiting step van")
	_expect(rig.path.is_empty() and van.path.is_empty(), "Both trucks reach their lanes")
	rig.free()
	van.free()


## Gull Rock, seed 777. The incoming sedan reaches the exit lane in the
## same tick it finishes the rounded part of its turn.
func _check_gull_gate() -> void:
	for reverse in [false, true]:
		for fps in [30, 60]:
			var traffic := RoadTraffic.new()
			var site := MapData.Town.new()
			site.trial_exit_bends = true
			site.trial_gate_yield = true
			var truck := VehicleFactory.from_parts(true, "truck_box", 0)
			var sedan := VehicleFactory.from_parts(false, "sedan_boxy", 0)
			var cars := [truck, sedan] if reverse else [sedan, truck]
			for car in cars:
				car.road_traffic = traffic
				lot.add_child(car)
			truck.position = Vector3(.56343, 3.6, -154.3115)
			truck.rotation.y = atan2(.425, .905)
			truck.speed = 20.
			truck.drive(PackedVector3Array([Vector3(33, 3.6, -85.24)]), truck.finish_road_exit)
			truck.approach(site)
			sedan.position = Vector3(24.4586, 3.6, -114.7159)
			sedan.rotation.y = atan2(-.425, -.905)
			sedan.drive(
				PackedVector3Array(
					[
						Vector3(15.10712, 3.6, -134.6315),
						Vector3(14.08704, 3.6, -136.8039),
						Vector3(-23.05, 3.6, -122.02)
					]
				)
			)
			sedan.approach(site, true)
			sedan.entering_lot = true
			var clear := true
			for tick in fps:
				for car in cars:
					car.advance_service(4. / fps)
					clear = clear and not Contacts.surfaces_intersect(sedan, truck)
			_expect(clear, "Hold before the rounded exit turn at Gull Rock")
			_expect(sedan.path.is_empty() and truck.path.is_empty(), "Both streams finish")
			for car in cars:
				car.free()


## Seed 777, frame 888. The cab turns right across a departing box truck.
func _check_lumber_trailer() -> void:
	for reverse in [false, true]:
		for rate in [30, 60]:
			var traffic := RoadTraffic.new()
			var town := MapData.Town.new()
			town.trial_queue_following = true
			town.dock_dir = Vector3.BACK
			var rig := VehicleFactory.from_parts(true, "tractor_classic", 0, "trailer_van", 0)
			var truck := VehicleFactory.from_parts(true, "truck_box", 0)
			var cars := [rig, truck] if reverse else [truck, rig]
			for car in cars:
				car.road_traffic = traffic
				lot.add_child(car)
			rig.position = Vector3(-2.4, 0, -80.725)
			rig.straighten()
			rig.drive(
				PackedVector3Array(
					[Vector3(-2.4, 0, -78), Vector3(-2.4, 0, -75.6), Vector3(44.7, 0, -73.2)]
				)
			)
			rig.approach(town, true)
			rig.entering_lot = true
			truck.position = Vector3(2.4, 0, -56.667)
			truck.rotation.y = PI
			truck.drive(PackedVector3Array([Vector3(2.4, 0, -180)]), truck.finish_road_exit)
			truck.approach(town)
			var clear := true
			for tick in rate:
				for car in cars:
					car.advance_service(4.0 / rate)
					clear = clear and not Contacts.surfaces_intersect(rig, truck)
			_expect(clear, "Box truck clears trailer %s %s" % [reverse, rate])
			_expect(rig.path.is_empty() and truck.position.z < -95, "Both streams resume")
			truck.free()
			rig.free()


## Frame 1078. The turning crossover has passed the centre of the outbound lane.
func _check_committed_crossover() -> void:
	for rate in [30, 60]:
		for reverse in [false, true]:
			var traffic := RoadTraffic.new()
			var town := MapData.Town.new()
			town.trial_queue_following = true
			town.dock_dir = Vector3.BACK
			var suv := VehicleFactory.from_parts(false, "suv_crossover", 0)
			var sedan := VehicleFactory.from_parts(false, "sedan_ev", 0)
			var cars := [suv, sedan] if reverse else [sedan, suv]
			for car in cars:
				car.road_traffic = traffic
				lot.add_child(car)
			suv.position = Vector3(.4785, 0, -75.4995)
			suv.rotation.y = atan2(.9994, .0349)
			suv.drive(PackedVector3Array([Vector3(66.3, 0, -73.2)]))
			suv.approach(town, true)
			suv.entering_lot = true
			sedan.position = Vector3(2.4, 0, -68.2246)
			sedan.rotation.y = PI
			sedan.drive(PackedVector3Array([Vector3(2.4, 0, -180)]), sedan.finish_road_exit)
			sedan.approach(town)
			var clear := true
			for tick in int(rate * .4):
				for car in cars:
					car.advance_service(4. / rate)
					clear = clear and not Contacts.surfaces_intersect(suv, sedan)
			_expect(clear, "Crossover clears the sedan at %s FPS, reverse %s" % [rate, reverse])
			_expect(sedan.position.z < -90 and suv.position.x > 25, "Both cars leave the crossing")
			suv.free()
			sedan.free()


## Frame 612. A single tick spans the final curve beside a departing van.
func _check_short_reader_curve() -> void:
	for rate in [30, 60]:
		for reverse in [false, true]:
			var traffic := RoadTraffic.new()
			var town := MapData.Town.new()
			town.trial_queue_following = true
			town.dock_dir = Vector3.BACK
			var car_in := VehicleFactory.from_parts(false, "sedan_nineties", 0)
			var van := VehicleFactory.from_parts(false, "van_hightop", 0)
			var cars := [car_in, van] if reverse else [van, car_in]
			for car in cars:
				car.road_traffic = traffic
				lot.add_child(car)
			car_in.position = Vector3(-2.4, 0, -77.863)
			car_in.rotation.y = 0.
			car_in.drive(PackedVector3Array([Vector3(66.3, 0, -73.2)]))
			car_in.path = PackedVector3Array(
				[Vector3(-2.4, 0, -76.8), Vector3(-1.20056, 0, -75.558), Vector3(66.3, 0, -73.2)]
			)
			car_in.approach(town, true)
			car_in.entering_lot = true
			van.position = Vector3(2.4, 0, -75.77856)
			van.rotation.y = PI
			van.drive(PackedVector3Array([Vector3(2.4, 0, -180)]), van.finish_road_exit)
			van.approach(town)
			var clear := true
			for tick in int(rate * .4):
				for car in cars:
					car.advance_service(4. / rate)
					clear = clear and not Contacts.surfaces_intersect(car_in, van)
			_expect(clear, "Sedan waits for departing van at %s FPS, reverse %s" % [rate, reverse])
			_expect(
				van.position.z < -90 and car_in.position.x > 15,
				"Both vehicles clear the short turn"
			)
			car_in.free()
			van.free()


## Frame 1347. The front of a long box truck reaches the exit from the second reader.
func _check_second_reader(sedan: bool) -> void:
	for rate in [30, 60]:
		for reverse in [false, true]:
			var traffic := RoadTraffic.new()
			var town := MapData.Town.new()
			town.trial_queue_following = true
			town.dock_dir = Vector3.BACK
			var box := VehicleFactory.from_parts(true, "truck_box", 0)
			var outbound := VehicleFactory.from_parts(
				not sedan, "sedan_nineties" if sedan else "truck_reefer", 0
			)
			var cars := [box, outbound] if reverse else [outbound, box]
			for car in cars:
				car.road_traffic = traffic
				lot.add_child(car)
			box.position = Vector3(-8.4, 0, -78.496 if sedan else -81.045)
			box.rotation.y = 0.
			box.drive(PackedVector3Array([Vector3(15.9, 0, -73.2)]))
			box.path = PackedVector3Array(
				[
					Vector3(-8.4, 0, -78),
					Vector3(-8.4, 0, -76.8),
					Vector3(-8.0334, 0, -75.81),
					Vector3(-7.20569, 0, -75.482),
					Vector3(15.9, 0, -73.2)
				]
			)
			if sedan:
				# Combined pilot frame 3862. The sedan arrives during the turn.
				box.path = PackedVector3Array(
					[
						Vector3(-8.4, 0, -78),
						Vector3(-8.4, 0, -76.8),
						Vector3(-7.413, 0, -75.569),
						Vector3(-7.201, 0, -75.546),
						Vector3(44.7, 0, -73.2)
					]
				)
			box.approach(town, true)
			box.entering_lot = true
			outbound.position = Vector3(2.4, 0, -66.458 if sedan else -71.741)
			outbound.rotation.y = PI
			outbound.drive(PackedVector3Array([Vector3(2.4, 0, -180)]), outbound.finish_road_exit)
			outbound.approach(town)
			var clear := true
			for tick in int(rate * .6):
				for car in cars:
					car.advance_service(4. / rate)
					clear = clear and not Contacts.surfaces_intersect(box, outbound)
			_expect(
				clear,
				"Box truck waits for %s at %s FPS, reverse %s" % [outbound.model, rate, reverse]
			)
			_expect(
				outbound.position.z < -90 and box.position.x > 10,
				"Both drivers clear the second reader"
			)
			box.free()
			outbound.free()


## Frame 995. The tractor turns away but its hitch swings toward a passing sedan.
func _check_hitch_swing() -> void:
	for rate in [30, 60]:
		for reverse in [false, true]:
			var traffic := RoadTraffic.new()
			var town := MapData.Town.new()
			town.trial_queue_following = true
			town.dock_dir = Vector3.BACK
			var rig := VehicleFactory.from_parts(true, "tractor_aero", 0, "trailer_flatbed", 0)
			var sedan := VehicleFactory.from_parts(false, "sedan_nineties", 0)
			var cars := [rig, sedan] if reverse else [sedan, rig]
			for car in cars:
				car.road_traffic = traffic
				lot.add_child(car)
			rig.position = Vector3(-2.4, 0, -77.951)
			rig.straighten()
			rig.drive(PackedVector3Array([Vector3(-23.1, 0, -73.2)]))
			rig.path = PackedVector3Array(
				[
					Vector3(-2.4, 0, -76.8),
					Vector3(-3.119, 0, -75.58),
					Vector3(-3.5918, 0, -75.462),
					Vector3(-23.1, 0, -73.2)
				]
			)
			rig.approach(town, true)
			rig.entering_lot = true
			sedan.position = Vector3(2.4, 0, -76.656)
			sedan.rotation.y = PI
			sedan.drive(PackedVector3Array([Vector3(2.4, 0, -180)]), sedan.finish_road_exit)
			sedan.approach(town)
			var clear := true
			for tick in int(rate * .6):
				for car in cars:
					car.advance_service(4. / rate)
					clear = clear and not Contacts.surfaces_intersect(rig, sedan)
			_expect(clear, "Hitch swings clear of sedan at %s FPS, reverse %s" % [rate, reverse])
			_expect(sedan.position.z < -90 and rig.position.x < -20, "Both drivers leave the aisle")
			rig.free()
			sedan.free()


## Frame 1105. The earlier sedan must clear the adjacent pickup's turning path.
func _check_adjacent_readers() -> void:
	var aisle := BoothAisleReservations.new()
	var first := Vector3(-1.2, 0, -75.558)
	var second := Vector3(-7.2, 0, -75.558)
	var lane := Vector3(59.1, 0, -73.2)
	var next := Vector3(66.3, 0, -73.2)
	_expect(aisle.allows(1, first, next, 5.05), "First sedan takes the aisle")
	_expect(not aisle.allows(2, second, lane, 5.7), "Adjacent pickup holds")
	_expect(aisle.allows(2, second, lane), "Default roads keep the prior rule")
	_expect(aisle.allows(1, first + Vector3.RIGHT * 3., next), "The first sedan proceeds")
	_expect(aisle.allows(2, second, lane, 5.7), "The pickup can follow once clear")


## Combined slip pilot, frame 1285. The van has released its aisle request
## but is still sideways across the approaching sedan's lane.
func _check_parking_handoff() -> void:
	for rate in [30, 60]:
		for reverse in [false, true]:
			var traffic := RoadTraffic.new()
			var town := MapData.Town.new()
			town.trial_queue_following = true
			var van := VehicleFactory.from_parts(false, "van_overland", 0)
			var sedan := VehicleFactory.from_parts(false, "sedan_compact", 0)
			var cars := [van, sedan] if reverse else [sedan, van]
			for car: Vehicle in cars:
				car.road_traffic = traffic
				lot.add_child(car)
			van.position = Vector3(-8.7, 0, -73.2)
			van.rotation.y = atan2(3.223, 1.357)
			van.park_in_lane(Vector3(-8.7, 0, -59.9), 0.)
			sedan.position = Vector3(-8.4, 0, -80.513)
			sedan.drive(
				PackedVector3Array(
					[Vector3(-8.4, 0, -78), Vector3(-8.4, 0, -75.6), Vector3(37.5, 0, -73.2)]
				)
			)
			sedan.approach(town, true)
			sedan.entering_lot = true
			var clear := true
			for tick in int(rate * .4):
				for car: Vehicle in cars:
					if not car.path.is_empty():
						car.advance_service(4. / rate)
						clear = clear and not Contacts.surfaces_intersect(sedan, van)
			_expect(clear, "Parking van clears sedan at %s FPS, reverse %s" % [rate, reverse])
			_expect(van.path.is_empty() and sedan.position.x > 5, "Both clear the handoff")
			sedan.free()
			van.free()
