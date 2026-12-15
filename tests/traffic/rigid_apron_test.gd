extends "res://tests/rule_test_case.gd"
## Sweep actual tyre patches on the production apron, including reader realignment.
const Drives = preload("res://scripts/sim/terminal_drives.gd")
const Tyres = preload("res://tools/tyre_samples.gd")
const Plan = preload("res://scripts/map/terminal_junction.gd")
const View = preload("res://scripts/world/northpoint_plaza.gd")
const Surface = preload("res://scripts/world/road_surface.gd")
const MODELS = [
	"sedan_compact",
	"pickup_fullsize",
	"van_shuttle",
	"truck_step",
	"truck_reefer",
	"truck_box",
	"truck_tank"
]
var grounding: RefCounted
var sign_margin := INF
var runs := 0
var misses := 0
var clearance := INF
var samples := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	seed(123)
	var gen := MapGenerator.new()
	var region := gen.generate(123)
	await TownOpening.prepare_without_scenery(region, gen.terrain)
	var sites: Array[MapData.Town] = []
	for town in region.dock_towns():
		if town.name not in ["Northpoint", "Bramble Bay"]:
			continue
		var term := Terminal.new()
		term.town = town
		term.transform = town.terminal_xform()
		root.add_child(term)
		town.plaza = Plan.new()
		town.plaza.build_for_town(town)
		var dests: Array[int] = []
		for i in town.route_ids().size():
			dests.append(i)
		term.build_lanes(dests)
		var last := 8.7 if town.name == "Bramble Bay" else -2.85
		check(
			town.plaza.gates.size() == 3 and is_equal_approx(town.plaza.gates[2], last),
			town.name + " gates"
		)
		sites.append(town)
		term.free()
	check(sites.size() == 2, "Both pilot towns")
	var builder := WorldBuilder.new(region, gen.terrain)
	var world := await builder.build()
	for town in sites:
		grounding = builder.grounding
		builder.refresh_streets(town)
		audit(town, builder)
	world.free()
	print(
		"Rigid sweeps ",
		runs,
		" samples ",
		samples,
		" misses ",
		misses,
		" post margin ",
		clearance,
		" overhead ",
		sign_margin
	)
	check(
		runs == 588 and is_finite(clearance) and misses == 0 and clearance >= .25,
		"Clear pavement and footings"
	)
	finish()


func audit(town: MapData.Town, builder: WorldBuilder) -> void:
	var plan: Plan = town.plaza
	var mb := MeshBuilder.new()
	mb.xform = town.lot_xform()
	var surface := Surface.new()
	View.build(mb, GlowBuilder.new(), plan, town, surface)
	# Include the joined square as well as the strips that end at its kerbs.
	var strips: Array[MeshInstance3D] = [builder.root.get_node("Roads")]
	for index in plan.setbacks:
		var node: Node3D = builder.street_nodes[Vector2i(town.id, index)]
		check(node.visible, "Visible approach %d" % index)
		strips.append(node.get_node("Road"))
	for strip in strips:
		var mesh := strip.mesh
		var arrays := mesh.surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var asphalt := PackedVector3Array()
		for i in range(0, points.size(), 3):
			var paved := true
			for j in range(i, i + 3):
				paved = paved and absf(uv[j].x) <= RoadMesh.ASPHALT_HALF + .001
			if paved:
				asphalt.append_array(points.slice(i, i + 3))
		surface.add(asphalt)
	var arrivals: Array[PackedVector3Array] = []
	var exits: Array[PackedVector3Array] = []
	Drives.new().rebuild(town, arrivals, exits)
	check_joins(town, arrivals, exits)
	for key: String in MODELS:
		var car := VehicleFactory.from_parts(key in VehicleSpec.TRUCKS, key, 0)
		root.add_child(car)
		var mesh := (car.get_child(0) as MeshInstance3D).mesh
		var wheels := Tyres.patches(mesh)
		var bounds := mesh.get_aabb()
		check(not wheels.is_empty(), key + " wheel patches")
		for path in arrivals:
			# Roll straight through the reader until the rear tyres leave the apron.
			var approach := path.duplicate()
			approach.append(path[-1] + town.dock_dir * 14)
			sweep(
				car,
				approach,
				plan,
				surface,
				wheels,
				bounds,
				town.lot_xform().origin.y + Layout.LOT_Y
			)
		for path in exits:
			sweep(
				car, path, plan, surface, wheels, bounds, town.lot_xform().origin.y + Layout.LOT_Y
			)
		car.free()


func sweep(
	car: Vehicle,
	path: PackedVector3Array,
	plan: Plan,
	surface: Surface,
	wheels: PackedVector3Array,
	bounds: AABB,
	floor_y: float
) -> void:
	var h := path[1] - path[0]
	car.position = path[0]
	car.rotation.y = atan2(h.x, h.z)
	car.drive(path)
	var before := samples
	var failed := misses
	var highest := -INF
	var body := car.get_child(0) as MeshInstance3D
	while not car.path.is_empty():
		car.advance_service(1.0 / 60)
		var pose := plan.square_frame * car.transform
		if absf(pose.origin.x) > 65 or pose.origin.z < -20 or pose.origin.z > plan.depth + 20:
			continue
		body.transform = Transform3D.IDENTITY
		grounding.fit(car, body)
		if absf(pose.origin.z - plan.apron.canopy) < bounds.size.z * car.scale.z + 3.7:
			var box := body.global_transform * bounds
			var local_box := (plan.square_frame * body.global_transform) * bounds
			if (
				local_box.position.z <= plan.apron.canopy + 3.5
				and local_box.end.z >= plan.apron.canopy - 3.7
				and local_box.end.x > plan.apron.posts[0]
				and local_box.position.x < plan.apron.posts[1]
			):
				highest = maxf(highest, box.end.y - floor_y)
			check_posts(pose.translated_local(bounds.get_center()), bounds.size, plan.apron)
		for p: Vector3 in wheels:
			var local := plan.square_frame * (body.global_transform * p)
			# Follow the turning wheels across the street side of the square.
			# Beyond that, the town street owns the surface.
			var crossing := local.z >= -7.0 and absf(local.x) <= 16.0
			if absf(local.x) > 45 or (local.z < 0 and not crossing) or local.z > plan.depth - .001:
				continue
			samples += 1
			if not is_finite(surface.height(body.global_transform * p)):
				if failed == misses:
					print("Missed ", car.model, " at ", local)
				misses += 1
	sign_margin = minf(sign_margin, Plan.Apron.LOWEST - highest)
	check(
		samples > before and is_finite(highest) and highest < Plan.Apron.LOWEST,
		(
			"Traverse square and clear signs: "
			+ car.model
			+ " "
			+ str(highest)
			+ " "
			+ str(samples - before)
		)
	)
	runs += 1


func check_posts(pose: Transform3D, size: Vector3, apron: Plan.Apron) -> void:
	var x := pose.basis.x * size.x * .5
	var z := pose.basis.z * size.z * .5
	for side in apron.posts:
		var delta := Vector3(side - pose.origin.x, 0, apron.canopy - pose.origin.z)
		var separation := -INF
		for axis: Vector3 in [
			pose.basis.x.normalized(), pose.basis.z.normalized(), Vector3.RIGHT, Vector3.BACK
		]:
			var extent := (
				absf(axis.dot(x))
				+ absf(axis.dot(z))
				+ Plan.Apron.FOOT * .5 * (absf(axis.x) + absf(axis.z))
			)
			separation = maxf(separation, absf(axis.dot(delta)) - extent)
		clearance = minf(clearance, separation)


## The wheel sweep alone cannot detect a fallback drive across a paved square.
## Check the actual street-to-turn splice after the terminal assigns its readers.
func check_joins(
	town: MapData.Town, arrivals: Array[PackedVector3Array], exits: Array[PackedVector3Array]
) -> void:
	var plan: Plan = town.plaza
	var branches := Drives.branches_for(town)
	var gates := plan.gates.size()
	check(exits.size() == branches.size(), town.name + " one exit per street route")
	check(arrivals.size() == branches.size() * gates, town.name + " all readers reachable")
	for i in branches.size():
		var turns := plan.turns(plan.departure(branches[i]))
		check(turns.size() == gates + 1, town.name + " no legacy fallback")
		for turn in turns:
			var outbound := turn.booth == Plan.EXIT
			var path := exits[i] if outbound else arrivals[i * gates + turn.booth]
			var label := "%s route %d booth %d" % [town.name, i, turn.booth]
			check(joined(path, turn.line, outbound), label + " follows its planned turn")


static func joined(path: PackedVector3Array, turn: PackedVector3Array, outbound: bool) -> bool:
	var split := turn.size() if outbound else path.size() - turn.size()
	if split < 2 or split + 1 >= path.size():
		return false
	var actual := path.slice(0, split) if outbound else path.slice(split)
	if actual != turn:
		return false
	var bridge := path[split] - path[split - 1]
	var run := Vector2(bridge.x, bridge.z).length()
	if run < .001 or absf(bridge.y) > MapGenerator.ROAD_GRADE_STEEP * run:
		return false
	# Seed 123 changes heading by at most 2.35 degrees on either side.
	var before := path[split - 1] - path[split - 2]
	var after := path[split + 1] - path[split]
	return maxf(before.angle_to(bridge), bridge.angle_to(after)) < deg_to_rad(3)
