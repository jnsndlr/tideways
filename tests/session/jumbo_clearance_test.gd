extends "res://tests/support/company_snapshot_case.gd"
## Exercise the installed hull and the real pilot selection, including a saved descent.
const Measurement = preload("res://tests/support/ferry_waterline_measurement.gd")

var hull: TriangleMesh


func _initialize() -> void:
	run.call_deferred()


func network() -> Simulation:
	var region := TinyRegion.build()
	var scenario := Scenario.from_network(region.map, ["Pilot"], [5])
	var settings := SessionLaunchOptions.new(["--jumbo-clearance"]).simulation
	var sim := Simulation.new(VehicleFactory.create, true, true, Passenger.create, settings)
	root.add_child(sim)
	sim.setup(region.map, region.terrain, scenario)
	return sim


func run() -> void:
	var standard := SessionLaunchOptions.new([]).simulation.hulls
	var pilot := SessionLaunchOptions.new(["--jumbo-clearance"]).simulation.hulls
	var classic := (
		SessionLaunchOptions.new(["--jumbo-clearance", "--classic-ferry"]).simulation.hulls
	)
	check(not classic.of(5).wide_jumbo, "No pilot without its authored hull")
	for size in range(1, 5):
		check(not pilot.of(size).wide_jumbo, "No change below size five")
		check(Models.ferry(standard.of(size)) == Models.ferry(pilot.of(size)), "Reuse smaller hull")
	check_shared_slip(standard, pilot)
	var original := standard.of(5)
	var wide := pilot.of(5)
	check(wide.wide_jumbo and not original.wide_jumbo, "Opt in only")
	check(wide.capacity == 196 and wide.blocked == original.blocked, "Keep all parking slots")
	check(Models.ferry(wide) != Models.ferry(original), "Separate hull caches")
	check(
		Models.ferry_thin_shadow(wide) != Models.ferry_thin_shadow(original),
		"Separate rail shadows"
	)
	var widths := Measurement.measure(
		FerryHullAssets.JUMBO_GLB, "widefixed", HullWaterline.STATIONS, FerryClass.MID_CAR_DECK
	)
	var profile := wide.waterline()
	for station in HullWaterline.STATIONS:
		check(
			absf(profile[station + 2] - widths[station + 1] * FerryClass.MID_SCALE) < .0001,
			"Measured wide bow"
		)
	hull = Models.ferry(wide).generate_triangle_mesh()
	for reverse in [false, true]:
		parked_trucks(wide, reverse)
		resume_descent(reverse)
	finish()


## A broader angle here lets small ferries swing too far as their trucks unload.
func check_shared_slip(standard: FerryHullCatalog, pilot: FerryHullCatalog) -> void:
	var original := SlipGuides.new(0., Transform3D.IDENTITY, standard)
	var revised := SlipGuides.new(0., Transform3D.IDENTITY, pilot)
	original.fit(5)
	revised.fit(5)
	for i in original.walls.size():
		check(original.walls[i].a == revised.walls[i].a, "Same inner wall corner")
		check(original.walls[i].b == revised.walls[i].b, "Keep wing-wall angle")
	check(original.inner_caps == revised.inner_caps, "Keep inner fenders")
	check(original.outer_caps == revised.outer_caps, "Keep outer fenders")
	original.free()
	revised.free()


func parked_trucks(wide: FerryClass, reverse: bool) -> void:
	var ferry := Ferry.new()
	ferry.fc = wide
	root.add_child(ferry)
	var rig := VehicleFactory.from_parts(true, "tractor_longnose", 0, "trailer_reefer", 0)
	ferry.add_child(rig)
	for lane in range(4, 8):
		var slot := (wide.rows - 1) * wide.lanes + lane if reverse else lane
		rig.park_on_deck(ferry.parked_pose(slot, rig, not reverse))
		check(clear(ferry, rig), "Longnose parked clear of the bow in lane %d" % lane)
	ferry.free()


func resume_descent(reverse: bool) -> void:
	var sim := network()
	_empty_queues(sim)
	var ferry := sim.ferries[0]
	if reverse:
		ferry.start_staggered(2)
	var port := ferry.here()
	var suv := _enqueue_vehicle(port, VehicleFactory.from_parts(false, "suv_threerow", 0))
	_enqueue(port, 1)
	_enqueue(port, 2)
	_enqueue(ferry.destination(), 3)
	var found := false
	for tick in 3000:
		_step(ferry)
		if not is_instance_valid(suv):
			break
		var local := ferry.to_local(suv.global_position)
		if not suv.is_leaving_terminal() or local.y < 3.65 or absf(local.z) < 60.:
			continue
		check(local.z < 0 if reverse else local.z > 0, "Exercise opposite ramp ends")
		var copy := CompanySnapshot.restore(_save(sim), network, VehicleFactory.from_parts)
		check(copy != null, "Continue while SUV is on the ramp")
		if copy:
			compare_descent(ferry, suv, copy)
			copy.free()
		found = true
		break
	check(found, "Reach the upper ramp")
	sim.free()


func compare_descent(ferry: Ferry, suv: Vehicle, copy: Simulation) -> void:
	var peer: Vehicle
	for car: Vehicle in copy.traffic.get_children():
		if car.model == suv.model and car.is_leaving_terminal():
			peer = car
	check(peer != null, "Keep the SUV in transit")
	if not peer:
		return
	var samples := 0
	for frame in 400:
		_step(ferry)
		_step(copy.ferries[0])
		check(peer.global_position.distance_to(suv.global_position) < .005, "Same restored path")
		check(absf(copy.ferries[0].landing.lie - ferry.landing.lie) < .00001, "Same hull angle")
		if absf(ferry.to_local(suv.global_position).z) < 94.:
			check(clear(ferry, suv), "SUV clears the rail and shell")
			samples += 1
		if copy.ledger.cars_total >= 4:
			break
	check(samples >= 4, "Sample the moving descent")
	for world in [ferry.sim, copy]:
		check(world.ledger.cars_total == 4 and world.ledger.revenue_total == 72., "Charge once")


## Ignore the main deck and the inclined driving surface. Count any vehicle
## edge that cuts through a rail, stair, shoulder or rescue-boat enclosure.
func clear(ferry: Ferry, car: Vehicle) -> bool:
	var fc := ferry.fc
	for part: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if not part.mesh or not part.is_visible_in_tree():
			continue
		var relative := ferry.global_transform.affine_inverse() * part.global_transform
		var points := relative * part.mesh.get_faces()
		for i in range(0, points.size(), 3):
			for j in 3:
				var hit := hull.intersect_segment(points[i + j], points[i + (j + 1) % 3])
				if hit.is_empty() or hit.position.y < 3.65:
					continue
				var t := inverse_lerp(fc.ramp_top.y, fc.ramp_foot.y, absf(hit.position.z))
				var floor_y := lerpf(fc.upper_y, Layout.DECK_Y, clampf(t, 0., 1.))
				if absf(hit.normal.y) < .98 or absf(floor_y - hit.position.y) > .02:
					return false
	return true
