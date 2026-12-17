extends "res://tests/rule_test_case.gd"
## Seed 123. Exercise both conflicts and the SUV already crossing ahead
## of the pickup. Recreate four frames of lead-in from each recorded pose.
const Samples = preload("res://tests/traffic/vehicle_contact_samples.gd")
const Sweep = preload("res://tests/traffic/junction_sweep.gd")
const Plan = preload("res://scripts/map/terminal_junction.gd")
const Admissions = preload("res://scripts/sim/plaza_admissions.gd")
const Drives = preload("res://scripts/sim/terminal_drives.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	seed(123)
	_uphill_connector()
	_uphill_following()
	_inbound_queue_bend()
	_check_queue_recovery()
	_check_trailer_merge()
	_check_shared_approach()
	var gen := MapGenerator.new()
	var region := gen.generate(123)
	await TownOpening.prepare_without_scenery(region, gen.terrain)
	var found := false
	var lumber := false
	SessionLaunchOptions.new(["--lumber-merge", "--exit-bends"]).prepare_terminal_pilot(region)
	for t in region.dock_towns():
		if t.name == "Lumber Bay":
			lumber = true
			_lumber(t)
			_folded_bend(t)
		else:
			check(not t.trial_inbound_merge, "Lumber pilot confined to one terminal")
		if t.name != "Bramble Bay":
			continue
		found = true
		t.plaza = Plan.new()
		t.plaza.build_for_town(t)
		var arrivals: Array[PackedVector3Array] = []
		var exits: Array[PackedVector3Array] = []
		Drives.new().rebuild(t, arrivals, exits)

		var junction := Vector3(-375.367, 19.28479, -297.757)
		check(t.plaza.street_center(junction).is_equal_approx(junction), "Bramble Bay junction")
		check(not t.plaza.street_center(t.road_main_a[-1]).is_finite(), "Separate square")
		_check_merge_boundaries(t, junction)
		for reverse in [true, false]:
			for fps in [30, 60]:
				for truck in [false, true]:
					_merge(t, arrivals[0], arrivals[21], truck, reverse, fps)
				exercise(t, arrivals[21], exits[1], "pickup_compact", reverse, fps)
				exercise(t, arrivals[21], exits[2], "suv_threerow", reverse, fps)
				exercise(t, arrivals[21], exits[2], "suv_threerow", reverse, fps, true)
				exercise(t, arrivals[0], exits[7], "sedan_sport", reverse, fps)
	SessionLaunchOptions.new([]).prepare_terminal_pilot(region)
	_street_entry(region, "Lumber Bay", "--lumber-merge")
	SessionLaunchOptions.new([]).prepare_terminal_pilot(region)
	_street_entry(region, "Driftwood", "--driftwood-merge")
	SessionLaunchOptions.new([]).prepare_terminal_pilot(region)
	_street_entry(region, "Sunset Point", "--sunset-merge")
	_northpoint(region)
	check(found and lumber, "Bramble Bay and Lumber Bay exist")
	finish()


func exercise(
	town: MapData.Town,
	arrival: PackedVector3Array,
	departure: PackedVector3Array,
	model: String,
	reverse: bool,
	fps: int,
	approaching := false
) -> void:
	var truck := model != "sedan_sport"
	var traffic := RoadTraffic.new()
	var frame := Node3D.new()
	root.add_child(frame)
	var incoming := VehicleFactory.from_parts(truck, "truck_box" if truck else "pickup_fullsize", 0)
	var outgoing := VehicleFactory.from_parts(false, model, 0)
	for car: Vehicle in [incoming, outgoing]:
		car.road_traffic = traffic
		frame.add_child(car)
		var inbound := car == incoming
		var path := arrival if inbound else departure
		var start: Vector3
		if inbound:
			start = (
				Vector3(-361.1792, 17.6974, -301.1215)
				if truck
				else Vector3(-366.6174, 18.19593, -290.2302)
			)
		else:
			start = (
				Vector3(-387.3236, 19.34803, -309.4944)
				if truck
				else Vector3(-383.6058, 19.36406, -304.6483)
			)
		if car == outgoing and model == "suv_threerow":
			start = Vector3(-381.7907, 19.34556, -302.2299)
		if approaching:
			# Same SUV farther back in the convoy, still able to stop.
			start = (
				Vector3(-355.9065, 16.97973, -301.4779)
				if inbound
				else Vector3(-387.9413, 19.3408, -310.3052)
			)
		var fwd := Vector3(.605914, 0, .795531)
		if inbound:
			fwd = Vector3(-.997723, 0, .06744) if truck else -fwd
		var i := 0
		while i < path.size() and (path[i] - start).dot(fwd) < 0:
			i += 1
		car.position = start
		car.rotation.y = atan2(fwd.x, fwd.z)
		car.drive(path.slice(i), Callable() if inbound else car.finish_road_exit)
		car.approach(town)
		car.entering_lot = inbound
	var hits := 0
	var waits := 0
	for tick in fps * 2 / 3:
		var prev := outgoing.position
		for car: Vehicle in [incoming, outgoing] if reverse else [outgoing, incoming]:
			car.advance_service(4.0 / fps)
		if outgoing.position == prev:
			waits += 1
		if Samples.surfaces_intersect(incoming, outgoing):
			hits += 1
	var label := (
		"%s vs %s, %d FPS, inbound first %s" % [incoming.model, outgoing.model, fps, reverse]
	)
	check(hits == 0, label + " clear throughout")
	check(
		(waits == 0) == (model == "suv_threerow" and not approaching),
		label + " committed SUV clears first"
	)
	check(outgoing.position.x > -370 and incoming.position.x < -380, label + " both clear")
	frame.free()


func _check_shared_approach() -> void:
	var car := Vehicle.new()
	var leader := Vehicle.new()
	car.length = 5.
	leader.length = 7.
	var turn := Vector3.RIGHT * Vehicle.TURN_RADIUS
	car.path = PackedVector3Array([Vector3.ZERO, turn, turn + Vector3.BACK])
	leader.path = PackedVector3Array([turn])
	car.position = -turn
	leader.position = turn
	check(
		Vehicle.StreetPriority.approaching_turn(car, leader, Vector3.RIGHT, Vector3.LEFT),
		"Yield at the approach boundary"
	)
	check(
		not Vehicle.StreetPriority.approaching_turn(car, leader, Vector3.LEFT, Vector3.LEFT),
		"Ignore a bend behind the driver"
	)
	check(
		Vehicle.StreetPriority.approaching_shared_bend(car, leader, Vector3.RIGHT, Vector3.LEFT),
		"Recognize a returning leader"
	)
	check(
		not Vehicle.StreetPriority.approaching_shared_bend(
			car, leader, Vector3.RIGHT, Vector3.RIGHT
		),
		"Same direction uses following distance"
	)
	leader.path = PackedVector3Array([turn + Vector3.UP])
	check(
		not Vehicle.StreetPriority.approaching_shared_bend(
			car, leader, Vector3.RIGHT, Vector3.LEFT
		),
		"Nearby but separate waypoints"
	)
	car.free()
	leader.free()


## Start at frames 805 and 1141. The main street pickup leads in the first
## case, but the side street pickup is already closer in the second.
func _merge(
	town: MapData.Town,
	straight: PackedVector3Array,
	side: PackedVector3Array,
	truck: bool,
	reverse: bool,
	fps: int
) -> void:
	var traffic := RoadTraffic.new()
	var frame := Node3D.new()
	root.add_child(frame)
	var through := VehicleFactory.from_parts(truck, "truck_box" if truck else "pickup_midsize", 0)
	var joining := VehicleFactory.from_parts(false, "pickup_midsize", 0)
	for car: Vehicle in [through, joining]:
		car.road_traffic = traffic
		frame.add_child(car)
		var path := straight if car == through else side
		var forward := Vector3(-.605914, 0, -.79553)
		car.position = (
			Vector3(-364.8897, 17.82031, -287.9619)
			if truck
			else Vector3(-365.538, 17.96387, -288.813)
		)
		if car == joining:
			forward = Vector3(-.997723, 0, .067443)
			car.position = (
				Vector3(-363.8157, 18.05624, -300.9433)
				if truck
				else Vector3(-357.4883, 17.19503, -301.371)
			)
		var i := 0
		while i < path.size() and (path[i] - car.position).dot(forward) < 0:
			i += 1
		car.rotation.y = atan2(forward.x, forward.z)
		car.drive(path.slice(i))
		car.approach(town)
		car.entering_lot = true
	var hits := 0
	var first: Vehicle
	for tick in fps * 2 / 3:
		for car: Vehicle in [through, joining] if reverse else [joining, through]:
			car.advance_service(4.0 / fps)
		if not first and minf(through.position.z, joining.position.z) < -304:
			first = through if through.position.z < joining.position.z else joining
		if Samples.surfaces_intersect(through, joining):
			hits += 1
	var label := "Uphill %s at %d FPS, through first %s" % [through.model, fps, reverse]
	check(hits == 0, label + " bodies clear")
	check(first == (joining if truck else through), label + " closer approach goes first")
	check(maxf(through.position.z, joining.position.z) < -312, label + " both released")
	frame.free()


func _check_merge_boundaries(town: MapData.Town, junction: Vector3) -> void:
	var frame := Node3D.new()
	root.add_child(frame)
	var a := Vehicle.new()
	var b := Vehicle.new()
	var straight := Vector3.FORWARD
	var side := straight.rotated(Vector3.UP, deg_to_rad(55))
	for car: Vehicle in [a, b]:
		frame.add_child(car)
		car.approach(town)
		car.path = PackedVector3Array([junction, junction + 20 * straight])
	a.position = junction - straight * 12
	b.position = junction - side * 12
	var from_a := Vehicle.StreetPriority.merge_room(a, b, straight, side)
	var from_b := Vehicle.StreetPriority.merge_room(b, a, side, straight)
	check(is_finite(from_a) != is_finite(from_b), "Only one approach waits in a tie")
	b.position = junction - side * 8
	check(is_finite(Vehicle.StreetPriority.merge_room(a, b, straight, side)), "Closing on a merge")
	b.path = PackedVector3Array([junction, junction + 20 * side])
	check(is_inf(Vehicle.StreetPriority.merge_room(a, b, straight, side)), "Separate exits")
	b.path = a.path
	side = straight.rotated(Vector3.UP, deg_to_rad(75))
	b.position = junction - side * 8
	check(
		is_inf(Vehicle.StreetPriority.merge_room(a, b, straight, side)),
		"Steep crossing stays separate"
	)
	frame.free()


## Seed 123, frame 1064. Opposing approaches share the street to the booths.
func _lumber(town: MapData.Town) -> void:
	var admissions := Admissions.new()
	var exits: Array[PackedVector3Array] = []
	admissions.refresh(town, exits)
	for fps in [30, 60]:
		for reverse in [false, true]:
			_lumber_turn(town, admissions, fps, reverse, false)
			_lumber_turn(town, admissions, fps, reverse, true)
			_lumber_crossings(town, admissions, exits, fps, reverse)


## Frames 1064 and 4392. The logging trailer is still sweeping across the
## tanker's exit after its cab has straightened into the through lane.
func _lumber_turn(
	town: MapData.Town, admissions: Admissions, fps: int, reverse: bool, logs: bool
) -> void:
	var frame := Node3D.new()
	root.add_child(frame)
	var traffic := RoadTraffic.new()
	var truck := VehicleFactory.from_parts(true, "truck_tank" if logs else "truck_box", 0)
	var other := (
		VehicleFactory.from_parts(true, "tractor_day", 0, "trailer_logs", 0)
		if logs
		else VehicleFactory.from_parts(false, "suv_ev", 0)
	)
	for car: Vehicle in [truck, other]:
		frame.add_child(car)
		car.road_traffic = traffic
		var arm: PackedVector3Array = admissions.arrival_path(
			(27 if car == truck else 3) + (2 if logs else 0), car
		)
		var start := (5 if logs else 6) if car == truck else 24
		car.position = arm[start]
		var direction := arm[start + 1] - car.position
		car.rotation.y = atan2(direction.x, direction.z)
		car.drive(arm.slice(start + 1))
		car.approach(town, true)
		car.entering_lot = true
	if logs:
		truck.position = Vector3(-559.2909, 9.078876, 1505.948)
		other.position = Vector3(-558.1475, 9.150626, 1534.849)
		other.straighten()
	else:
		truck.position = Vector3(-559.7063, 9.08347, 1508.582)
		other.position = Vector3(-558.8963, 9.183416, 1541.606)
	# A tight bend can span more than 90 degrees in one 4x step. Every
	# heading should still make progress along the turn's bisector.
	var exit := (truck.path[-1] - truck.position).normalized()
	var progress := truck.basis.z.normalized() + exit
	var hits := 0
	for tick in int(fps * .85):
		for car: Vehicle in [truck, other] if reverse else [other, truck]:
			car.advance_service(4. / fps)
		check(progress.dot(truck.basis.z) > 0., "Lumber truck must not reverse")
		if Samples.surfaces_intersect(truck, other):
			hits += 1
	var label := "Lumber %s %d FPS truck first %s" % [truck.model, fps, reverse]
	check(hits == 0, label + " clear")
	check(maxf(truck.position.x, other.position.x) < -570., label + " both released")
	frame.free()


func _street_entry(region: MapData, site: String, option: String) -> void:
	var town: MapData.Town
	for t in region.dock_towns():
		check(not t.trial_street_entry, "No street entry change before opting in")
		if t.name == site:
			town = t
	check(town != null, site + " fixture")
	if not town:
		return
	var original := Admissions.new()
	var old_exits: Array[PackedVector3Array] = []
	original.refresh(town, old_exits)
	SessionLaunchOptions.new([option]).prepare_terminal_pilot(region)
	for t in region.dock_towns():
		check(t.trial_street_entry == (t == town), site + " only changes this entrance")
	var pilot := Admissions.new()
	var exits: Array[PackedVector3Array] = []
	pilot.refresh(town, exits)
	check(
		exits == old_exits and original.paths.size() == pilot.paths.size(),
		"Same branches and exits"
	)
	var changed := 0
	for i in pilot.paths.size():
		var before := original.paths[i]
		var after := pilot.paths[i]
		check(before[0] == after[0] and before[-1] == after[-1], "Keep origin and assigned booth")
		if before != after:
			changed += 1
			check(after.size() < before.size(), "Remove folded lane sections")
	check((changed > 0) == (site == "Driftwood"), "Only Driftwood trims all approaches")
	if site == "Sunset Point":
		_sunset_entry(town, pilot)
		for fps in [30, 60]:
			for reverse in [false, true]:
				_sunset_turn(town, pilot, fps, reverse, false)
				_sunset_turn(town, pilot, fps, reverse, true)


## At frame 544 the new box truck used to appear inside the turning reefer.
func _sunset_entry(town: MapData.Town, arrivals: Admissions) -> void:
	var frame := Node3D.new()
	root.add_child(frame)
	var traffic := RoadTraffic.new()
	var reefer := VehicleFactory.from_parts(true, "truck_reefer", 0)
	var box := VehicleFactory.from_parts(true, "truck_box", 0)
	for car: Vehicle in [reefer, box]:
		car.road_traffic = traffic
		frame.add_child(car)
	reefer.position = Vector3(-1355.028, 14.07884, -1438.565)
	reefer.rotation.y = -1.196732
	var turn := arrivals.arrival_path(6, reefer)
	var next := 0
	while (
		next < turn.size() and turn[next].distance_to(Vector3(-1366.893, 14.17638, -1433.907)) > .01
	):
		next += 1
	check(next < turn.size(), "Reefer joins the same street")
	reefer.drive(turn.slice(next))
	reefer.approach(town, true)
	reefer.entering_lot = true
	var path := arrivals.arrival_path(21, box)
	arrivals.start_arrival(town, box, path, Callable())
	check(box.pending_entry and not box.visible, "Keep truck off occupied street")
	for tick in 15:
		reefer.advance_service(4. / 30.)
		box.advance_service(4. / 30.)
		if box.visible:
			check(not Samples.surfaces_intersect(reefer, box), "Clear on release")
	check(box.visible and box.position.distance_to(path[0]) > 5., "Waiting truck joins the street")
	frame.free()


func _northpoint(region: MapData) -> void:
	SessionLaunchOptions.new(["--terminal-pair"]).prepare_terminal_pilot(region)
	for town in region.dock_towns():
		if town.name != "Northpoint":
			continue
		_check_northpoint_turns(region, town)
		check(not town.plaza.trial_bend_following, "Bend following requires opt-in")
		SessionLaunchOptions.new(["--terminal-pair", "--northpoint-merge"]).prepare_terminal_pilot(
			region
		)
		var admissions := Admissions.new()
		var exits: Array[PackedVector3Array] = []
		admissions.refresh(town, exits)
		for rate in [30, 60]:
			for swap in [true, false]:
				for van in [true, false]:
					_northpoint_merge(town, admissions, rate, swap, van)
		for reverse in [false, true]:
			_parking_clearance(town, reverse)
		var probe := VehicleFactory.from_parts(false, "sedan_ev", 0)
		root.add_child(probe)
		for index in admissions.paths.size():
			var arm: PackedVector3Array = admissions.arrival_path(index, probe)
			probe.position = arm[0]
			probe.drive(arm.slice(1))
			var route := probe.path
			for i in route.size():
				if (
					i + 7 < route.size()
					and route[i + 7].distance_to(Vector3(-2087.334, 16.43834, 151.3811)) < .01
					and route[i].distance_to(Vector3(-2082.308, 16.31952, 149.968)) < .01
				):
					for fps in [30, 60]:
						for reverse in [false, true]:
							_bend(town, route.slice(i), fps, reverse)
					probe.free()
					return
		probe.free()
	check(false, "Missing Northpoint shared street")


## Seed 123, frame 1352. The step van has turned away from the sedan's line of sight.
func _bend(town: MapData.Town, route: PackedVector3Array, fps: int, reverse: bool) -> void:
	var frame := Node3D.new()
	root.add_child(frame)
	var traffic := RoadTraffic.new()
	var van := VehicleFactory.from_parts(true, "truck_step", 0)
	var sedan := VehicleFactory.from_parts(false, "sedan_ev", 0)
	van.speed = 20.
	van.position = Vector3(-2087.167, 16.4396, 151.2441)
	sedan.position = Vector3(-2078.441, 15.97021, 149.5316)
	for car: Vehicle in [van, sedan]:
		car.road_traffic = traffic
		car.path = route.slice(7) if car == van else route
		car.rotation.y = -.884115 if car == van else -1.458394
		car.approach(town, true)
		car.entering_lot = true
		frame.add_child(car)
		car.resume_drive(Callable())
	check(van.plaza.trial_bend_following, "Northpoint follows through turns")
	check(Vehicle.StreetPriority.follow_room(sedan, van) < 1., "Wait for van around turn")
	check(is_inf(Vehicle.StreetPriority.follow_room(van, sedan)), "Van free to continue")
	var hits := 0
	for tick in fps / 2:
		for car: Vehicle in [van, sedan] if reverse else [sedan, van]:
			car.advance_service(4. / fps)
		if Samples.surfaces_intersect(van, sedan):
			hits += 1
	check(hits == 0, "Northpoint bend clear at %d FPS, reverse %s" % [fps, reverse])
	check(van.position.z > sedan.position.z and sedan.position.z > 160, "Both clear bend in order")
	frame.free()


## Find the two approaches by their street positions, independent of booth numbering.
func _resume_street(
	car: Vehicle, town: MapData.Town, arrivals: Admissions, start: Vector3, next: Vector3
) -> void:
	_resume_route(car, town, arrivals.paths, start, next, true)


func _resume_route(
	car: Vehicle,
	town: MapData.Town,
	routes: Array[PackedVector3Array],
	start: Vector3,
	next: Vector3,
	inbound: bool
) -> void:
	for route in routes:
		car.position = route[0]
		car.drive(route.slice(1), Callable() if inbound else car.finish_road_exit)
		for i in car.path.size():
			if car.path[i].distance_to(next) > .01:
				continue
			car.position = start
			car.path = car.path.slice(i)
			var toward := car.path[0] - start
			car.rotation.y = atan2(toward.x, toward.z)
			car.approach(town, inbound)
			car.entering_lot = inbound
			return
	check(false, "Missing approach at %s" % start)


## Frames 430 and 4869. The wider pickup needs room for its outside corner.
func _sunset_turn(
	town: MapData.Town, arrivals: Admissions, fps: int, reverse: bool, pickups: bool
) -> void:
	var frame := Node3D.new()
	root.add_child(frame)
	var traffic := RoadTraffic.new()
	var left := VehicleFactory.from_parts(
		false, "pickup_squarebody" if pickups else "sedan_modern", 0
	)
	var right := VehicleFactory.from_parts(
		false, "pickup_fullsize" if pickups else "sedan_nineties", 0
	)
	for car: Vehicle in [left, right]:
		car.road_traffic = traffic
	_resume_street(
		left,
		town,
		arrivals,
		(
			Vector3(-1524.979, 8.574374, -1343.428)
			if pickups
			else Vector3(-1530.203, 8.531878, -1338.583)
		),
		(
			Vector3(-1520.875, 8.603355, -1347.094)
			if pickups
			else Vector3(-1526.673, 8.562407, -1341.914)
		)
	)
	_resume_street(
		right,
		town,
		arrivals,
		(
			Vector3(-1512.927, 8.640163, -1359.643)
			if pickups
			else Vector3(-1507.255, 8.654808, -1363.877)
		),
		Vector3(-1513.248, 8.639334, -1359.403)
	)
	frame.add_child(left)
	frame.add_child(right)
	var hits := 0
	var sweep := Sweep.new()
	sweep.check_meshes = true
	var cars: Array[Vehicle] = [left, right]
	for tick in range(int(fps * .7) + 1):
		if tick > 0:
			for car: Vehicle in [left, right] if reverse else [right, left]:
				car.advance_service(4. / fps)
		sweep.inspect(tick, cars, func(_p): return "Sunset Point", func(v): return v.model)
		if Samples.surfaces_intersect(left, right):
			hits += 1
	check(sweep.pairs > 0 and sweep.contacts == 0, "Sunset Point clear between ticks")
	check(hits == 0, "Sunset Point %s merge at %d FPS, reverse %s" % [left.model, fps, reverse])
	check(minf(left.position.z, right.position.z) > -1340, "Both drivers clear the merge")
	frame.free()


## The inbound offset doubled back through the oncoming lane at frame 1260.
func _check_northpoint_turns(region: MapData, town: MapData.Town) -> void:
	check(not town.trial_trim_approach, "Paired terminals alone keep original roads")
	var original := Admissions.new()
	var old_exits: Array[PackedVector3Array] = []
	original.refresh(town, old_exits)
	SessionLaunchOptions.new(["--terminal-pair", "--northpoint-turns"]).prepare_terminal_pilot(
		region
	)
	var revised := Admissions.new()
	var exits: Array[PackedVector3Array] = []
	revised.refresh(town, exits)
	check(
		old_exits == exits and revised.paths.size() == original.paths.size(),
		"Same exits and booth choices"
	)
	var affected := 0
	var corner := Vector3(-1805., 26.5, 59.)
	for i in revised.paths.size():
		var old := original.paths[i]
		var path := revised.paths[i]
		check(old[0] == path[0] and old[-1] == path[-1], "Preserve approach and reader")
		if old == path:
			continue
		for j in range(1, path.size() - 1):
			if path[j].distance_to(corner) > 6.:
				continue
			affected += 1
			var incoming := path[j] - path[j - 1]
			var outgoing := path[j + 1] - path[j]
			check(
				incoming.normalized().dot(outgoing.normalized()) > -.5, "No hairpin at Northpoint"
			)
	check(affected > 0, "Exercise the minivan's turn")


## Seed 123, frames 1299 and 1505. A pickup joins the through lane south of junction 29.
func _northpoint_merge(
	town: MapData.Town, arrivals: Admissions, fps: int, reverse: bool, van: bool
) -> void:
	var frame := Node3D.new()
	root.add_child(frame)
	var traffic := RoadTraffic.new()
	var pickup := VehicleFactory.from_parts(
		false, "pickup_fullsize" if van else "pickup_midsize", 0
	)
	var through := VehicleFactory.from_parts(van, "truck_step" if van else "suv_crossover", 0)
	for car: Vehicle in [pickup, through]:
		car.road_traffic = traffic
	_resume_street(
		pickup,
		town,
		arrivals,
		Vector3(-1810.364, 22.26262, 96.38361),
		Vector3(-1810.665, 22.25808, 99.07286)
	)
	_resume_street(
		through,
		town,
		arrivals,
		Vector3(-1792.525, 21.92366, 109.0739) if van else Vector3(-1793.547, 21.98623, 109.373),
		Vector3(-1805.22, 22.70081, 112.7886)
	)
	through.speed = 20. if van else 24.
	frame.add_child(through)
	frame.add_child(pickup)
	var hits := 0
	for tick in int(fps * .7):
		for car: Vehicle in [pickup, through] if reverse else [through, pickup]:
			car.advance_service(4. / fps)
		if Samples.surfaces_intersect(pickup, through):
			hits += 1
	check(hits == 0, "Clear Northpoint merge at %d FPS, reverse %s, van %s" % [fps, reverse, van])
	check(maxf(pickup.position.x, through.position.x) < -1820., "Both leave Northpoint merge")
	frame.free()


## Seed 123. Pick up real drives just before frames 2574, 5351, 5406 and 5432.
func _lumber_crossings(
	town: MapData.Town,
	arrivals: Admissions,
	exits: Array[PackedVector3Array],
	fps: int,
	reverse: bool
) -> void:
	var cases := [
		[
			"sedan_nineties",
			Vector3(-392.8798, 15.51454, 1563.113),
			Vector3(-394.9217, 14.8782, 1568.472),
			"minivan_suvish",
			Vector3(-416.751, 12.95252, 1581.656),
			Vector3(-409.9506, 13.0868, 1584.209)
		],
		[
			"sedan_luxury",
			Vector3(-566.5444, 9.845562, 1621.57),
			Vector3(-564.6723, 9.903872, 1622.272),
			"pickup_fullsize",
			Vector3(-565.2482, 9.735416, 1605.142),
			Vector3(-564.8644, 9.790744, 1608.238)
		],
		[
			"sedan_compact",
			Vector3(-559.1462, 9.194356, 1543.86),
			Vector3(-557.5493, 9.124434, 1529.451),
			"truck_reefer",
			Vector3(-569.2256, 8.192078, 1524.434),
			Vector3(-562.1893, 8.923891, 1527.075)
		],
		[
			"suv_ev",
			Vector3(-545.2558, 9.655132, 1528.303),
			Vector3(-549.5768, 9.494079, 1526.681),
			"minivan_modern",
			Vector3(-572.9539, 7.771716, 1523.004),
			Vector3(-565.55, 8.535559, 1525.776)
		],
	]
	for sample in cases:
		var frame := Node3D.new()
		root.add_child(frame)
		var traffic := RoadTraffic.new()
		var incoming := VehicleFactory.from_parts(false, sample[0], 0)
		var truck: bool = sample[3] == "truck_reefer"
		var outgoing := VehicleFactory.from_parts(truck, sample[3], 0)
		outgoing.speed = 20. if truck else 24.
		incoming.road_traffic = traffic
		outgoing.road_traffic = traffic
		_resume_street(incoming, town, arrivals, sample[1], sample[2])
		_resume_route(outgoing, town, exits, sample[4], sample[5], false)
		frame.add_child(incoming)
		frame.add_child(outgoing)
		var hits := 0
		for tick in int(fps * .45):
			for car: Vehicle in [incoming, outgoing] if reverse else [outgoing, incoming]:
				car.advance_service(4. / fps)
			if Samples.surfaces_intersect(incoming, outgoing):
				hits += 1
		check(hits == 0, "Clear %s crossing at %d FPS, reverse %s" % [sample[0], fps, reverse])
		check(
			outgoing.position.distance_to(sample[4]) > 14., "Release %s after crossing" % sample[3]
		)
		frame.free()


## The two opposing bends on seed 777, translated to the origin.
func _uphill_connector() -> void:
	var frame := Node3D.new()
	root.add_child(frame)
	var tanker := VehicleFactory.from_parts(true, "truck_tank", 0)
	var rig := VehicleFactory.from_parts(true, "tractor_aero", 0, "trailer_flatbed", 0)
	frame.add_child(tanker)
	frame.add_child(rig)
	tanker.position = Vector3(-3, 0, -11)
	tanker.rotation.y = -PI * .5
	tanker.path = PackedVector3Array(
		[
			Vector3(-17, 0, -10),
			Vector3(4, 0, 16),
			Vector3(-8, 0, 17),
			Vector3(-24, 0, 18),
			Vector3(-38, 0, 19)
		]
	)
	rig.position = Vector3(-4, 0, 22)
	rig.rotation.y = PI * .5
	rig.straighten()
	rig.path = PackedVector3Array(
		[Vector3(12, 0, 18), Vector3(-13, 0, -8), Vector3(-14, 0, -6), Vector3(35, 0, -8)]
	)
	check(
		Vehicle.StreetPriority.connector_room(tanker, rig) == 0.,
		"Hold tanker outside the first bend"
	)
	tanker.position = tanker.path[0]
	tanker.path.remove_at(0)
	tanker.rotation.y = atan2(21., 26.)
	check(
		is_inf(Vehicle.StreetPriority.connector_room(tanker, rig)),
		"Let a committed driver clear the connector"
	)
	frame.free()


## The uphill sedan used to double back between two sub-metre street links.
func _folded_bend(town: MapData.Town) -> void:
	const Turn = preload("res://scripts/sim/street_turn.gd")
	var admissions := Admissions.new()
	var exits: Array[PackedVector3Array] = []
	admissions.refresh(town, exits)
	check(town.trial_trim_fold, "Lumber pilot enables short loop correction")
	var original := admissions.paths[0]
	var corrected := Turn.trim_fold(original)
	check(corrected.size() == original.size() - 2, "Remove two reversing links")
	check(corrected[0] == original[0] and corrected[-1] == original[-1], "Same origin and booth")
	check(Turn.trim_fold(corrected) == corrected, "No second correction")
	var car := VehicleFactory.from_parts(false, "sedan_nineties", 0)
	car.position = original[0]
	var allowance := Turn.allowance(original, corrected, car)
	check(allowance > 0. and allowance < .25, "Short wait for the removed turn")
	var seen := false
	for i in range(1, corrected.size() - 1):
		if corrected[i].distance_to(Vector3(-399.59, 13.06, 1582.97)) < .1:
			seen = true
			var a := corrected[i] - corrected[i - 1]
			var b := corrected[i + 1] - corrected[i]
			check(a.normalized().dot(b.normalized()) > -.2, "No reversal on the uphill approach")
	check(seen, "Exercise the frame 5432 bend")
	car.free()


## Northpoint, tick 594. A step truck has just begun parking across the SUV's lane.
func _parking_clearance(town: MapData.Town, reverse: bool) -> void:
	var frame := Node3D.new()
	root.add_child(frame)
	var traffic := RoadTraffic.new()
	var truck := VehicleFactory.from_parts(true, "truck_step", 0)
	var suv := VehicleFactory.from_parts(false, "suv_luxury", 0)
	var cars: Array[Vehicle] = [truck, suv]
	if reverse:
		cars.reverse()
	truck.position = Vector3(-1988.275, 3.6, 309.9521)
	truck.rotation.y = atan2(-.06706, .997749)
	truck.park_in_lane(Vector3(-1990.168, 3.6, 338.1219), truck.rotation.y)
	suv.position = Vector3(-1994.695, 3.6, 305.8406)
	suv.rotation.y = atan2(.990302, .138931)
	suv.drive(PackedVector3Array([Vector3(-1980.912, 3.6, 307.7743)]))
	suv.approach(town, true)
	suv.entering_lot = true
	for car in cars:
		car.road_traffic = traffic
		frame.add_child(car)
	var sweep := Sweep.new()
	sweep.check_meshes = true
	for tick in 8:
		sweep.inspect(tick, cars, func(_p): return "Northpoint", func(v): return v.model)
		check(not Samples.surfaces_intersect(suv, truck), "SUV clears parking truck")
		for car in cars:
			car.advance_service(4. / 30.)
	check(
		sweep.contacts == 0 and suv.path.is_empty(),
		"SUV clears the rear between ticks and proceeds"
	)
	frame.free()


## Seed 777, frames 787 and 804. Keep the sampled paths after rounding.
func _uphill_following() -> void:
	var frame := Node3D.new()
	root.add_child(frame)
	var traffic := RoadTraffic.new()
	var town := MapData.Town.new()
	town.key = "uphill"
	town.trial_queue_following = true
	town.trial_uphill_queue = true
	var camper := VehicleFactory.from_parts(false, "van_camper", 0)
	var tanker := VehicleFactory.from_parts(true, "truck_tank", 0)
	var suv := VehicleFactory.from_parts(false, "suv_offroad", 0)
	tanker.position = Vector3(-2063.856, 16.610, -1451.704)
	tanker.rotation.y = .754
	tanker.path = PackedVector3Array(
		[
			Vector3(-2063.309, 16.522, -1451.121),
			Vector3(-2058.357, 15.670, -1446.411),
			Vector3(-2054.016, 15.022, -1442.281)
		]
	)
	camper.position = Vector3(-2065.782, 17.221, -1459.553)
	camper.rotation.y = -1.339
	camper.path = PackedVector3Array(
		[
			Vector3(-2066.063, 17.232, -1459.486),
			Vector3(-2067.977, 17.211, -1457.601),
			Vector3(-2065.460, 16.865, -1453.412)
		]
	)
	camper.path.append_array(tanker.path)
	camper.leader = tanker
	for car: Vehicle in [tanker, camper]:
		car.road_traffic = traffic
		car.approach(town)
		frame.add_child(car)
	var start := camper.position
	camper.advance_service(4. / 30.)
	check(start.distance_to(camper.position) < 1., "Wait for the tanker on the shared bend")
	frame.remove_child(camper)
	camper.leader = null
	tanker.free()

	# The next bend splits into different exits. The SUV has no assigned leader.
	camper.position = Vector3(-2052.430, 13.886, -1433.332)
	camper.rotation.y = -1.527
	camper.path = PackedVector3Array(
		[Vector3(-2079, 16, -1432), Vector3(-2091, 17, -1431), Vector3(-2095, 17, -1431)]
	)
	suv.position = Vector3(-2050.269, 14.415, -1438.716)
	suv.rotation.y = .810
	suv.path = PackedVector3Array(
		[
			Vector3(-2045.816, 13.694, -1434.480),
			Vector3(-2045, 14, -1434),
			Vector3(-2042, 14, -1433)
		]
	)
	suv.road_traffic = traffic
	suv.approach(town)
	frame.add_child(camper)
	frame.add_child(suv)
	start = suv.position
	suv.advance_service(4. / 30.)
	check(start.is_equal_approx(suv.position), "Wait while the camper tail crosses the other exit")
	camper.free()
	suv.advance_service(4. / 30.)
	check(start.distance_to(suv.position) > 1., "Release the SUV after the camper clears")
	frame.free()


## A longer route after the turn must not reverse the order on the shared approach.
func _inbound_queue_bend() -> void:
	var car := VehicleFactory.from_parts(false, "sedan_compact", 0)
	var truck := VehicleFactory.from_parts(true, "truck_tank", 0)
	car.uphill_queue = true
	truck.uphill_queue = true
	car.position = Vector3(-1898.575, 12., -1562.966)
	car.rotation.y = -.8
	truck.position = Vector3(-1900.613, 12., -1557.45)
	truck.rotation.y = .66
	var turn := Vector3(-1899.558, 12., -1556.089)
	var road := Vector3(-1898.241, 12., -1554.718)
	car.path = PackedVector3Array(
		[Vector3(-1900.658, 12., -1560.683), truck.position, turn, road, road + Vector3.RIGHT]
	)
	truck.path = PackedVector3Array(
		[
			turn,
			road,
			road + Vector3.RIGHT * 40.,
			road + Vector3.RIGHT * 42.,
			road + Vector3.RIGHT * 48.
		]
	)
	check(Vehicle.StreetPriority.inbound_room(car, truck) == 0., "Wait behind the turning tanker")
	check(is_inf(Vehicle.StreetPriority.inbound_room(truck, car)), "The tanker keeps priority")
	car.free()
	truck.free()


## Lumber Bay 1658. The queue closes during a recovery step after a long wait.
func _check_queue_recovery() -> void:
	for rate in [30, 60]:
		var traffic := RoadTraffic.new()
		var street := Node3D.new()
		root.add_child(street)
		var town := MapData.Town.new()
		town.trial_queue_following = true
		town.trial_uphill_queue = true
		var rig := VehicleFactory.from_parts(true, "tractor_classic", 0, "trailer_van", 0)
		var car := VehicleFactory.from_parts(false, "sedan_nineties", 0)
		var route := PackedVector3Array([Vector3.BACK * 80., Vector3.BACK * 100.])
		for v: Vehicle in [rig, car]:
			v.road_traffic = traffic
			street.add_child(v)
			if v == car:
				car.position.z = rig.tail_position().z - Vehicle.FOLLOW_GAP - car.front_position.z
			v.drive(route)
			v.approach(town, true)
			v.entering_lot = true
		var motion := car.drive_motion()
		motion.creep = .6
		car.restore_drive_motion(motion)
		var start := car.position
		car.advance_service(4. / rate)
		check(car.position.is_equal_approx(start), "Recovery respects a stopped trailer")
		rig.free()
		car.advance_service(4. / rate)
		check(car.position.z > start.z, "Queue proceeds once the trailer clears")
		street.free()


## Seed 777. After the truck moves at frame 1600 a full step puts the sedan inside its turn.
func _check_trailer_merge() -> void:
	var traffic := RoadTraffic.new()
	var street := Node3D.new()
	root.add_child(street)
	var port := Terminal.new()
	port.town = MapData.Town.new()
	port.town.key = "fork"
	port.town.dock_dir = Vector3.BACK
	port.town.trial_signal = true
	port.town.trial_uphill_queue = true
	traffic.register_signal(port)
	var rig := VehicleFactory.from_parts(true, "tractor_classic", 0, "trailer_van", 0)
	var car := VehicleFactory.from_parts(false, "sedan_nineties", 0)
	for v: Vehicle in [car, rig]:
		street.add_child(v)
		v.road_traffic = traffic
		v.approach(port.town, true)
	car.position = Vector3(-1859.969, 9.552, -1518.859)
	car.rotation.y = atan2(.729733, .683732)
	rig.position = Vector3(-1869.365, 9.337, -1501.227)
	rig.rotation.y = atan2(.86458, -.502495)
	rig.straighten()
	var joined := Vector3(-1814.09, 3.955, -1475.873)
	car.path = PackedVector3Array(
		[Vector3(-1859.862, 9.546, -1518.759), Vector3(-1855.601, 9.216, -1514.766), joined]
	)
	rig.path = PackedVector3Array(
		[
			Vector3(-1863.906, 9.268, -1504.4),
			Vector3(-1858.758, 9.206, -1507.228),
			Vector3(-1852.134, 9.146, -1510.656),
			Vector3(-1851.054, 8.905, -1510.507),
			joined
		]
	)
	var room := Vehicle.StreetPriority.trailer_room(car, rig)
	check(room < 24. * 4. / 30., "Leave room for the trailer before the cab turns")
	rig.path[-1] = rig.path[-2] + rig.basis.z.normalized() * 50.
	check(is_inf(Vehicle.StreetPriority.trailer_room(car, rig)), "No turn onto our road")
	# The same cab then swings toward a stopped rear bumper at frame 1678.
	rig.position = Vector3(-1779.346, 3.6, -1484.73)
	rig.rotation.y = atan2(.948309, -.317348)
	rig.path = PackedVector3Array(
		[
			Vector3(-1778.567, 3.6, -1484.927),
			Vector3(-1776.715, 3.6, -1484.89),
			Vector3(-1775.846, 3.6, -1484.61)
		]
	)
	car.position = Vector3(-1771.854, 3.6, -1481.11)
	check(Vehicle.StreetPriority.inbound_room(rig, car) < 20. * 4. / 30., "Cab clears waiting car")
	street.free()
	port.free()
