extends "res://tests/rule_test_case.gd"
## Seed 123. Exercise both conflicts and the SUV already crossing ahead
## of the pickup. Recreate four frames of lead-in from each recorded pose.
const Samples = preload("res://tests/traffic/vehicle_contact_samples.gd")
const Plan = preload("res://scripts/map/terminal_junction.gd")
const Drives = preload("res://scripts/sim/terminal_drives.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	seed(123)
	var gen := MapGenerator.new()
	var region := gen.generate(123)
	await TownOpening.prepare_without_scenery(region, gen.terrain)
	var found := false
	for t in region.dock_towns():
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
		for reverse in [true, false]:
			for fps in [30, 60]:
				exercise(t, arrivals[21], exits[1], "pickup_compact", reverse, fps)
				exercise(t, arrivals[21], exits[2], "suv_threerow", reverse, fps)
				exercise(t, arrivals[21], exits[2], "suv_threerow", reverse, fps, true)
				exercise(t, arrivals[0], exits[7], "sedan_sport", reverse, fps)
	check(found, "Bramble Bay exists")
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
