extends SceneTree
## Sample moving tyres near outbound grade or inbound terrain flags.
## Only probe visible roads. A missing sample can also mean a different surface.
const Patches = preload("res://tools/tyre_samples.gd")
const Surface = preload("res://scripts/world/road_surface.gd")
const RADIUS := 7.0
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
			if buried_site.is_empty() or "--controlled" in args or "--terminal-pair" in args:
				push_error("Inbound terrain checks require a default live site")
				quit(1)
				return
	var scene := (
		"res://scenes/main_map.tscn" if "--opening" in args else "res://scenes/sandbox.tscn"
	)
	main = load(scene).instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	frame += 1
	if frame == 5:
		Engine.time_scale = 4.0
		var key := (
			"opening" if "--opening" in OS.get_cmdline_user_args() else str(main.map.map_seed)
		)
		if not _select(key):
			push_error("Expected one matching default road site for " + key)
			quit(1)
			return true
		_index_roads()
		if "--controlled" in OS.get_cmdline_user_args():
			_controlled()
			return true
	if frame < 5:
		return false
	for car: Vehicle in main.sim.moving_vehicles:
		var moving := car.is_leaving_terminal() if buried_site.is_empty() else car.entering_lot
		if not moving or car.position.distance_squared_to(focus) > 1600:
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
		_report("live-out" if buried_site.is_empty() else "live-in")
		var tag := "GRADE_EXIT|" if buried_site.is_empty() else "BURIED_IN|"
		print(tag, label, "|", seen.size(), "|", count, "|", missing, "|", worst)
		quit(int(count == 0 or missing_ground > 0))
		return true
	return false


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


## The road trial cuts the rendered ground without changing the simulation height grid.
## Read the actual indexed triangles near the sample, including tile boundaries.
static func index_ground(surface: Surface, tile: MeshInstance3D, at: Vector3) -> void:
	var box := tile.global_transform * tile.mesh.get_aabb()
	if (
		absf(at.x - box.get_center().x) > box.size.x * .5 + RADIUS
		or absf(at.z - box.get_center().z) > box.size.z * .5 + RADIUS
	):
		return
	var points := PackedVector3Array()
	var faces := tile.global_transform * tile.mesh.get_faces()
	for i in range(0, faces.size(), 3):
		var lo := faces[i].min(faces[i + 1]).min(faces[i + 2])
		var hi := faces[i].max(faces[i + 1]).max(faces[i + 2])
		if (
			at.x + RADIUS < lo.x
			or at.x - RADIUS > hi.x
			or at.z + RADIUS < lo.z
			or at.z - RADIUS > hi.z
		):
			continue
		points.append_array(faces.slice(i, i + 3))
	surface.add(points)


func _index_roads() -> void:
	for node in main.builder.root.get_children():
		if not node is Node3D or not node.visible:
			continue
		if node is MeshInstance3D and node.name.begins_with("Terrain_") and node.mesh:
			index_ground(visible_ground, node, focus)
			continue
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
		if world.distance_squared_to(focus) > RADIUS * RADIUS:
			continue
		seen[car.get_instance_id()] = true
		var ground := visible_ground.height(world)
		if not is_finite(ground):
			missing_ground += 1
		var height := layers.sample(world, ground)
		if not is_finite(height):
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
		var car := VehicleFactory.from_parts(false, "sedan_compact", 0)
		root.add_child(car)
		car.position = path[0]
		var forward := path[1] - path[0]
		car.rotation.y = atan2(forward.x, forward.z)
		car.drive(path)
		for tick in 4000:
			frame = tick
			_sample(car, car.get_child(0), car.model)
			if car.path.is_empty():
				completed += 1
				break
			car.advance_service(4.0 / 30)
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
	return (
		count > 0
		and missing_ground == 0
		and seen.size() == paths.size()
		and completed == paths.size()
	)
