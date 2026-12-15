extends SceneTree
## Sample departing tyre vertices against actual road triangles near grade flags.
## Only probe visible roads. A missing sample can also mean a different surface.
const Patches = preload("res://tools/tyre_samples.gd")
const Surface = preload("res://scripts/world/road_surface.gd")
var main: Node
var frame := 0
var surface := Surface.new()
var focus: Vector3
var seen := {}
var patches := {}
var missing := 0
var count := 0
var worst := 0.0
var label := ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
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
			push_error("Expected one default outbound grade site for " + key)
			quit(1)
			return true
		_index_roads()
		if "--controlled" in OS.get_cmdline_user_args():
			_controlled()
			return true
	if frame < 5:
		return false
	for car: Vehicle in main.sim.moving_vehicles:
		if not car.is_leaving_terminal() or car.position.distance_squared_to(focus) > 1600:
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
		print("GRADE_EXIT|", label, "|", seen.size(), "|", count, "|", missing, "|", worst)
		quit(int(count == 0))
		return true
	return false


func _select(key: String) -> bool:
	for line in FileAccess.get_file_as_string("res://tests/fixtures/road_layouts.txt").split("\n"):
		var parts := line.split("|")
		if (
			parts.size() != 7
			or parts[0] != "grade"
			or parts[1] != key
			or parts[3] != "default"
			or parts[4] != "out"
		):
			continue
		if not label.is_empty():
			return false
		label = key + "|" + parts[2] + "|" + parts[5]
		var pos := parts[5].split_floats(",")
		focus = Vector3(pos[0], pos[1], pos[2])
	return not label.is_empty()


func _index_roads() -> void:
	for node in main.builder.root.get_children():
		if not node.visible:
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
			surface.add(road.global_transform * road.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])


func _sample(car: Vehicle, body: MeshInstance3D, model: String) -> void:
	if not patches.has(body.mesh):
		patches[body.mesh] = Patches.patches(body.mesh)
	for p: Vector3 in patches[body.mesh]:
		var world := body.global_transform * p
		if world.distance_squared_to(focus) > 49.0:
			continue
		seen[car.get_instance_id()] = true
		var height := surface.height(world)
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
	for path in exits:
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
				break
			car.advance_service(4.0 / 30)
		car.free()
	print(
		"CONTROL_EXIT|",
		label,
		"|",
		exits.size(),
		"|",
		seen.size(),
		"|",
		count,
		"|",
		missing,
		"|",
		worst
	)
	quit(int(count == 0 or seen.size() != exits.size()))
