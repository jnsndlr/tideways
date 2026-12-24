extends SceneTree
## Sample moving tyres near outbound grade or inbound terrain flags.
## Only probe visible roads. A missing sample can also mean a different surface.
const Patches = preload("res://tools/tyre_samples.gd")
const Surface = preload("res://scripts/world/road_surface.gd")
const RADIUS := 7.0
var sample_radius := RADIUS
var full_approach := false
var passed_fork := false
var main: Node
var frame := 0
var layers := Layers.new()
var visible_ground := Surface.new()
var missing_ground := 0

var buried_site := ""
var focus: Vector3
var seen := {}
var patches := {}
var missing := 0
var count := 0
var worst := 0.0
var label := ""
var uphill := false
var check_grade := false
var square: Transform3D
var observations := 0
var contacts := 0


class Layers:
	var top := Surface.new()
	var underside := Surface.new()
	var buried := 0
	var layered := 0
	var spread := 0.0
	var cover := 0.0

	func add(vertices: PackedVector3Array) -> void:
		top.add(vertices)
		# Reflection lets the same XZ height query find the lowest layer.
		underside.add(Transform3D.FLIP_Y * vertices)

	func sample(world: Vector3, terrain_y: float) -> float:
		var height := top.height(world)
		if not is_finite(height):
			return height
		var separation := height + underside.height(world)
		var soil := terrain_y - height
		if separation > .05:
			layered += 1
			spread = maxf(spread, separation)
		if soil > .05:
			buried += 1
			cover = maxf(cover, soil)
		return height

	func reset_counts() -> void:
		layered = 0
		spread = 0.0
		buried = 0
		cover = 0.0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for arg in args:
		if arg.begins_with("--buried-in="):
			buried_site = arg.trim_prefix("--buried-in=")
			if buried_site.is_empty() or "--controlled" in args:
				push_error("Inbound terrain checks require a live site")
				quit(1)
				return
	if "--probe-paired-grade" in args:
		if not valid_pair_probe(args, buried_site):
			push_error("Paired grade probe requires the live Northpoint crossing and both pilots")
			quit(1)
			return
	elif not buried_site.is_empty() and "--terminal-pair" in args:
		push_error("Use --probe-paired-grade for paired inbound terrain checks")
		quit(1)
		return
	var scene := (
		"res://scenes/main_map.tscn" if "--opening" in args else "res://scenes/sandbox.tscn"
	)
	main = load(scene).instantiate()
	root.add_child(main)


static func valid_pair_probe(args: PackedStringArray, site: String) -> bool:
	return (
		site == "-1713,15,37"
		and "--seed=123" in args
		and "--terminal-pair" in args
		and "--street-grades" in args
		and "--opening" not in args
		and "--northpoint-plaza" not in args
		and "--controlled" not in args
	)


func _paired_terminals_present() -> bool:
	var sites: Array[String] = []
	for town in main.map.terminal_towns():
		if town.plaza:
			sites.append(town.name)
	sites.sort()
	return main.map.map_seed == 123 and sites == ["Bramble Bay", "Northpoint"]


func _process(_delta: float) -> bool:
	frame += 1
	if frame == 5:
		Engine.time_scale = 4.0
		if not _select_site():
			quit(1)
			return true
		_index_roads()
		if "--controlled" in OS.get_cmdline_user_args():
			_controlled()
			return true
	if frame < 5:
		return false
	if uphill or full_approach:
		_check_contacts()
	for car: Vehicle in main.sim.moving_vehicles:
		var moving := car.is_leaving_terminal() if buried_site.is_empty() else car.entering_lot
		if full_approach:
			moving = car.is_leaving_terminal() or car.entering_lot
		if uphill:
			if not (car.is_leaving_terminal() or car.entering_lot):
				continue
			if (
				car.position.distance_squared_to(focus) > 1600
				and (square * car.position).length() > 65
			):
				continue
		elif not moving or car.position.distance_squared_to(focus) > (sample_radius + 33.) ** 2:
			continue
		_sample(car, car.get_child(0), car.model)
		if car.trailer:
			var body := car.trailer.get_child(0)
			_sample(
				car,
				body.get_node_or_null("Bogie") if body.has_node("Bogie") else body,
				car.trailer_model
			)
	if frame == 6000:
		if uphill or full_approach:
			var trips: Array[int] = []
			for ferry: Ferry in main.sim.ferries:
				trips.append(ferry.trips)
			var ledger: CompanyLedger = main.sim.ledger
			print(
				"SERVICE|",
				trips,
				"|",
				ledger.cars_total,
				"|",
				ledger.passengers_total,
				"|",
				ledger.revenue_total
			)
			print("CONTACTS|", observations, "|", contacts)
		_report(
			(
				"live-both"
				if uphill or full_approach
				else "live-out" if buried_site.is_empty() else "live-in"
			)
		)
		var tag := "GRADE_EXIT|" if buried_site.is_empty() else "BURIED_IN|"
		print(tag, label, "|", seen.size(), "|", count, "|", missing, "|", worst)
		quit(
			int(
				(
					count == 0
					or missing_ground > 0
					or ((uphill or full_approach) and (contacts > 0 or observations == 0))
					or (full_approach and not passed_fork)
					or ((uphill or check_grade) and not _supported())
				)
			)
		)
		return true
	return false


func _select_site() -> bool:
	var key := "opening" if "--opening" in OS.get_cmdline_user_args() else str(main.map.map_seed)
	if not _select(key):
		push_error("Expected one matching default road site for " + key)
		return false
	var args := OS.get_cmdline_user_args()
	if "--probe-paired-grade" in args and not _paired_terminals_present():
		push_error("Expected Bramble Bay and Northpoint terminal plans")
		return false
	uphill = "--uphill-roads" in args and "--probe-paired-grade" not in args
	check_grade = "--street-grades" in args
	if check_grade:
		var trial = main.builder.grade_trial
		if (
			not trial
			or not trial.matched
			or buried_site.is_empty()
			or trial.centre.distance_to(focus) > trial.blend_radius
		):
			push_error("Expected the selected grade pilot at " + label)
			return false
	if "--full-approach" in args:
		if (
			buried_site.is_empty()
			or uphill
			or main.map.map_seed != 777
			or label.get_slice("|", 1) != "Bramble Bay"
		):
			push_error("Full approach requires an inbound site")
			return false
		full_approach = true
		sample_radius = 78.
	if uphill and not _index_terminal():
		push_error("Missing uphill terminal pavement for " + label)
		return false
	return true


func _check_contacts() -> void:
	const Samples = preload("res://tests/traffic/vehicle_contact_samples.gd")
	var nearby: Array[Vehicle] = []
	for car: Vehicle in main.sim.moving_vehicles:
		if car.position.distance_to(focus) >= (sample_radius + 33. if full_approach else 47.):
			continue
		observations += 1
		# Require the outbound SUV beyond the old endpoint with freight still present.
		if (
			full_approach
			and car.is_leaving_terminal()
			and car.model == "suv_luxury"
			and car.position.x < MapData.BRAMBLE_FORK.x - 10.
		):
			for truck: Vehicle in main.sim.moving_vehicles:
				if (
					truck.trailer
					and truck.entering_lot
					and truck.position.distance_to(car.position) < 8.
				):
					passed_fork = true
		for other in nearby:
			if Samples.surfaces_intersect(car, other):
				contacts += 1
				if contacts <= 5:
					print("CONTACT|", frame, "|", car.model, "|", other.model)
		nearby.append(car)


func _supported() -> bool:
	return (
		missing == 0
		and layers.buried == 0
		and layers.layered == 0
		and missing_ground == 0
		and absf(worst) <= .20
	)


func _select(key: String) -> bool:
	for line in FileAccess.get_file_as_string("res://tests/fixtures/road_layouts.txt").split("\n"):
		var parts := line.split("|")
		if (
			parts.size() != 7
			or parts[0] != ("grade" if buried_site.is_empty() else "buried")
			or parts[1] != key
			or parts[3] != "default"
			or parts[4] != ("out" if buried_site.is_empty() else "in")
			or (not buried_site.is_empty() and parts[5] != buried_site)
		):
			continue
		if not label.is_empty():
			return false
		label = key + "|" + parts[2] + "|" + parts[5]
		var pos := parts[5].split_floats(",")
		focus = Vector3(pos[0], pos[1], pos[2])
	return not label.is_empty()


## Read the actual committed mesh, including the inactive terminal after opening.
func _index_terminal() -> bool:
	for town in main.map.dock_towns():
		if town.name != label.get_slice("|", 1) or not town.plaza or not town.plaza.trial_approach:
			continue
		if not town.built and not main.sim.open_terminal(town):
			return false
		square = town.plaza.square_frame
		var node: MeshInstance3D = main.builder.root.find_child(
			town.name + " Terminal", true, false
		)
		if not node or not node.is_visible_in_tree():
			return false
		var arrays := node.mesh.surface_get_arrays(0)
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var verts: PackedVector3Array = node.global_transform * arrays[Mesh.ARRAY_VERTEX]
		var apron: MeshInstance3D = main.builder.root.find_child(town.name + " Apron", true, false)
		if not apron or not apron.is_visible_in_tree():
			return false
		var road: PackedVector3Array = (
			apron.global_transform * apron.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		)
		var lot := PackedVector3Array()
		var level: float = town.lot_xform().origin.y + Layout.LOT_Y
		for i in range(0, verts.size(), 3):
			if (
				_matches(colors[i], WorldBuilder.ASPHALT)
				and absf(verts[i].y - level) < .001
				and verts[i].y == verts[i + 1].y
				and verts[i].y == verts[i + 2].y
			):
				lot.append_array(verts.slice(i, i + 3))
		layers.add(road)
		layers.add(lot)
		return not road.is_empty() and not lot.is_empty()
	return false


static func _matches(a: Color, b: Color) -> bool:
	# Mesh colors are quantized to bytes.
	return maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b))) < .005


## The road trial cuts the rendered ground without changing the simulation height grid.
## Read the actual indexed triangles near the sample, including tile boundaries.
static func index_ground(
	surface: Surface, tile: MeshInstance3D, at: Vector3, radius := RADIUS
) -> void:
	var box := tile.global_transform * tile.mesh.get_aabb()
	if (
		absf(at.x - box.get_center().x) > box.size.x * .5 + radius
		or absf(at.z - box.get_center().z) > box.size.z * .5 + radius
	):
		return
	var points := PackedVector3Array()
	var faces := tile.global_transform * tile.mesh.get_faces()
	for i in range(0, faces.size(), 3):
		var lo := faces[i].min(faces[i + 1]).min(faces[i + 2])
		var hi := faces[i].max(faces[i + 1]).max(faces[i + 2])
		if (
			at.x + radius < lo.x
			or at.x - radius > hi.x
			or at.z + radius < lo.z
			or at.z - radius > hi.z
		):
			continue
		points.append_array(faces.slice(i, i + 3))
	surface.add(points)


func _index_roads() -> void:
	for node in main.builder.root.get_children():
		if not node is Node3D or not node.visible:
			continue
		if node is MeshInstance3D and node.name.begins_with("Terrain_") and node.mesh:
			if uphill:
				var box: AABB = node.global_transform * node.get_aabb()
				if box.grow(150).has_point(focus):
					visible_ground.add(node.global_transform * node.mesh.get_faces())
			else:
				index_ground(visible_ground, node, focus, sample_radius)
			continue
		if full_approach and node.name.begins_with("BigBox_"):
			var store := node.get_child(0) as MeshInstance3D
			if store and store.mesh:
				var faces := store.mesh.get_faces()
				var pad := PackedVector3Array()
				const DECK = preload("res://scripts/world/store_frontage.gd").DECK
				for i in range(0, faces.size(), 3):
					if (
						absf(faces[i].y - DECK) < .001
						and faces[i].y == faces[i + 1].y
						and faces[i].y == faces[i + 2].y
					):
						pad.append_array(faces.slice(i, i + 3))
				layers.add(store.global_transform * pad)
		if full_approach and node.name == "DriveShoulder":
			layers.add(node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
		var road: MeshInstance3D
		if (
			node.name == "Roads"
			or node.name.begins_with("Junction_")
			or node.name == "TicketApproaches"
		):
			road = node
		elif node.name.begins_with("Street_"):
			road = node.get_node("Road")
		if road and road.mesh and road.mesh.get_surface_count():
			var vertices: PackedVector3Array = (
				road.global_transform * road.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			)
			layers.add(vertices)


func _sample(car: Vehicle, body: MeshInstance3D, model: String) -> void:
	if not patches.has(body.mesh):
		patches[body.mesh] = Patches.patches(body.mesh)
	for p: Vector3 in patches[body.mesh]:
		var world := body.global_transform * p
		if uphill:
			var q := square * world
			var feeder: bool = (
				main.map.map_seed == 123 and q.x < 0 and q.x >= -109 and absf(q.z - q.x * .35) < 23
			)
			if not feeder and world.distance_squared_to(focus) > 1225. and q.length() > 35.:
				continue
		elif world.distance_squared_to(focus) > sample_radius * sample_radius:
			continue
		seen[car.get_instance_id()] = true
		var ground := visible_ground.height(world)
		if not is_finite(ground):
			missing_ground += 1
		var height := layers.sample(world, ground)
		if not is_finite(height):
			if missing < 5:
				print("MISS|", world)
			missing += 1
			continue
		count += 1
		var error := world.y - height
		if absf(error) > absf(worst):
			worst = error
			print("PEAK|", label, "|", frame, "|", model, "|", world, "|", error)


## Exercise every exit at an inactive site without adding demand to the company.
func _controlled() -> void:
	var arrivals: Array[PackedVector3Array] = []
	var exits: Array[PackedVector3Array] = []
	for town in main.map.towns:
		if town.name == label.get_slice("|", 1):
			preload("res://scripts/sim/terminal_drives.gd").new().rebuild(town, arrivals, exits)
			break
	var outbound := _drive(exits, "out")
	if "--both" in OS.get_cmdline_user_args():
		var inbound := _drive(arrivals, "in")
		outbound = outbound and inbound
	quit(int(not outbound))


func _report(direction: String) -> void:
	print("MISSING_TERRAIN|", label, "|", direction, "|", missing_ground)
	print(
		"LAYERS|",
		label,
		"|",
		direction,
		"|",
		layers.layered,
		"|",
		layers.spread,
		"|",
		layers.buried,
		"|",
		layers.cover
	)


func _drive(paths: Array[PackedVector3Array], direction: String) -> bool:
	seen.clear()
	count = 0
	missing = 0
	worst = 0.0
	missing_ground = 0
	layers.reset_counts()
	var completed := 0
	for path in paths:
		var car := (
			VehicleFactory.from_parts(true, "tractor_aero", 0, "trailer_van", 0)
			if uphill
			else VehicleFactory.from_parts(false, "sedan_compact", 0)
		)
		root.add_child(car)
		car.position = path[0]
		var forward := path[1] - path[0]
		car.rotation.y = atan2(forward.x, forward.z)
		if uphill:
			car.road_traffic = main.sim.road_traffic
			car.straighten()
		car.drive(path)
		for tick in 4000:
			frame = tick
			if not uphill or tick > 0:
				_sample(car, car.get_child(0), car.model)
				if car.trailer:
					var tow := car.trailer.get_child(0)
					_sample(
						car,
						tow.get_node("Bogie") if tow.has_node("Bogie") else tow,
						car.trailer_model
					)
			if car.path.is_empty():
				completed += 1
				break
			car.advance_service(4.0 / 30)
			if uphill:
				main.builder.grounding.fit(car, car.get_child(0))
		car.free()
	_report(direction)
	print(
		"CONTROL_EXIT|" if direction == "out" else "CONTROL_ENTRY|",
		label,
		"|",
		paths.size(),
		"|",
		seen.size(),
		"|",
		count,
		"|",
		missing,
		"|",
		worst
	)
	if uphill:
		print("GROUND|", direction, "|", missing_ground, "|", completed)
		if not _supported():
			return false
	return (
		count > 0
		and missing_ground == 0
		and seen.size() == paths.size()
		and completed == paths.size()
	)
