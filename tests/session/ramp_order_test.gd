extends "res://tests/support/company_snapshot_case.gd"
## Adjacent deck lanes converge onto a single exit at Lumber Bay.
const Contacts = preload("res://tests/traffic/vehicle_contact_samples.gd")


func _initialize() -> void:
	run.call_deferred()


func network() -> Simulation:
	var region := TinyRegion.build()
	region.map.towns[0].trial_ramp_order = true
	return region.start(root)


func run() -> void:
	var site := MapData.Town.new()
	site.dock_dir = Vector3.RIGHT
	var front := Vector3(35., 3., Layout.SLIP_SPACING)
	var rear := Vector3(34., 3., Layout.SLIP_SPACING + 5.)
	check(
		Vehicle.StreetPriority.ramp_room(site, front, rear) == 0., "Hold through the diagonal merge"
	)
	check(
		is_inf(
			Vehicle.StreetPriority.ramp_room(site, front, rear + Vector3.BACK * Layout.SLIP_SPACING)
		),
		"Independent slips"
	)
	check(
		is_inf(Vehicle.StreetPriority.ramp_room(site, Vector3.ZERO, rear)), "Release after the ramp"
	)
	var jumbo := FerryClass.new(5, true)
	for side: float in [-1., 1.]:
		var inner := side * absf(jumbo.cols[5])
		check(FerryUnloading.bow_lane(jumbo, side * 9.) == inner, "Merge inside bow rail")
		check(FerryUnloading.bow_lane(jumbo, inner) == inner, "Keep inner lane")
	var hinge := site.dock_dir * Layout.RAMP_HINGE_U
	check(Vehicle.StreetPriority.on_span_exit(site, site, hinge, -site.dock_dir), "Guard exit")
	check(not Vehicle.StreetPriority.on_span_exit(site, site, hinge, site.dock_dir), "Inbound")
	check(
		not Vehicle.StreetPriority.on_span_exit(site, site, front, -site.dock_dir), "Beyond hinge"
	)
	for fps in [30, 60]:
		for reverse in [true, false]:
			replay(fps, reverse)
	finish()


func replay(fps: int, reverse: bool) -> void:
	var live := network()
	_empty_queues(live)
	var term: Terminal = live.terminals[0]
	var truck := VehicleFactory.from_parts(true, "truck_step", 0)
	var suv := VehicleFactory.from_parts(false, "suv_crossover", 0)
	var offset := Vector3.LEFT * Layout.SLIP_SPACING
	for car: Vehicle in [truck, suv]:
		car.road_traffic = live.road_traffic
		live.traffic.add_child(car)
		car.dest = term.town.id
		var start := Vector3(3., 3., 34.) if car == truck else Vector3(-3., 3., 42.)
		car.position = term.to_global(start + offset)
		car.basis = term.basis.rotated(Vector3.UP, PI).scaled(car.scale)
		car.drive(
			PackedVector3Array(
				[
					term.to_global(offset + Vector3(3., 3., 28.)),
					term.to_global(offset + Vector3(3., 3., -80.))
				]
			),
			car.finish_road_exit
		)
		car.approach(term.town)
	suv.leader = truck
	var pair := live.traffic.get_children()
	var dt := 4. / fps
	var initial := suv.position
	advance(pair, reverse, dt)
	if reverse:
		check(
			suv.position.is_equal_approx(initial),
			"Wait for the assigned truck before steering across"
		)
	var copy := CompanySnapshot.restore(_save(live), network, VehicleFactory.from_parts)
	check(copy != null, "Continue on the moving ramp")
	if copy:
		var restored := copy.traffic.get_children()
		check(restored.size() == 2, "Both vehicles retained")
		if restored.size() == 2:
			check(restored[1].leader == restored[0], "Keep assigned leader")
			for tick in int(fps * .5):
				advance(pair, reverse, dt)
				advance(restored, reverse, dt)
				for i in 2:
					check(
						pair[i].position.distance_to(restored[i].position) < .001,
						"Same exit after Continue"
					)
			check(term.to_local(suv.position).z < 15., "SUV follows onto span")
		copy.free()
	live.free()


func advance(pair: Array, reverse: bool, dt: float) -> void:
	for i in [1, 0] if reverse else [0, 1]:
		pair[i].advance_service(dt)
		check(not Contacts.surfaces_intersect(pair[0], pair[1]), "Keep the truck and SUV clear")
