extends "res://tests/rule_test_case.gd"
## Follow the actual tyre patches around Madrona's angled booth entrance.
const Drives = preload("res://scripts/sim/terminal_drives.gd")
const Tyres = preload("res://tools/tyre_samples.gd")
const Surface = preload("res://scripts/world/road_surface.gd")
const Turn = preload("res://scripts/sim/street_turn.gd")
var surface := Surface.new()
var misses := 0
var samples := 0
var runs := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	seed(777)
	var gen := MapGenerator.new()
	var region := gen.generate(777)
	await TownOpening.prepare_without_scenery(region, gen.terrain)
	var town: MapData.Town
	for site in region.dock_towns():
		if site.name == "Madrona":
			town = site
	var flags := PackedStringArray(["--madrona-turns", "--madrona-exit"])
	SessionLaunchOptions.new(flags).prepare_terminal_pilot(region)
	check(not town.trial_ticket_curve, "Existing pilot keeps its original pavement")
	var original: Array[PackedVector3Array] = []
	Drives.new().rebuild(town, [], original)
	flags.append("--madrona-apron")
	SessionLaunchOptions.new(flags).prepare_terminal_pilot(region)
	check(town.trial_ticket_curve, "Pavement pilot active")
	check_following(town)
	var builder := WorldBuilder.new(region, gen.terrain)
	var world := await builder.build()
	builder.refresh_streets(town)
	var road: MeshInstance3D = world.get_node("Roads")
	surface.add(road.mesh.get_faces())
	for key: Vector2i in builder.street_nodes:
		var node: Node3D = builder.street_nodes[key]
		if key.x == town.id and node.visible:
			road = node.get_node("Road")
			surface.add(road.mesh.get_faces())
	var arrivals: Array[PackedVector3Array] = []
	var exits: Array[PackedVector3Array] = []
	Drives.new().rebuild(town, arrivals, exits)
	check(arrivals.size() == 30 and exits.size() == 10, "All ten branches and three gates")
	for i in exits.size():
		check(exits[i][-1] == original[i][-1], "Same destination")
		for fps in [30, 60]:
			check_exit(town, exits[i], original[i], fps)
	for key: String in ["sedan_compact", "van_shuttle", "truck_step", "truck_tank"]:
		var car := VehicleFactory.from_parts(key in VehicleSpec.TRUCKS, key, 0)
		root.add_child(car)
		var wheels := Tyres.patches((car.get_child(0) as MeshInstance3D).mesh)
		check(not wheels.is_empty(), key + " wheels")
		for path in arrivals:
			sweep(car, Turn.trim(path), wheels, town.road_main_a[-1])
		for path in exits:
			sweep(car, path, wheels, town.road_main_a[-1])
		car.free()
	world.free()
	print("Bend runs ", runs, " samples ", samples, " misses ", misses)
	check(runs == 160 and misses == 0, "Tyres stay on the road through the turn")
	finish()


func sweep(
	car: Vehicle, path: PackedVector3Array, wheels: PackedVector3Array, centre: Vector3
) -> void:
	var h := path[1] - path[0]
	car.position = path[0]
	car.rotation.y = atan2(h.x, h.z)
	car.drive(path)
	var body := car.get_child(0) as MeshInstance3D
	var before := samples
	var ticks := 0
	while not car.path.is_empty() and ticks < 18000:
		car.advance_service(1. / 60)
		ticks += 1
		if car.position.distance_to(centre) > 20:
			continue
		for p in wheels:
			var point := body.global_transform * p
			if point.distance_to(centre) > 14:
				continue
			samples += 1
			if not is_finite(surface.height(point)):
				if misses == 0:
					print("First tyre outside pavement ", point)
				misses += 1
	check(car.path.is_empty() and samples > before, "Completed a sampled bend")
	runs += 1


## Measure the actual heading through the first corner, before the next junction.
func check_exit(
	town: MapData.Town, path: PackedVector3Array, original: PackedVector3Array, fps: int
) -> void:
	var van := VehicleFactory.from_parts(false, "van_compact", 0)
	root.add_child(van)
	var approach := original[1] - original[0]
	var street := original[3] - original[2]
	van.position = path[0]
	van.rotation.y = atan2(approach.x, approach.z)
	var target := atan2(street.x, street.z)
	var expected := absf(angle_difference(van.rotation.y, target))
	van.drive(path)
	van.approach(town)
	var turned := 0.
	var eased := false
	for tick in range(fps):
		var before := van.rotation.y
		var start := van.position
		van.advance_service(4. / fps)
		if start.distance_to(town.road_main_a[-1]) < 2. * Vehicle.TURN_RADIUS:
			eased = true
			check(start.distance_to(van.position) < van.speed * 4. / fps * .9, "Ease through exit")
		turned += absf(angle_difference(before, van.rotation.y))
		if (van.position - original[2]).dot(street.normalized()) >= 6.:
			break
	check(eased, "Sampled inside the junction")
	check(absf(angle_difference(van.rotation.y, target)) < deg_to_rad(1.), "Aligned with street")
	check(turned < expected + deg_to_rad(1.), "No countersteer at %d FPS" % fps)
	van.free()


func check_following(town: MapData.Town) -> void:
	var pickup := VehicleFactory.from_parts(false, "pickup_squarebody", 0)
	var suv := VehicleFactory.from_parts(false, "suv_offroad", 0)
	suv.approach(town)
	pickup.position = Vector3(-1595.969, 8.484346, -300.7357)
	suv.position = Vector3(-1589.857, 7.733396, -304.8065)
	var room := Vehicle.StreetPriority.bend_gap(suv, pickup, Vector3.FORWARD, Vector3.RIGHT)
	check(is_zero_approx(room), "Hold while the pickup swings across the SUV")
	check(
		is_inf(Vehicle.StreetPriority.bend_gap(suv, pickup, Vector3.FORWARD, Vector3.FORWARD)),
		"Ordinary following on straights"
	)
	pickup.free()
	suv.free()
