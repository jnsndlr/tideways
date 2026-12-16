extends "res://tests/rule_test_case.gd"
## Seed 123. Exercise both conflicts and the SUV already crossing ahead
## of the pickup. Recreate four frames of lead-in from each recorded pose.
const Samples = preload("res://tests/traffic/vehicle_contact_samples.gd")
const Plan = preload("res://scripts/map/terminal_junction.gd")
const Admissions = preload("res://scripts/sim/plaza_admissions.gd")
const Drives = preload("res://scripts/sim/terminal_drives.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	seed(123)
	var gen := MapGenerator.new()
	var region := gen.generate(123)
	await TownOpening.prepare_without_scenery(region, gen.terrain)
	var found := false
	var lumber := false
	SessionLaunchOptions.new(["--lumber-merge"]).prepare_terminal_pilot(region)
	for t in region.dock_towns():
		if t.name == "Lumber Bay":
			lumber = true
			_lumber(t)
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
	_driftwood(region)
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


func _driftwood(region: MapData) -> void:
	var town: MapData.Town
	for t in region.dock_towns():
		check(not t.trial_street_entry, "No street entry changes with Lumber alone")
		if t.name == "Driftwood":
			town = t
	check(town != null, "Driftwood fixture")
	if not town:
		return
	var original := Admissions.new()
	var old_exits: Array[PackedVector3Array] = []
	original.refresh(town, old_exits)
	SessionLaunchOptions.new(["--driftwood-merge"]).prepare_terminal_pilot(region)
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
	check(changed > 0, "Exercise a folded approach")


func _northpoint(region: MapData) -> void:
	SessionLaunchOptions.new(["--terminal-pair"]).prepare_terminal_pilot(region)
	for town in region.dock_towns():
		if town.name != "Northpoint":
			continue
		check(not town.plaza.trial_bend_following, "Bend following requires opt-in")
		SessionLaunchOptions.new(["--terminal-pair", "--northpoint-merge"]).prepare_terminal_pilot(
			region
		)
		var admissions := Admissions.new()
		var exits: Array[PackedVector3Array] = []
		admissions.refresh(town, exits)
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
