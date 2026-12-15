extends "res://tests/rule_test_case.gd"
## Northpoint's oblique street on seed 32395. Check the front overhang at
## the end of the turn and the trailing axle after the tractor has cleared it.
const PlazaView = preload("res://scripts/world/northpoint_plaza.gd")
const Drives = preload("res://scripts/sim/terminal_drives.gd")
const Plan = preload("res://scripts/map/terminal_junction.gd")
const Apron = preload("res://scripts/sim/terminal_apron.gd")
const Tyres = preload("res://tools/tyre_samples.gd")
const Surface = preload("res://scripts/world/road_surface.gd")
var samples := 0
var misses := 0
var runs := 0


## Build only the roads. Parent the pending lamp glows here because this
## fixture stops before the normal night-light assembly.
class RoadFixture:
	extends WorldBuilder

	func build_roads() -> void:
		root = Node3D.new()
		grounding = preload("res://scripts/world/vehicle_grounding.gd").new()
		_build_roads()
		for glow in _lane_glows:
			root.add_child(glow)
		_lane_glows.clear()


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	seed(32395)
	var gen := MapGenerator.new()
	var data := gen.generate(32395)
	await TownOpening.prepare_without_scenery(data, gen.terrain)
	for town in data.dock_towns():
		if town.name != "Northpoint":
			continue
		var term := Terminal.new()
		term.town = town
		term.transform = town.terminal_xform()
		root.add_child(term)
		term.build_lanes(town.route_ids())
		var plan := Plan.new()
		plan.build_for_town(town, Plan.service_gates(term.lanes.values(), []))
		town.plaza = plan
		var builder := RoadFixture.new(data, gen.terrain)
		builder.build_roads()
		for turn in plan.movements:
			if turn.booth == Plan.EXIT and turn.street == 4:
				var street: Node3D = builder.street_nodes[Vector2i(town.id, turn.street)]
				var road: MeshInstance3D = street.get_node("Road")
				var surface := asphalt(road.mesh)
				var path := PackedVector3Array()
				Apron.append_exit(term, path, town.slip_offset(0), true, turn.line, plan)
				for cab in VehicleSpec.TRACTORS:
					for tow in VehicleSpec.TRAILERS:
						sweep(cab, tow, path, plan, surface)
				connected_street(term, plan, surface, turn)
		builder.root.free()
		term.free()
	print("Northpoint sweeps ", runs, " tyre samples ", samples, " misses ", misses)
	check(runs == 200 and misses == 0, "All rigs reach the street on asphalt")
	finish()


static func asphalt(mesh: Mesh) -> Surface:
	var surface := Surface.new()
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var points := PackedVector3Array()
	for i in range(0, vertices.size(), 3):
		var paved := true
		for j in range(i, i + 3):
			paved = paved and absf(uv[j].x) <= RoadMesh.ASPHALT_HALF + .001
		if paved:
			points.append_array(vertices.slice(i, i + 3))
	surface.add(points)
	return surface


func sweep(
	cab: String, tow: String, path: PackedVector3Array, plan: Plan, surface: Surface
) -> void:
	var car := VehicleFactory.from_parts(true, cab, 0, tow, 0)
	root.add_child(car)
	var body := car.get_child(0) as MeshInstance3D
	var wheels := Tyres.patches(body.mesh)
	car.position = path[0]
	var heading := path[1] - path[0]
	car.rotation.y = atan2(heading.x, heading.z)
	car.straighten()
	car.drive(path, car.finish_road_exit)
	var before := samples
	while not car.path.is_empty():
		car.advance_service(1.0 / 60.0)
		if (plan.square_frame * car.position).x > -20:
			continue
		for vertex in wheels:
			var p := body.global_transform * vertex
			var local := plan.square_frame * p
			if plan.apron.contains(local):
				continue
			samples += 1
			if not is_finite(surface.height(p)):
				if misses == 0:
					print(cab, " ", tow, " off asphalt at ", local)
				misses += 1
	check(samples > before, cab + " reached the street beyond the apron")
	car.free()
	runs += 1


## The opening does not send traffic down this future street. Stage the existing
## edge only for the drive builder, after the road mesh has been generated.
func connected_street(term: Terminal, plan: Plan, surface: Surface, turn: Plan.Movement) -> void:
	var mesh := MeshBuilder.new()
	mesh.xform = term.town.lot_xform()
	var town := term.town
	PlazaView.build(mesh, GlowBuilder.new(), plan, town, surface)
	var branch: PackedVector3Array = (
		StreetJunctionPlan.for_town(town).edges[turn.street].pts.duplicate()
	)
	branch.reverse()
	town.road_cross.push_front(branch)
	var arrivals: Array[PackedVector3Array] = []
	var exits: Array[PackedVector3Array] = []
	Drives.new().rebuild(town, arrivals, exits)
	town.road_cross.pop_front()
	var arm := int(town.road_main_b.size() > 1)
	var exit := PackedVector3Array()
	Apron.append_exit(term, exit, town.slip_offset(0), true, exits[arm], plan)
	var inbound := arrivals[arm * plan.gates.size()]
	check(
		exit.has(turn.line[-1]) and inbound[0].distance_to(branch[-1]) < 6,
		"Use the oblique street in both directions"
	)
	for cab in VehicleSpec.TRACTORS:
		for tow in VehicleSpec.TRAILERS:
			for step: float in [4.0 / 30, 4.0 / 60]:
				through_street(cab, tow, exit, plan, surface, step, false)
				through_street(cab, tow, inbound, plan, surface, step, true)


func through_street(
	cab: String,
	tow: String,
	path: PackedVector3Array,
	plan: Plan,
	surface: Surface,
	step: float,
	inbound: bool
) -> void:
	var car := VehicleFactory.from_parts(true, cab, 0, tow, 0)
	root.add_child(car)
	var body := car.get_child(0) as MeshInstance3D
	var trailer := car.trailer.get_child(0) as MeshInstance3D
	var tyres := {body: Tyres.patches(body.mesh), trailer: Tyres.patches(trailer.mesh)}
	car.position = path[0]
	var heading := path[1] - path[0]
	car.rotation.y = atan2(heading.x, heading.z)
	car.straighten()
	car.drive(path, Callable() if inbound else car.finish_road_exit)
	car.entering_lot = inbound
	var crossed := {}
	for tick in 1000:
		if car.path.is_empty():
			break
		car.advance_service(step)
		for part: MeshInstance3D in tyres:
			for point: Vector3 in tyres[part]:
				var p := part.global_transform * point
				var local := plan.square_frame * p
				# Check the union of the street and apron up to the next junction.
				if local.x > -20 or local.length() > 68:
					continue
				if local.length() > plan.SETBACK:
					crossed[part] = true
				samples += 1
				if not is_finite(surface.height(p)):
					if misses == 0:
						print("Miss ", cab, " ", tow, " ", local, " inbound ", inbound)
					misses += 1
	check(car.path.is_empty() and crossed.size() == 2, "Both cab and trailer cross the handoff")
	car.free()
	runs += 1
