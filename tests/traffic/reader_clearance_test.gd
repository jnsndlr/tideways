extends "res://tests/rule_test_case.gd"
## Seed 777, Lumber Bay. Reuse the remaining rounded waypoints at the start
## of ticks 867 (reefer parking) and 1282 (minivan crossing the next reader).
const Sweep = preload("res://tests/traffic/junction_sweep.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	for truck in [true, false]:
		for fps in [30, 60]:
			for reverse in [false, true]:
				pair(truck, fps, reverse)
	for fps in [30, 60]:
		for reverse in [true, false]:
			parking_pickup(fps, reverse)
	flatbed_clearance()
	parking_clearance()
	finish()


func pair(truck: bool, fps: int, reverse: bool) -> void:
	var lot = Node3D.new()
	root.add_child(lot)
	var traffic = RoadTraffic.new()
	var town = MapData.Town.new()
	town.trial_queue_following = true
	var ahead = VehicleFactory.from_parts(truck, "truck_reefer" if truck else "minivan_ev", 0)
	var car = VehicleFactory.from_parts(false, "suv_nineties" if truck else "suv_crossover", 0)
	ahead.speed = 20. if truck else 24.
	ahead.position = (
		Vector3(-1789.686, 3.6, -1444.374) if truck else Vector3(-1786.736, 3.6, -1454.406)
	)
	ahead.rotation.y = .817932 if truck else 8.632136
	ahead.path = PackedVector3Array(
		[Vector3(-1770.834, 3.6, -1426.711) if truck else Vector3(-1750.197, 3.6, -1490.419)]
	)
	if truck:
		ahead.resume_parking(.817933)
	else:
		ahead.approach(town, true)
		ahead.entering_lot = true
	car.position = (
		Vector3(-1797.786, 3.6, -1444.231) if truck else Vector3(-1792.481, 3.603357, -1455.626)
	)
	car.rotation.y = 1.041958 if truck else .817924
	car.path = PackedVector3Array(
		(
			[
				Vector3(-1797.719, 3.6, -1444.192),
				Vector3(-1797.5, 3.6, -1444.116),
				Vector3(-1797.282, 3.6, -1444.091),
				Vector3(-1797.065, 3.6, -1444.118),
				Vector3(-1796.848, 3.6, -1444.197),
				Vector3(-1796.631, 3.6, -1444.327),
				Vector3(-1796.414, 3.6, -1444.509),
				Vector3(-1764.966, 3.6, -1474.656)
			]
			if truck
			else [
				Vector3(-1790.827, 3.6, -1454.076),
				Vector3(-1789.951, 3.6, -1453.256),
				Vector3(-1789.699, 3.6, -1453.052),
				Vector3(-1789.442, 3.6, -1452.91),
				Vector3(-1789.18, 3.6, -1452.829),
				Vector3(-1788.914, 3.6, -1452.809),
				Vector3(-1788.643, 3.6, -1452.85),
				Vector3(-1788.368, 3.6, -1452.953),
				Vector3(-1788.088, 3.6, -1453.118),
				Vector3(-1779.735, 3.6, -1458.894)
			]
		)
	)
	car.approach(town, true)
	car.entering_lot = true
	for c in [car, ahead]:
		c.road_traffic = traffic
		lot.add_child(c)
		c.resume_drive(Callable())
	var a = car.get_child(0) as MeshInstance3D
	var b = ahead.get_child(0) as MeshInstance3D
	var hits = 0
	var start = car.position
	for tick in range(fps / 4):
		var t = a.global_transform
		var u = b.global_transform
		for c in [car, ahead] if reverse else [ahead, car]:
			if not c.path.is_empty():
				c.advance_service(4. / fps)
		var m = Sweep.Motion.new(t, a.global_transform, a.mesh)
		var n = Sweep.Motion.new(u, b.global_transform, b.mesh)
		if (
			Sweep.Samples.surfaces_intersect(car, ahead)
			or (Sweep.gap(m, n) <= 0 and Sweep.first_contact(m, n) > 0)
		):
			hits += 1
	check(
		(
			hits == 0
			and car.path.size() <= 1
			and car.position.distance_to(start) > Vehicle.TURN_RADIUS
		),
		"%s fps %s reverse %s hits %s" % [ahead.model, fps, reverse, hits]
	)
	car.free()
	ahead.free()
	lot.free()


## Tick 974 in the wider pilot. At the end of the flatbed's turn the
## current pose is clear, but the trailer is still sweeping past the van.
func flatbed_clearance() -> void:
	var front := Vector3(-1785.271, 3.6, -1455.448)
	var heading := Vector3(sin(-2.323656), 0, cos(-2.323656))
	var forward := Vector3(sin(-.637434), 0, cos(-.637434))
	var nose := Vector3(-1791.092, 3.6, -1449.712) + forward * 5.796
	var pin := Vector3(-1789.067, 5.1372, -1452.446)
	var next_pin := Vector3(-1790.654, 5.1372, -1450.303)
	var hold := BoothAisleReservations.committed_turn(front, heading, nose, forward, pin, INF)
	var release := BoothAisleReservations.committed_turn(
		front, heading, nose + next_pin - pin, forward, next_pin, INF
	)
	check(is_zero_approx(hold), "Wait for the swinging trailer corner")
	check(is_inf(release), "Release after the flatbed clears")


## Tick 5645. The truck has released its reservation but still faces
## across the aisle. Its rear will swing into the pickup's approach.
func parking_clearance() -> void:
	var truck := VehicleFactory.from_parts(true, "truck_box", 0)
	var pickup := VehicleFactory.from_parts(false, "pickup_trail", 0)
	truck.position = Vector3(-1796.554, 3.6, -1440.943)
	truck.rotation.y = -.443176
	truck.path = PackedVector3Array([Vector3(-1775.757, 3.6, -1421.457)])
	truck.resume_parking(.817933)
	pickup.position = Vector3(-1802.859, 3.6, -1448.906)
	pickup.rotation.y = .817933
	pickup.path = PackedVector3Array(
		[Vector3(-1796.414, 3.6, -1444.509), Vector3(-1764.966, 3.6, -1474.656)]
	)
	var step := pickup.speed * 4. / 30.
	check(
		is_zero_approx(BoothAisleReservations.reader_limit(pickup, truck, step)),
		"Hold before the truck pivots"
	)
	truck.position = Vector3(-1790.717, 3.6, -1435.473)
	truck.rotation.y = .817933
	check(
		BoothAisleReservations.reader_limit(pickup, truck, step) == step,
		"Resume after the rear clears"
	)
	truck.free()
	pickup.free()


## Lumber Bay 2526. The pickup can already have advanced when the SUV
## tests its turn. Clear endpoints still allow the corners to intersect.
func parking_pickup(fps: int, reverse: bool) -> void:
	var lot := Node3D.new()
	root.add_child(lot)
	var site := MapData.Town.new()
	site.trial_queue_following = true
	site.trial_paired_readers = true
	var traffic := RoadTraffic.new()
	var car := VehicleFactory.from_parts(false, "suv_threerow", 0)
	var pickup := VehicleFactory.from_parts(false, "pickup_trail", 0)
	car.position = Vector3(-32.38611, 0, -75.25244)
	pickup.position = Vector3(-37.5, 0, -71.6272)
	car.rotation.y = atan2(-5.11389, .85244)
	car.path = PackedVector3Array([Vector3(-37.5, 0, -74.4)])
	pickup.path = PackedVector3Array([Vector3(-37.5, 0, -35)])
	pickup.resume_parking(0.)
	car.approach(site, true)
	car.entering_lot = true
	for c: Vehicle in [pickup, car]:
		c.speed = 24.
		c.road_traffic = traffic
		lot.add_child(c)
		c.resume_drive(Callable())
	var a := car.get_child(0) as MeshInstance3D
	var b := pickup.get_child(0) as MeshInstance3D
	for tick in range(fps / 5):
		var t := a.global_transform
		var u := b.global_transform
		for c: Vehicle in [car, pickup] if reverse else [pickup, car]:
			if not c.path.is_empty():
				c.advance_service(4. / fps)
		var m := Sweep.Motion.new(t, a.global_transform, a.mesh)
		var n := Sweep.Motion.new(u, b.global_transform, b.mesh)
		check(Sweep.gap(m, n) > 0 or Sweep.first_contact(m, n) <= 0, "Clear pickup through turn")
	check(car.path.is_empty(), "SUV completes turn")
	lot.free()
