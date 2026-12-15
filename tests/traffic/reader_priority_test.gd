extends "res://tests/rule_test_case.gd"
## Restore two pairs just before they round the Northpoint approach.
## The same reader leads to different holding lanes after the turn.
const Samples = preload("res://tests/traffic/vehicle_contact_samples.gd")
const Plan = preload("res://scripts/map/terminal_junction.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	seed(123)
	var gen := MapGenerator.new()
	var region := gen.generate(123)
	await TownOpening.prepare_without_scenery(region, gen.terrain)
	var found := false
	for town in region.dock_towns():
		if town.name == "Bramble Bay":
			town.plaza = Plan.new()
			town.plaza.build_for_town(town)
			for truck in [false, true]:
				for reverse in [false, true]:
					for fps in [30, 60]:
						_check_parking(town, truck, reverse, fps)
		if town.name != "Northpoint":
			continue
		found = true
		town.plaza = Plan.new()
		town.plaza.build_for_town(town)
		var arrivals: Array[PackedVector3Array] = []
		var exits: Array[PackedVector3Array] = []
		preload("res://scripts/sim/terminal_drives.gd").new().rebuild(town, arrivals, exits)
		for reverse in [true, false]:
			for fps in [30, 60]:
				_check_adjacent(town, reverse, fps)
		for truck in [false, true]:
			for reverse in [true, false]:
				for fps in [30, 60]:
					exercise(town, arrivals[1 if truck else 0], truck, reverse, fps)
	check(found, "Northpoint is present")
	finish()


func exercise(
	town: MapData.Town, route: PackedVector3Array, truck: bool, reverse: bool, fps: int
) -> void:
	var traffic := RoadTraffic.new()
	var frame := Node3D.new()
	root.add_child(frame)
	var lead := VehicleFactory.from_parts(truck, "truck_box" if truck else "sedan_ev", 0)
	var follower := VehicleFactory.from_parts(false, "sedan_nineties" if truck else "sedan_ev", 0)
	for car: Vehicle in [lead, follower] if reverse else [follower, lead]:
		car.road_traffic = traffic
		frame.add_child(car)
		var start: Vector3
		var lane: float
		if car == lead:
			start = (
				Vector3(-2020.714, 3.733652, 278.0419)
				if truck
				else Vector3(-2034.013, 4.517251, 274.7281)
			)
			lane = 30.3 if truck else -8.7
		else:
			start = (
				Vector3(-2030.82, 4.332075, 274.9008)
				if truck
				else Vector3(-2041.901, 5.081077, 273.7509)
			)
			lane = -30.3 if truck else 15.9
		var path := route.duplicate()
		path.append(path[-1] + town.dock_dir * 2.4)
		path.append(town.lot_xform() * Vector3(lane, Layout.LOT_Y, Layout.LOT_BACK + 4.8))
		car.position = path[0]
		car.drive(path)
		var idx := 0
		var best := INF
		for i in car.path.size() - 1:
			var dist := start.distance_squared_to(
				Geometry3D.get_closest_point_to_segment(start, car.path[i], car.path[i + 1])
			)
			if dist < best:
				best = dist
				idx = i + 1
		var axis := car.path[idx] - car.path[idx - 1]
		car.position = start
		car.rotation.y = atan2(axis.x, axis.z)
		var state := car.drive_motion()
		state.path = car.path.slice(idx)
		car.restore_drive_motion(state)
		frame.remove_child(car)
		frame.add_child(car)
		car.resume_drive(park.bind(town, lane))
		car.approach(town)
		car.entering_lot = true
		check(best < .01, "Recorded pose on generated approach")
	var hits := 0
	for tick in fps * 3:
		for car: Vehicle in [lead, follower] if reverse else [follower, lead]:
			if not car.path.is_empty():
				car.advance_service(4.0 / fps)
		if Samples.surfaces_intersect(lead, follower):
			hits += 1
	var label := (
		"%s followed by %s at %d FPS, leader first %s" % [lead.model, follower.model, fps, reverse]
	)
	check(hits == 0, label + " no contact")
	check(lead.path.is_empty() and follower.path.is_empty(), label + " both parked")
	frame.free()


func park(car: Vehicle, town: MapData.Town, lane: float) -> void:
	car.park_in_lane(
		(
			town.lot_xform()
			* Vector3(
				lane,
				Layout.LOT_Y,
				Layout.LANE_HEAD - (car.slots - 1) * .5 * Layout.SLOT - car.center_offset
			)
		),
		atan2(town.dock_dir.x, town.dock_dir.z)
	)


## Frame 4327 at Northpoint: two adjacent readers, with the longer rigid
## truck about to swing its rear across the gap to the dump trailer.
func _check_adjacent(town: MapData.Town, reverse: bool, fps: int) -> void:
	var traffic := RoadTraffic.new()
	var frame := Node3D.new()
	root.add_child(frame)
	var terminal := Terminal.new()
	terminal.town = town
	terminal.transform = town.terminal_xform()
	frame.add_child(terminal)
	var box := VehicleFactory.from_parts(true, "truck_box", 0)
	var rig := VehicleFactory.from_parts(true, "tractor_midroof", 0, "trailer_dump", 0)
	var order: Array[Vehicle] = [rig, box]
	if reverse:
		order.reverse()
	var world: Transform3D = town.plaza.square_frame.affine_inverse()
	for car in order:
		car.road_traffic = traffic
		frame.add_child(car)
		var x := -2.85 if car == box else -8.85
		var nose := 22.128 if car == box else 24.594
		car.position = world * Vector3(x, 0, nose - car.length * .5 - car.center_offset)
		car.rotation.y = atan2(town.dock_dir.x, town.dock_dir.z)
		car.straighten()
		var path := PackedVector3Array([terminal.lot_point(x, Layout.LOT_BACK)])
		var choice := preload("res://scripts/sim/plaza_attendant.gd").new(town.plaza.gates)
		choice.gate = 2 if car == box else 1
		choice.lane = TerminalLane.new(23.1 if car == box else -8.7)
		choice.finish_path(path, terminal, car == rig)
		car.drive(path, park.bind(town, choice.lane.v))
		car.approach(town)
		car.entering_lot = true
	var hits := 0
	var waits := 0
	for tick in fps * 2:
		var before := box.position
		for car in order:
			if not car.path.is_empty():
				car.advance_service(4.0 / fps)
		if box.entering_lot and box.position == before:
			waits += 1
		if Samples.surfaces_intersect(box, rig):
			hits += 1
	check(hits == 0, "Clear adjacent dump trailer throughout the box truck turn")
	check(
		waits > 0 and box.path.is_empty() and rig.path.is_empty(),
		"Hold before turning and release both trucks"
	)
	frame.free()


## Bramble Bay 1202 and 5365. Start while the first vehicle is leaving
## the aisle and watch its tail rotate into the lane on the next drive.
func _check_parking(town: MapData.Town, truck: bool, reverse: bool, fps: int) -> void:
	var frame := Node3D.new()
	root.add_child(frame)
	var traffic := RoadTraffic.new()
	var lead := VehicleFactory.from_parts(truck, "truck_tank" if truck else "pickup_fullsize", 0)
	var next := VehicleFactory.from_parts(truck, "truck_box" if truck else "pickup_midsize", 0)
	var order: Array[Vehicle] = [lead, next]
	if reverse:
		order.reverse()
	for car in order:
		car.road_traffic = traffic
		frame.add_child(car)
		car.speed = 20 if truck else 24
	lead.position = Vector3(-465.5072, 9, -297.8905) if truck else Vector3(-466.2763, 9, -297.4567)
	lead.rotation.y = atan2(.694484, -.719508) if truck else atan2(.840699, -.541502)
	var spot := Vector3(-469.9691, 9, -307.0352) if truck else Vector3(-481.2647, 9, -329.0011)
	lead.drive(
		PackedVector3Array([Vector3(-465.3502, 9, -298.0532)]),
		func(car: Vehicle) -> void: car.park_in_lane(spot, atan2(town.dock_dir.x, town.dock_dir.z))
	)
	next.position = (
		Vector3(-458.954, 9.220757, -286.7083) if truck else Vector3(-468.4979, 9, -288.7599)
	)
	next.rotation.y = atan2(-.853687, -.520787) if truck else atan2(-.482524, -.875883)
	var route := (
		PackedVector3Array(
			[
				Vector3(-461.1035, 9.067101, -288.4862),
				Vector3(-463.1743, 9, -291.5258),
				Vector3(-464.6376, 9, -294.3716),
				Vector3(-466.2776, 9, -294.9394),
				Vector3(-512.8391, 9, -273.6327)
			]
		)
		if truck
		else PackedVector3Array(
			[
				Vector3(-469.9734, 9, -291.6277),
				Vector3(-470.1648, 9, -292.3674),
				Vector3(-469.5046, 9, -293.3307),
				Vector3(-446.1412, 9, -307.9312)
			]
		)
	)
	next.drive(route.duplicate())
	next.path = route
	for car in order:
		car.approach(town)
		car.entering_lot = true
	var hits := 0
	for tick in fps:
		var a := lead.transform
		var b := next.transform
		for car in order:
			if not car.path.is_empty():
				car.advance_service(4.0 / fps)
		var end_a := lead.transform
		var end_b := next.transform
		for n in range(1, 13):
			lead.transform = a.interpolate_with(end_a, n / 12.0)
			next.transform = b.interpolate_with(end_b, n / 12.0)
			if Samples.surfaces_intersect(lead, next):
				hits += 1
		lead.transform = end_a
		next.transform = end_b
	check(hits == 0, "Parking %s reverse %s rate %d hits %d" % [lead.model, reverse, fps, hits])
	check(lead.path.is_empty() and next.path.is_empty(), "Both clear parking entrance")
	frame.free()
