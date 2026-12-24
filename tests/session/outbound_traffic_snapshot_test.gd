extends "res://tests/support/company_snapshot_case.gd"
const Samples = preload("res://tests/traffic/vehicle_contact_samples.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var live := _world()
	_empty_queues(live)
	var ferry := live.ferries[0]
	_enqueue(ferry.here(), 1)
	_enqueue(ferry.here(), 3)
	var saw_first := false
	var saw_pair := false
	var saw_loading := false
	for frame in 10000:
		_step(ferry)
		var rows: Array = OutboundTrafficSnapshot.capture(live)
		if rows.size() == 1 and not saw_first:
			saw_first = true
			# Interleave an incoming car between the two exits in scene order.
			ferry.here()._spawn_car()
		if rows.size() == 2 and not saw_pair:
			saw_pair = true
			_compare_pair(live, rows)
		if saw_pair and not rows.is_empty() and ferry.state == FerryVoyage.State.LOADING:
			var saved := _save(live)
			if not saved.is_empty():
				var fresh := CompanySnapshot.restore(saved, _world, VehicleFactory.from_parts)
				check(
					fresh != null,
					"A new loading phase and remaining outbound roads restore together"
				)
				if fresh != null:
					check(
						fresh.ledger.cars_total == 2 and fresh.ledger.revenue_total == 36,
						"Departed customers pay no second fare on reopening"
					)
					check(
						OutboundTrafficSnapshot.capture(fresh).size() == rows.size(),
						"Every outgoing vehicle is still present on the reopened road"
					)
					fresh.free()
				saw_loading = true
				break
	check(
		saw_first and saw_pair and saw_loading,
		"Exercise two actual discharges and the next loading phase"
	)
	live.free()
	_overflow()
	_two_sites()
	for fps in [30, 60]:
		_exit_bend(fps)
		_exit_bend(fps, true)
		_madrona_exit(fps)
		_madrona_camper(fps)
	finish()


func _compare_pair(live: Simulation, rows: Array) -> void:
	var fresh := _world()
	var ferry := live.ferries[0]
	var hull := fresh.ferries[0]
	hull.at_a = ferry.at_a
	hull.state = FerryVoyage.State.UNLOADING
	var target := hull.here()
	var saved_lot := TerminalHoldingSnapshot.capture(ferry.here())
	check(
		TerminalHoldingSnapshot.restore(saved_lot, target, VehicleFactory.from_parts),
		"Restore the incoming car before inserting the discharged stream"
	)
	var records: Array = JSON.parse_string(JSON.stringify(rows, "", true, true))
	check(
		(
			records[0].road_ahead < records[1].road_ahead
			and records[1].leader == 0
			and records[1].last_sent_by == hull.fleet_key
		),
		"Two departures retain their order around the incoming car and their ferry"
	)
	if not OutboundTrafficSnapshot.restore(records, fresh, VehicleFactory.from_parts):
		check(false, "Rebuild both outgoing actors")
		fresh.free()
		return
	check(
		(
			hull.dock_service.dispatch_leader != ferry.dock_service.dispatch_leader
			and hull.dock_service.dispatch_leader.model == ferry.dock_service.dispatch_leader.model
		),
		"Reconnect the hull to its own restored last discharge"
	)
	var original := _active_cars(live)
	var copy := _active_cars(fresh)
	check(original.size() == copy.size(), "Same active traffic at the checkpoint")
	for i in mini(original.size(), copy.size()):
		check(
			(
				original[i].position.is_equal_approx(copy[i].position)
				and original[i].path == copy[i].path
			),
			"Actual source processing order, exact positions and rounded paths survive"
		)
		original[i].advance_service(0.025)
		copy[i].advance_service(0.025)
		check(original[i].position.is_equal_approx(copy[i].position), "Next traffic step matches")
	check(
		hull._last_vehicle_clear_of_lot() == ferry._last_vehicle_clear_of_lot(),
		"Lot clearance uses the restored last vehicle"
	)
	_check_shifted_exit(hull)
	var ledger := fresh.ledger.snapshot(fresh.map.routes)
	for frame in 6000:
		for car in _active_cars(fresh):
			car.advance_service(DT)
		if OutboundTrafficSnapshot.capture(fresh).is_empty():
			break
	check(
		(
			OutboundTrafficSnapshot.capture(fresh).is_empty()
			and hull.dock_service.dispatch_leader.is_queued_for_deletion()
		),
		"Both discharged vehicles leave at the end of their saved roads"
	)
	check(fresh.ledger.snapshot(fresh.map.routes) == ledger, "Finishing the exits posts no fare")
	fresh.free()


func _active_cars(sim: Simulation) -> Array[Vehicle]:
	var cars: Array[Vehicle] = []
	for car: Vehicle in sim.traffic.get_children():
		if not car.path.is_empty() and not car.is_queued_for_deletion():
			cars.append(car)
	return cars


func _overflow() -> void:
	var sim := _world()
	_empty_queues(sim)
	var port := sim.ferries[0].here()
	var dest := port.lane_keys()[0]
	var lanes: Array = port.lanes[dest]
	# No lane can take this guest on redirection.
	port.lanes[dest] = []
	var car := sim.make_vehicle()
	car.dest = dest
	car.lane_v = -12
	car.position = port.lot_point(car.lane_v, Layout.LANE_HEAD)
	port._redirect_guest(car)
	port.lanes[dest] = lanes
	var rows: Array = JSON.parse_string(
		JSON.stringify(OutboundTrafficSnapshot.capture(sim), "", true, true)
	)
	check(
		rows.size() == 1 and rows[0].last_sent_by == "",
		"Overflow heading home has no dispatching hull"
	)
	var fresh := _world()
	if rows.size() == 1:
		var malformed := rows.duplicate(true)
		malformed[0].leader = 0
		check(
			not OutboundTrafficSnapshot.restore(malformed, fresh, VehicleFactory.from_parts),
			"Reject a cyclic traffic leader"
		)
		check(
			OutboundTrafficSnapshot.restore(rows, fresh, VehicleFactory.from_parts),
			"Resume the turned-away vehicle on its exit path"
		)
	fresh.free()
	sim.free()


func _two_sites() -> void:
	var live := _world()
	var fresh := _world()
	_empty_queues(live)
	_empty_queues(fresh)
	var sites := live.terminals.values()
	for term: Terminal in sites:
		var target := fresh.map.town_by_key(term.town.key)
		term.town.plaza = RefCounted.new()
		target.plaza = RefCounted.new()
		var car := live.make_vehicle()
		car.dest = term.lane_keys()[0]
		car.drive(PackedVector3Array([Vector3(10, 0, 10)]), car.finish_road_exit)
		car.approach(term.town)
	var rows: Array = JSON.parse_string(JSON.stringify(OutboundTrafficSnapshot.capture(live)))
	check(rows.size() >= 2, "Exercise distinct departure sites")
	var bad := rows.duplicate(true)
	bad[0].road_site = "missing"
	check(
		not OutboundTrafficSnapshot.restore(bad, fresh, VehicleFactory.from_parts),
		"Reject an unknown road owner"
	)
	check(
		OutboundTrafficSnapshot.restore(rows, fresh, VehicleFactory.from_parts),
		"Restore simultaneous exits"
	)
	var active := _active_cars(fresh)
	check(active.size() == sites.size(), "Restore one car per site")
	for i in mini(active.size(), sites.size()):
		var expected := fresh.map.town_by_key(sites[i].town.key)
		check(
			active[i].plaza == expected.plaza,
			"Use the rebuilt departure junction, not the ticket destination"
		)
		active[i].drive(PackedVector3Array([Vector3.ZERO]))
		check(active[i].plaza == null, "A new drive releases the old junction")
	live.free()
	fresh.free()


func _check_shifted_exit(hull: Ferry) -> void:
	var term := hull.here()
	var town := term.town
	var bays := town.approach_bays
	var plan := town.plaza
	var car := hull.dock_service.dispatch_leader
	var start := car.global_position
	var site := car.road_site
	# Only this driver's position decides the check.
	var others := {}
	for other: Vehicle in term.sim.moving_vehicles:
		if other != car:
			others[other] = other.road_site
			other.road_site = ""
	town.approach_bays = 8
	town.plaza = preload("res://scripts/map/terminal_junction.gd").new()
	car.road_site = town.key
	var line := term.lot_point(Layout.EXIT_V, Layout.LANE_HEAD)
	car.global_position += line + term.global_basis.z - car.tail_position()
	check(
		hull.boarding.forecourt_busy(term),
		"A restored tail still in the raised lot blocks vehicle dispatch"
	)
	car.global_position -= term.global_basis.z * 2.0
	check(
		not hull.boarding.forecourt_busy(term), "Release when the rear passes the actual lane heads"
	)
	car.road_site = site
	for other: Vehicle in others:
		other.road_site = others[other]
	car.global_position = start
	town.approach_bays = bays
	town.plaza = plan


## A discharged sedan catches an unrelated reefer rounding the next bend.
## Restore before the sedan would cross the swinging tail (seed 123, frame 2628).
func _exit_bend(fps: int, articulated := false) -> void:
	var live := _world()
	var fresh := _world()
	var town := live.ferries[0].here().town
	for sim in [live, fresh]:
		_empty_queues(sim)
		sim.map.town_by_key(town.key).trial_exit_bends = true
	var truck := (
		VehicleFactory.from_parts(true, "tractor_day", 0, "trailer_flatbed", 0)
		if articulated
		else VehicleFactory.from_parts(true, "truck_reefer", 0)
	)
	var car := VehicleFactory.from_parts(
		false, "pickup_fullsize" if articulated else "sedan_boxy", 0
	)
	if articulated:
		_lumber_bend(truck, car)
	else:
		truck.position = Vector3(-442.1172, 15.81912, 1957.452)
		truck.rotation.y = -.82434
		car.position = Vector3(-440.4828, 16.54866, 1948.793)
		car.rotation.y = .11444
		var road := PackedVector3Array(
			[
				Vector3(-442.6788, 15.75331, 1957.972),
				Vector3(-449.1355, 14.89367, 1964.708),
				Vector3(-464., 14., 1980.)
			]
		)
		truck.path = road
		car.path = (
			PackedVector3Array(
				[Vector3(-439.8303, 16.12739, 1954.47), Vector3(-440.7487, 15.95182, 1956.392)]
			)
			+ road
		)
	for driver: Vehicle in [truck, car]:
		driver.road_traffic = live.road_traffic
		driver.dest = town.id
		driver.approach(town)
		driver.resume_drive(driver.finish_road_exit)
		live.traffic.add_child(driver)
	var rows: Array = OutboundTrafficSnapshot.capture(live)
	check(
		car.exit_site == town and truck.exit_site == town, "Apply exit clearance to both vehicles"
	)
	if not articulated:
		check(
			(
				Vehicle.StreetPriority.exit_width(car, truck, car.basis.z, truck.basis.z)
				> Vehicle.FOLLOW_WIDTH
			),
			"Keep room for truck width"
		)
		check(
			Vehicle.StreetPriority.exit_width(truck, car, truck.basis.z, car.basis.z) == 0.,
			"Do not make both drivers wait"
		)
	var ok := OutboundTrafficSnapshot.restore(rows, fresh, VehicleFactory.from_parts)
	check(ok, "Continue at exit bend")
	if ok:
		var copy := _active_cars(fresh)
		check(copy[1].exit_site == fresh.map.town_by_key(town.key), "Rebuild the exit owner")
		var hits := 0
		for tick in int(fps * (.35 if articulated else .25)):
			for i in 2:
				var original: Vehicle = [truck, car][i]
				original.advance_service(4. / fps)
				copy[i].advance_service(4. / fps)
				check(
					original.position.is_equal_approx(copy[i].position),
					"Same clearance after Continue"
				)
			if Samples.surfaces_intersect(copy[0], copy[1]):
				hits += 1
		check(hits == 0, "Keep %s clear of %s" % [car.model, truck.model])
		check(
			copy[1].position.x > -410. if articulated else copy[1].position.z > 1956.,
			"Release the follower after the turn"
		)
	live.free()
	fresh.free()


## Lumber Bay frame 3918. Both discharged drivers use the same bend, with
## no direct leader link between the pickup and the flatbed ahead of it.
func _lumber_bend(truck: Vehicle, car: Vehicle) -> void:
	truck.position = Vector3(-401.5365, 13.06127, 1587.167)
	truck.rotation.y = 1.29784
	truck.straighten()
	truck.speed = 20.
	car.position = Vector3(-429.4485, 12.77463, 1576.891)
	car.rotation.y = 1.21177
	truck.path = PackedVector3Array(
		[
			Vector3(-400.644, 13.06241, 1587.417),
			Vector3(-399.7721, 13.07192, 1587.522),
			Vector3(-398.9649, 13.08976, 1587.469),
			Vector3(-398.2224, 13.11591, 1587.258),
			Vector3(-397.5447, 13.15038, 1586.889),
			Vector3(-396.9317, 13.19317, 1586.363),
			Vector3(-396.3834, 13.24428, 1585.678),
			Vector3(-395.8998, 13.30371, 1584.837),
			Vector3(-395.3792, 13.37706, 1583.775),
			Vector3(-394.1965, 13.59531, 1581.117),
			Vector3(-393.2171, 13.88809, 1578.384),
			Vector3(-392.3393, 14.21813, 1575.615),
			Vector3(-390.4147, 14.8782, 1570.124),
			Vector3(-380.5848, 16.93348, 1546.822)
		]
	)
	car.path = (
		PackedVector3Array(
			[
				Vector3(-422.9268, 12.83057, 1579.339),
				Vector3(-409.9506, 13.0868, 1584.209),
				Vector3(-401.5807, 13.06121, 1587.155)
			]
		)
		+ truck.path
	)


## Seed 777, frame 2753. The sedan's destination is beside another convoy's turn.
func _madrona_exit(fps: int) -> void:
	var live := _world()
	var fresh := _world()
	var town := live.ferries[0].here().town
	for sim in [live, fresh]:
		_empty_queues(sim)
		var site: MapData.Town = sim.map.town_by_key(town.key)
		site.trial_merge = true
		site.trial_bend_following = true
	var van := VehicleFactory.from_parts(false, "van_hightop", 0)
	var sedan := VehicleFactory.from_parts(false, "sedan_modern", 0)
	van.position = Vector3(-1514.387, 9.878613, -140.9103)
	van.rotation.y = atan2(-1.216263, .329097)
	van.path = PackedVector3Array(
		[
			Vector3(-1514.865, 9.908037, -140.7809),
			Vector3(-1515.904, 9.994888, -140.3281),
			Vector3(-1519.997, 10.38604, -138.1772),
			Vector3(-1537.008, 11.47033, -129.2372),
			Vector3(-1547.214, 11.93858, -123.8732)
		]
	)
	sedan.position = Vector3(-1516.236, 9.189221, -148.0316)
	sedan.rotation.y = atan2(.496558, 1.158029)
	sedan.path = PackedVector3Array(
		[
			Vector3(-1514.923, 9.48627, -144.9687),
			Vector3(-1514.146, 9.632584, -143.1665),
			Vector3(-1513.362, 9.721998, -141.364),
			Vector3(-1512.574, 9.782963, -139.5612)
		]
	)
	for driver: Vehicle in [van, sedan]:
		driver.road_traffic = live.road_traffic
		driver.dest = town.id
		driver.approach(town)
		driver.resume_drive(driver.finish_road_exit)
		live.traffic.add_child(driver)
	var saved: Array = OutboundTrafficSnapshot.capture(live)
	var ok := OutboundTrafficSnapshot.restore(saved, fresh, VehicleFactory.from_parts)
	check(ok, "Continue before the van turns")
	if ok:
		var copy := _active_cars(fresh)
		check(copy[1].bend_site == fresh.map.town_by_key(town.key), "Restore Madrona street rules")
		var sweep := preload("res://tests/traffic/junction_sweep.gd").new()
		sweep.check_meshes = true
		for tick in range(1 + int(fps * .2)):
			if tick > 0:
				for i in 2:
					var original: Vehicle = [van, sedan][i]
					original.advance_service(4. / fps)
					copy[i].advance_service(4. / fps)
					check(
						original.position.is_equal_approx(copy[i].position),
						"Same turn after Continue"
					)
			sweep.inspect(tick, copy, func(_p): return "Madrona", func(v): return v.model)
			check(not Samples.surfaces_intersect(copy[0], copy[1]), "Sedan clears van")
			if sedan.path.is_empty():
				break
		check(sweep.pairs > 0 and sweep.contacts == 0, "Clear between frames")
		check(sedan.path.is_empty(), "Sedan finishes after the van clears")
	live.free()
	fresh.free()


## With the Lumber Bay spacing pilot the camper meets a departing van
## trailer on the inside of the Madrona bend, seed 777 at frame 2660.
func _madrona_camper(fps: int) -> void:
	var live := _world()
	var fresh := _world()
	var town := live.ferries[0].here().town
	var truck := VehicleFactory.from_parts(true, "tractor_aero", 0, "trailer_van", 0)
	truck.position = Vector3(-1549.129, 4.029, -320.678)
	truck.rotation.y = atan2(-.546154, -1.135481)
	truck.path = PackedVector3Array(
		[
			Vector3(-1549.237, 4.031, -320.903),
			Vector3(-1549.714, 4.042, -321.571),
			Vector3(-1550.276, 4.054, -322.093),
			Vector3(-1550.923, 4.068, -322.469),
			Vector3(-1551.655, 4.084, -322.699),
			Vector3(-1552.471, 4.103, -322.782),
			Vector3(-1553.373, 4.123, -322.719),
			Vector3(-1556.587, 4.257, -321.976),
			Vector3(-1559.621, 4.511, -320.697),
			Vector3(-1595.869, 8.374, -301.647)
		]
	)
	truck.road_traffic = live.road_traffic
	truck.dest = town.id
	for sim in [live, fresh]:
		_empty_queues(sim)
		var site: MapData.Town = sim.map.town_by_key(town.key)
		site.trial_merge = true
		site.trial_bend_following = true
		site.trial_opposing_gap = true
	truck.approach(town)
	truck.resume_drive(truck.finish_road_exit)
	live.traffic.add_child(truck)
	truck.straighten()
	var camper := _approaching_camper(live, town)
	var start := truck.position
	truck.advance_service(4. / fps)
	check(truck.position.is_equal_approx(start), "Wait before sweeping across the camper")
	var rows: Array = OutboundTrafficSnapshot.capture(live)
	var ok := OutboundTrafficSnapshot.restore(rows, fresh, VehicleFactory.from_parts)
	check(ok, "Continue while yielding at the Madrona bend")
	if ok:
		var resumed: Vehicle = _active_cars(fresh)[0]
		var approaching := _approaching_camper(fresh, fresh.map.town_by_key(town.key))
		for tick in int(fps * .95):
			for car: Vehicle in [truck, camper, resumed, approaching]:
				if not car.path.is_empty():
					car.advance_service(4. / fps)
			check(
				truck.position.is_equal_approx(resumed.position),
				"Continue preserves trailer clearance"
			)
			check(not Samples.surfaces_intersect(truck, camper), "Camper clears the trailer")
		check(truck.position.x < -1560., "Truck completes turn after camper passes")
	live.free()
	fresh.free()


func _approaching_camper(sim: Simulation, town: MapData.Town) -> Vehicle:
	var car := VehicleFactory.from_parts(false, "van_camper", 0)
	car.road_traffic = sim.road_traffic
	car.position = Vector3(-1588.552, 7.832, -300.07)
	car.rotation.y = atan2(1.115351, -.586167)
	car.path = PackedVector3Array(
		[
			Vector3(-1554.445, 4.198, -317.995),
			Vector3(-1553.5, 4.05, -318.36),
			Vector3(-1551.496, 3.986, -313.784),
			Vector3(-1530.658, 4.369, -260.567)
		]
	)
	car.approach(town, true)
	car.entering_lot = true
	sim.traffic.add_child(car)
	return car
