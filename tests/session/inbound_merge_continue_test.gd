extends "res://tests/support/company_snapshot_case.gd"
## Two rigid arrivals from different streets converge before the booths.
const Samples = preload("res://tests/traffic/vehicle_contact_samples.gd")


func _initialize() -> void:
	_run.call_deferred()


func _network(inbound_only: bool, entry := false, queue := false) -> Simulation:
	var region := TinyRegion.build()
	region.map.towns[0].trial_merge = not inbound_only and not queue
	region.map.towns[0].trial_queue_following = queue
	region.map.towns[0].trial_uphill_queue = queue and inbound_only
	region.map.towns[0].trial_inbound_merge = inbound_only
	region.map.towns[0].trial_street_entry = entry
	region.map.towns[0].trial_trim_fold = entry
	region.map.towns[0].trial_turn_clearance = entry
	region.map.towns[0].trial_opposing_gap = entry
	return region.start(root)


func _run() -> void:
	_check_entry_scan()
	_tern_turn_clearance()
	_madrona_entry()
	for fps in [30, 60]:
		_occupied_entry(fps)
		_reader_queue(fps)
		_crossing_trailer(fps, false)
		_crossing_trailer(fps, true)
		_folded_entry(fps)
		for reverse in [false, true]:
			for inbound_only in [false, true]:
				_compare(fps, reverse, inbound_only)
	finish()


func _compare(fps: int, reverse: bool, inbound_only: bool) -> void:
	var live := _network(inbound_only)
	_empty_queues(live)
	var port: Terminal = live.terminals[0]
	var lane: TerminalLane = port.lanes[port.lane_keys()[0]][0]
	for side in [false, true]:
		var car := VehicleFactory.from_parts(false, "sedan_boxy" if side else "sedan_modern", 0)
		car.road_traffic = live.road_traffic
		live.traffic.add_child(car)
		car.dest = port.lane_keys()[0]
		lane.reserve_arrival(car.get_instance_id(), car.slots, false)
		var start := Vector3.LEFT * 11. if side else Vector3.FORWARD * 8.
		port.depart_for_lot(
			car,
			lane,
			PackedVector3Array(
				[start, Vector3.ZERO, Vector3.BACK * 60., Vector3.BACK * 65., Vector3.BACK * 70.]
			)
		)
	var pair := live.traffic.get_children()
	var dt := 4. / fps
	for tick in int(fps / 15.):
		_step_pair(pair, reverse, dt)
	check(pair[1].position.x < -5., "Side street holds before the merge")
	var saved := _save(live)
	var copy := CompanySnapshot.restore(
		saved, _network.bind(inbound_only), VehicleFactory.from_parts
	)
	check(copy != null, "Restore inbound pair")
	if copy:
		var restored := copy.traffic.get_children()
		check(restored.size() == 2, "Both approaching cars reopen")
		if restored.size() == 2:
			for tick in int(fps * .5):
				_step_pair(pair, reverse, dt)
				_step_pair(restored, reverse, dt)
				for i in 2:
					check(
						pair[i].position.distance_to(restored[i].position) < .001,
						"Same release on Continue"
					)
			check(
				pair[0].position.z > pair[1].position.z and pair[1].position.z > 10.,
				"Nearer car clears first and side street releases"
			)
		copy.free()
	live.free()


func _step_pair(cars: Array, reverse: bool, dt: float) -> void:
	for i in [1, 0] if reverse else [0, 1]:
		cars[i].advance_service(dt)
	check(not Samples.surfaces_intersect(cars[0], cars[1]), "Sedans clear through merge")


## A newly reserved driver must not appear inside a passing vehicle.
## Lumber Bay 777. Save just before recovery would drive through the stopped pickup.
func _reader_queue(fps: int) -> void:
	var build := _network.bind(false, false, true)
	var live: Simulation = build.call()
	_empty_queues(live)
	var port: Terminal = live.terminals[0]
	var lane: TerminalLane = port.lanes[port.lane_keys()[0]][0]
	for front in [true, false]:
		var car := VehicleFactory.from_parts(
			false, "pickup_princess" if front else "sedan_modern", 0
		)
		car.road_traffic = live.road_traffic
		live.traffic.add_child(car)
		car.dest = port.lane_keys()[0]
		lane.reserve_arrival(car.get_instance_id(), car.slots, false)
		var start := Vector3.BACK * 12. if front else Vector3.ZERO
		port.depart_for_lot(
			car,
			lane,
			PackedVector3Array([start, Vector3.BACK * 60., Vector3.BACK * 65., Vector3.BACK * 70.])
		)
	var dt := 4. / fps
	var follower: Vehicle = live.traffic.get_child(1)
	for tick in fps - 2:
		follower.advance_service(dt)
	check(follower.drive_motion().held > 3., "Follower held before timeout")
	var saved := _save(live)
	var copy := CompanySnapshot.restore(saved, build, VehicleFactory.from_parts)
	check(copy != null, "Restore stopped booth queue")
	if copy:
		check(_save(copy) == saved, "Keep the wait and both lane reservations")
		var stop := follower.position
		for sim in [live, copy]:
			var pair: Array = sim.traffic.get_children()
			for tick in fps:
				pair[1].advance_service(dt)
			check(pair[1].position.is_equal_approx(stop), "No recovery through the queue")
			for tick in int(fps * .3):
				_step_pair(pair, false, dt)
			check(pair[1].position.z > stop.z + 5., "Follower releases behind moving pickup")
		check(follower.position.is_equal_approx(copy.traffic.get_child(1).position), "Same release")
		copy.free()
	live.free()


func _occupied_entry(fps: int) -> void:
	var live := _network(true, true)
	_empty_queues(live)
	var port: Terminal = live.terminals[0]
	var lane: TerminalLane = port.lanes[port.lane_keys()[0]][0]
	var route := PackedVector3Array(
		[Vector3.ZERO, Vector3.RIGHT * 60., Vector3.RIGHT * 65., Vector3.RIGHT * 70.]
	)
	for model in ["pickup_compact", "sedan_luxury"]:
		var car := VehicleFactory.from_parts(false, model, 0)
		car.road_traffic = live.road_traffic
		live.traffic.add_child(car)
		car.dest = port.lane_keys()[0]
		lane.reserve_arrival(car.get_instance_id(), car.slots, false)
		port.depart_for_lot(car, lane, route)
	var saved := _save(live)
	var copy := CompanySnapshot.restore(saved, _network.bind(true, true), VehicleFactory.from_parts)
	check(copy != null, "Restore occupied street entry")
	if copy:
		check(_save(copy) == saved, "Keep both reservations and the blocked entry")
		for sim in [live, copy]:
			var pair: Array = sim.traffic.get_children()
			var waiting: Vehicle = pair[1]
			check(
				waiting.trial_turn_clearance and waiting.trial_opposing_gap,
				"Rebuild the turn rule on Continue"
			)
			waiting.advance_service(4. / fps)
			check(
				(
					waiting.pending_entry
					and not waiting.visible
					and waiting not in sim.moving_vehicles
				),
				"Wait outside the occupied road"
			)
			for tick in int(fps * .4):
				pair[0].advance_service(4. / fps)
				waiting.advance_service(4. / fps)
				if waiting.visible:
					check(not Samples.surfaces_intersect(waiting, pair[0]), "Street entry is clear")
			check(
				(
					waiting.visible
					and not waiting.pending_entry
					and waiting.position.x > 10.
					and sim.moving_vehicles.count(waiting) == 1
				),
				"Enter exactly once when clear"
			)
		copy.free()
	live.free()


## A lane reservation is live even when its driver has yet to appear on the road.
func _check_entry_scan() -> void:
	const Scan = preload("res://tests/traffic/road_entry_scan.gd")
	var live := _network(true, true)
	_empty_queues(live)
	var port: Terminal = live.terminals[0]
	var lane: TerminalLane = port.lanes[port.lane_keys()[0]][0]
	var car := VehicleFactory.from_parts(false, "sedan_luxury", 0)
	car.road_traffic = live.road_traffic
	live.traffic.add_child(car)
	car.dest = port.lane_keys()[0]
	lane.reserve_arrival(car.get_instance_id(), car.slots, false)
	port.depart_for_lot(car, lane, PackedVector3Array([Vector3.ZERO, Vector3.RIGHT * 60.]))
	car.defer_entry(10.)
	var scan := Scan.new()
	for tick in Scan.LIMIT:
		scan.inspect(live)
	var site: Scan.Site = scan.sites[port.town.key]
	check(site.timed == 1 and site.longest == 0, "Scheduled travel is not a blocked entry")
	car.delay = 0.
	for tick in Scan.LIMIT - 1:
		scan.inspect(live)
	check(scan.stalls == 0 and site.blocked == 1, "Wait up to the road stall limit")
	car.advance_service(.1)
	scan.inspect(live)
	check(site.blocked == 0 and scan.stalls == 0, "Release clears the wait")
	car.defer_entry(0.)
	for tick in Scan.LIMIT + 1:
		scan.inspect(live)
	check(scan.stalls == 1 and site.entries == 2, "New sustained wait counted exactly once")
	check(site.peak == 1 and site.longest == Scan.LIMIT + 1, "Keep peak and longest wait")
	car.advance_service(.1)
	scan.inspect(live)
	check(scan.stalls == 1 and site.blocked == 0, "Late release cannot hide a stall")
	live.free()


func _crossing_trailer(fps: int, uphill: bool) -> void:
	var build := _network.bind(uphill, uphill, true)
	var live: Simulation = build.call()
	_empty_queues(live)
	var port: Terminal = live.terminals[0]
	var lane: TerminalLane = port.lanes[port.lane_keys()[0]][0]
	var rig := VehicleFactory.from_parts(true, "tractor_classic", 0, "trailer_van", 0)
	var truck := VehicleFactory.from_parts(true, "truck_box", 0)
	for car: Vehicle in [rig, truck]:
		car.road_traffic = live.road_traffic
		live.traffic.add_child(car)
	rig.dest = port.lane_keys()[0]
	lane.reserve_arrival(rig.get_instance_id(), rig.slots, false)
	port.depart_for_lot(
		rig,
		lane,
		PackedVector3Array(
			[
				Vector3(-2.4, 0, -80.725),
				Vector3(-2.4, 0, -78),
				Vector3(-2.4, 0, -75.6),
				Vector3(44.7, 0, -73.2)
			]
		)
	)
	truck.position = Vector3(2.4, 0, -56.667)
	truck.rotation.y = PI
	truck.drive(PackedVector3Array([Vector3(2.4, 0, -180)]), truck.finish_road_exit)
	truck.approach(port.town)
	var pair := live.traffic.get_children()
	var dt := 4. / fps
	for tick in int(fps / 6.):
		_step_pair(pair, false, dt)
	var saved := _save(live)
	var copy := CompanySnapshot.restore(saved, build, VehicleFactory.from_parts)
	check(copy != null, "Resume across the ticket aisle")
	if copy:
		var restored := copy.traffic.get_children()
		check(restored.size() == 2, "Both crossing vehicles reopen")
		if restored.size() == 2:
			for car: Vehicle in restored:
				check(
					car.uphill_queue == uphill,
					"Continue restores both directions of the uphill pilot"
				)
			for tick in int(fps * .8):
				_step_pair(pair, false, dt)
				_step_pair(restored, false, dt)
				for i in 2:
					check(
						pair[i].position.distance_to(restored[i].position) < .001,
						"Same crossing after Continue"
					)
			check(truck.position.z < -82, "Box truck follows the clearing trailer")
		copy.free()
	live.free()


## A driver can save during the short allowance for the removed bend.
func _folded_entry(fps: int) -> void:
	var live := _network(true, true)
	_empty_queues(live)
	var port: Terminal = live.terminals[0]
	var lane: TerminalLane = port.lanes[port.lane_keys()[0]][0]
	var car := VehicleFactory.from_parts(false, "sedan_nineties", 0)
	car.road_traffic = live.road_traffic
	live.traffic.add_child(car)
	car.dest = port.lane_keys()[0]
	lane.reserve_arrival(car.get_instance_id(), car.slots, false)
	var line := PackedVector3Array(
		[
			Vector3(0, 0, -40),
			Vector3(0, 0, -4),
			Vector3(0, 0, .6),
			Vector3(.6, 0, .6),
			Vector3(.6, 0, 0),
			Vector3(-8, 0, 0),
			Vector3(-40, 0, 0)
		]
	)
	port.depart_for_lot(car, lane, line)
	check(car.delay > 0. and car.visible, "Fold time retained on an open approach")
	var copy := CompanySnapshot.restore(
		_save(live), _network.bind(true, true), VehicleFactory.from_parts
	)
	check(copy != null, "Restore folded approach")
	if copy:
		var restored: Vehicle = copy.traffic.get_child(0)
		check(is_equal_approx(car.delay, restored.delay), "Preserve time before movement")
		for tick in fps:
			car.advance_service(2. / fps)
			restored.advance_service(2. / fps)
			check(car.position.distance_to(restored.position) < .001, "Continue follows same turn")
		check(car.position.x < -4., "Finish the turn once")
		copy.free()
	live.free()


## At the Tern approach a departing rear corner still needs room while turning.
## Keeping the swing margin on the straight changed the first sailing.
func _tern_turn_clearance() -> void:
	var map := MapData.new()
	var town := MapData.Town.new()
	town.has_dock = true
	town.name = "Tern Island"
	map.towns.append(town)
	var launch := SessionLaunchOptions.new(["--tern-entry"])
	map.map_seed = 123
	launch.prepare_terminal_pilot(map)
	check(not town.trial_turn_clearance, "Do not change seed 123")
	map.map_seed = 777
	SessionLaunchOptions.new([]).prepare_terminal_pilot(map)
	check(not town.trial_turn_clearance, "Default roads unchanged")
	launch.prepare_terminal_pilot(map)
	check(town.trial_street_entry and town.trial_inbound_merge, "Reserve entry and yield")
	var sedan := VehicleFactory.from_parts(false, "sedan_exec", 0)
	var truck := VehicleFactory.from_parts(true, "truck_box", 0)
	sedan.approach(town, true)
	sedan.path = PackedVector3Array([Vector3.BACK * 25., Vector3.BACK * 30., Vector3.BACK * 35.])
	truck.position = Vector3.BACK * 12.
	truck.rotation.y = PI * .53
	var east := truck.basis.z.normalized()
	truck.path = PackedVector3Array(
		[truck.position + Vector3.BACK * 9., Vector3.ZERO, Vector3.LEFT]
	)
	check(Vehicle.StreetPriority.inbound_room(sedan, truck) == 0., "Wait for the cab to swing")
	truck.path[0] = truck.position + east * 9.
	var free := Vehicle.StreetPriority.inbound_room(sedan, truck)
	check(free > 0. and free < 5., "Release the extra margin but respect the truck body")
	sedan.approach(town)
	check(not sedan.trial_turn_clearance, "No change to departures")
	sedan.free()
	truck.free()


## At Madrona a short EV used to stop with its nose in the other sedan's turn.
func _madrona_entry() -> void:
	var map := MapData.new()
	var town := MapData.Town.new()
	town.has_dock = true
	town.name = "Madrona"
	map.towns.append(town)
	var launch := SessionLaunchOptions.new(["--madrona-turns"])
	map.map_seed = 123
	launch.prepare_terminal_pilot(map)
	check(not town.trial_opposing_gap, "No change on seed 123")
	map.map_seed = 777
	SessionLaunchOptions.new([]).prepare_terminal_pilot(map)
	check(not town.trial_street_entry and not town.trial_merge, "Default streets unchanged")
	launch.prepare_terminal_pilot(map)
	check(town.trial_street_entry and town.trial_merge, "Reserve the street before entering")
	var ev := VehicleFactory.from_parts(false, "sedan_ev", 0)
	var sedan := VehicleFactory.from_parts(false, "sedan_nineties", 0)
	ev.path = PackedVector3Array([Vector3.BACK * 12., Vector3.RIGHT * 20., Vector3.RIGHT * 25.])
	sedan.position = Vector3.BACK * 11.
	sedan.rotation.y = PI
	sedan.path = PackedVector3Array([Vector3.BACK * 10., Vector3.RIGHT * 20., Vector3.RIGHT * 25.])
	var ordinary := Vehicle.StreetPriority.inbound_room(ev, sedan)
	ev.approach(town, true)
	var gap := Vehicle.StreetPriority.inbound_room(ev, sedan)
	check(
		gap > 0. and is_equal_approx(ordinary - gap, Vehicle.FOLLOW_GAP),
		"Keep the opposing corner clear"
	)
	ev.approach(town)
	check(not ev.trial_opposing_gap, "No extra inbound gap on exit")
	ev.free()
	sedan.free()
