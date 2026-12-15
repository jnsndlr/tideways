extends "res://tests/rule_test_case.gd"
## Northpoint's oblique exit on seed 32395. Follow the front wheels beyond
## the path endpoint where the cab overhangs the street-side handoff.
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
		builder.root.free()
		term.free()
	print("Northpoint cab sweeps ", runs, " tyre samples ", samples, " misses ", misses)
	check(runs == 40 and misses == 0, "All rigs reach the street on asphalt")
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
