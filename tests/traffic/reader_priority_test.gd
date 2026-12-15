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
		if town.name != "Northpoint":
			continue
		found = true
		town.plaza = Plan.new()
		town.plaza.build_for_town(town)
		var arrivals: Array[PackedVector3Array] = []
		var exits: Array[PackedVector3Array] = []
		preload("res://scripts/sim/terminal_drives.gd").new().rebuild(town, arrivals, exits)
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
