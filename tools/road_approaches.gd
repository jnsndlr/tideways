extends SceneTree
## Drive the default inbound terrain cases from spawn to the reader, even at
## quiet terminals. These controlled vehicles never join company traffic.
const Grade = preload("res://tools/road_grade_probe.gd")
const Tyres = preload("res://tools/tyre_samples.gd")
const Drives = preload("res://scripts/sim/terminal_drives.gd")
const Surface = preload("res://scripts/world/road_surface.gd")
const MAX_GAP := .20
var game: WorldSession
var frame := 0
var layout: String
var layers := Grade.Layers.new()
var ground := Surface.new()
var tiles: Array[MeshInstance3D] = []
var patches := {}
var drives := 0
var events := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var opening := "--opening" in args
	var scene := "res://scenes/main_map.tscn" if opening else "res://scenes/sandbox.tscn"
	game = load(scene).instantiate()
	root.add_child(game)


func _process(_delta: float) -> bool:
	frame += 1
	if frame < 5:
		return false
	layout = "opening" if "--opening" in OS.get_cmdline_user_args() else str(game.map.map_seed)
	Engine.time_scale = 4.
	for node in game.builder.root.get_children():
		if not node is Node3D or not node.visible:
			continue
		if node is MeshInstance3D and node.name.begins_with("Terrain_") and node.mesh:
			tiles.append(node)
		else:
			Grade.add_road(layers, node, false)
	for line in FileAccess.get_file_as_string("res://tests/fixtures/road_layouts.txt").split("\n"):
		if not line.begins_with("buried|" + layout + "|") or not "|default|in|" in line:
			continue
		if not _probe(line):
			push_error("Missing or incomplete approach " + line)
			quit(1)
			return true
	print("APPROACHES|", layout, "|", game.map.map_seed, "|", drives, "|", events)
	if drives > 0:
		print("TEST PASSED")
	quit(int(drives == 0))
	return true


func _probe(line: String) -> bool:
	for town: MapData.Town in game.map.towns:
		if town.name != line.get_slice("|", 2):
			continue
		var arrivals: Array[PackedVector3Array] = []
		var exits: Array[PackedVector3Array] = []
		Drives.new().rebuild(town, arrivals, exits)
		var indices := line.get_slice("|", 6)
		var paths := preload("res://tools/opening_grade_probe.gd").flagged_paths(arrivals, indices)
		for i in paths.size():
			var route := paths[i]
			var label := "%s|%s|%s" % [layout, town.name, indices.get_slice(",", i)]
			_index_ground(route)
			for rig in [false, true]:
				var car := (
					VehicleFactory.from_parts(true, "tractor_aero", 0, "trailer_van", 0)
					if rig
					else VehicleFactory.from_parts(false, "sedan_compact", 0)
				)
				root.add_child(car)
				var complete := _drive(car, route, label)
				car.free()
				if not complete:
					return false
				drives += 1
		return not paths.is_empty()
	return false


## Read rendered triangles, including tile seams. Load each tile at most once.
func _index_ground(route: PackedVector3Array) -> void:
	var bounds := AABB(route[0], Vector3.ZERO)
	for point in route:
		bounds = bounds.expand(point)
	for i in range(tiles.size() - 1, -1, -1):
		var tile := tiles[i]
		if bounds.grow(40.).intersects(tile.global_transform * tile.get_aabb()):
			ground.add(tile.global_transform * tile.mesh.get_faces())
			tiles.remove_at(i)


func _drive(car: Vehicle, route: PackedVector3Array, label: String) -> bool:
	car.position = route[0]
	var forward := route[1] - route[0]
	car.rotation.y = atan2(forward.x, forward.z)
	car.straighten()
	car.drive(route)
	var bodies := {car.model: car.get_child(0)}
	if car.trailer:
		bodies[car.trailer_model] = car.trailer.get_child(0)
	var counts := {}
	var faults := {}
	for tick in 4000:
		for model: String in bodies:
			var body: MeshInstance3D = bodies[model]
			if not patches.has(body.mesh):
				patches[body.mesh] = Tyres.patches(body.mesh)
			for point: Vector3 in patches[body.mesh]:
				var world := body.global_transform * point
				if not _sample(world, model, tick, faults):
					return false
				counts[model] = counts.get(model, 0) + 1
		if car.path.is_empty():
			for model: String in bodies:
				print("DRIVE|", label, "|", model, "|", tick, "|", counts.get(model, 0))
			for key: String in faults:
				print("TYRE|", label, "|", key, "|", faults[key])
				events += 1
			return tick > 0 and counts.size() == bodies.size()
		car.advance_service(4. / 30.)
	return false


func _sample(world: Vector3, model: String, tick: int, faults: Dictionary) -> bool:
	var terrain := ground.height(world)
	if not is_finite(terrain):
		push_error("No visible terrain at " + str(world))
		return false
	var road := layers.top.height(world)
	if not is_finite(road):
		_flag(faults, model, "missing", tick, world, 0.)
		return true
	var cover := terrain - road
	var spread := road + layers.underside.height(world)
	if cover > .05:
		_flag(faults, model, "buried", tick, world, cover)
	if spread > .05:
		_flag(faults, model, "layered", tick, world, spread)
	var error := world.y - road
	if absf(error) > MAX_GAP:
		_flag(faults, model, "high" if error > 0. else "low", tick, world, absf(error))
	return true


static func _flag(
	faults: Dictionary, model: String, kind: String, tick: int, world: Vector3, amount: float
) -> void:
	# Use the same cells as RoadSurface. The worst vertical miss is a
	# vehicle-pose metric per drive, distinct from faults in the road itself.
	var cell := (
		"-"
		if kind in ["high", "low"]
		else str(Vector2i(floori(world.x / Surface.CELL), floori(world.z / Surface.CELL)))
	)
	var key := "%s|%s|%s" % [model, kind, cell]
	var record: Array = faults.get_or_add(key, [tick, tick, 0, 0., tick, world.x, world.z])
	record[1] = tick
	record[2] += 1
	if amount > record[3]:
		record[3] = amount
		record[4] = tick
		record[5] = world.x
		record[6] = world.z
