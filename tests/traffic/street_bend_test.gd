extends "res://tests/rule_test_case.gd"
## Northpoint exit 7 and its reverse, including the straight approaches where
## the tanker tyres extended past the kerb even with a corrected bend.
const Tyres = preload("res://tools/tyre_samples.gd")
const SurfaceAudit = preload("res://tools/road_audit_surface.gd")
const Plan = preload("res://scripts/map/terminal_junction.gd")
const Drives = preload("res://scripts/sim/terminal_drives.gd")
const BEND := Vector3(-1728.375, 13.34, 201.075)
const MODELS := [
	"sedan_compact",
	"sedan_luxury",
	"pickup_midsize",
	"truck_tank",
	"truck_box",
	"truck_step",
	"truck_reefer"
]
var samples := 0
var misses := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	seed(123)
	var generator := MapGenerator.new()
	var data := generator.generate(123)
	await TownOpening.prepare_without_scenery(data, generator.terrain)
	for town: MapData.Town in data.towns:
		if town.name == "Northpoint":
			town.plaza = Plan.new()
			town.plaza.build_for_town(town)
			check_lamps(town.plaza)
			check_street(town, SurfaceAudit.new(data, generator.terrain))
			break
	print("Northpoint bend samples ", samples, " misses ", misses)
	check(samples > 0 and misses == 0, "Both directions stay on the paved street")
	await _heron_key()
	finish()


func check_street(town: MapData.Town, surface: SurfaceAudit) -> void:
	var arrivals: Array[PackedVector3Array] = []
	var exits: Array[PackedVector3Array] = []
	Drives.new().rebuild(town, arrivals, exits)
	check(exits.size() > 7, "Northpoint exit 7 exists")
	if exits.size() <= 7:
		return
	for arrival in arrivals:
		if arrival[0].distance_to(exits[7][-1]) < 6:
			for model: String in MODELS:
				sweep(model, exits[7], surface)
				sweep(model, arrival, surface)
			return
	check(false, "Find the corresponding inbound street")


func sweep(model: String, path: PackedVector3Array, surface: SurfaceAudit) -> void:
	var car := VehicleFactory.from_parts(model in VehicleSpec.TRUCKS, model, 0)
	root.add_child(car)
	var body := car.get_child(0) as MeshInstance3D
	var wheels := Tyres.patches(body.mesh)
	car.position = path[0]
	var direction := path[1] - path[0]
	car.rotation.y = atan2(direction.x, direction.z)
	car.drive(path)
	var before := samples
	var failed := misses
	var closest := INF
	for step in 6000:
		if car.path.is_empty():
			break
		car.advance_service(1.0 / 60)
		closest = minf(closest, car.position.distance_to(BEND))
		if car.position.distance_to(BEND) > 30:
			continue
		for point in wheels:
			var world := body.global_transform * point
			samples += 1
			var kind := surface.classify(world)
			if kind != "road":
				if misses == failed:
					print(model, " on ", kind, " at ", world)
				misses += 1
	check(car.path.is_empty() and samples > before and closest < 6, model + " traverses bend")
	car.free()


func check_lamps(plan: Plan) -> void:
	var ground := preload("res://scripts/world/vehicle_grounding.gd").new()
	var caps := PackedVector3Array()
	var lights := preload("res://scripts/world/street_lights.gd").new(
		ground, func(a: Vector3, _b: Vector3, _spread: float, _kind: int) -> void: caps.append(a)
	)
	var street := PackedVector3Array([Vector3.ZERO, Vector3.RIGHT * 48])
	var post: Vector3 = TownGround.street_lamp_spots(street, Vector3.ZERO)[0][0]
	ground.surface.add(
		PackedVector3Array(
			[
				post + Vector3.LEFT + Vector3.BACK,
				post + Vector3.RIGHT + Vector3.BACK,
				post + Vector3.FORWARD
			]
		)
	)
	for pilot in [false, true]:
		var node := Node3D.new()
		var glow := lights.add_lane(node, street, Vector3.ZERO, plan if pilot else null)
		var lamps := node.get_node("Lamps") as MeshInstance3D
		check(
			(lamps.mesh == null or lamps.mesh.get_surface_count() == 0) == pilot,
			"Only pilot omits obstructing lamp"
		)
		check((glow == null) == pilot and caps.size() == 1, "Omit matching glow and perch")
		if glow:
			glow.free()
		node.free()


## Seed 32395, the Mega Mart truck approaching the junction of streets 66 and 58.
func _heron_key() -> void:
	seed(32395)
	var generator := MapGenerator.new()
	var data := generator.generate(32395)
	await TownOpening.prepare_without_scenery(data, generator.terrain)
	for town in data.towns:
		if town.name != "Heron Key":
			continue
		town.plaza = Plan.new()
		town.plaza.build_for_town(town)
		for lot in town.growth_lots:
			if lot.model != "mega_mart" or lot.store_drive.size() < 3:
				continue
			var surface := SurfaceAudit.new(data, generator.terrain, true)
			var trial := preload("res://scripts/sim/plaza_admissions.gd").new()
			trial.paths = Drives.new().arrivals_for_drive(town, lot.store_drive)
			trial.street_count = 0
			for dt: float in [4.0 / 30, 4.0 / 60, 1.0 / 60, 8.0 / 30]:
				var rig := VehicleFactory.from_parts(
					true, "tractor_longnose", 0, "trailer_container", 0
				)
				rig.road_traffic.fit_wheels = surface.grounding.fit
				root.add_child(rig)
				_sweep_rig(rig, trial.arrival_path(2, rig), dt, surface)
				rig.free()
			return
	check(false, "Find the Heron Key store approach")


func _sweep_rig(rig: Vehicle, path: PackedVector3Array, dt: float, surface: SurfaceAudit) -> void:
	const TURN := Vector3(1533.824, 12.464, 718.865)
	rig.position = path[0]
	var direction := path[1] - path[0]
	rig.rotation.y = atan2(direction.x, direction.z)
	rig.straighten()
	rig.drive(path)
	rig.entering_lot = true
	var cab := rig.get_child(0) as MeshInstance3D
	var trailer := rig.trailer.get_child(0) as MeshInstance3D
	var tyres := {cab: Tyres.patches(cab.mesh), trailer: Tyres.patches(trailer.mesh)}
	var traversed := {cab: false, trailer: false}
	var total := 0
	var outside := 0
	for tick in 600:
		if rig.path.is_empty() or rig.position.x > 1590:
			break
		for body: MeshInstance3D in tyres:
			var distance := body.global_position.distance_to(TURN)
			if distance > 24:
				continue
			if distance < 6:
				traversed[body] = true
			for point: Vector3 in tyres[body]:
				total += 1
				if surface.classify(body.global_transform * point, true) != "road":
					outside += 1
		rig.advance_service(dt)
	print("Heron Key step ", dt, " samples ", total, " misses ", outside)
	check(traversed[cab] and traversed[trailer] and total > 0, "Both bodies cross the bend")
	check(outside == 0, "Keep tractor and trailer tyres on the paved bend")
