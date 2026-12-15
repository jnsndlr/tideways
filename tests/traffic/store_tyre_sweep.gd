extends SceneTree
## Optional full-scene sweep of drawn cab and bogie tyres at the three raised stores.
const Surface = preload("res://scripts/world/road_surface.gd")
const Frontage = preload("res://scripts/world/store_frontage.gd")
const Drives = preload("res://scripts/sim/terminal_drives.gd")
var game: Node
var pavement := Surface.new()
var focus: Vector3
var cache := {}
var frame := 0
var count := 0
var missing := 0
var worst := 0.
var split := 0
var cases := 0
var failed := false


func _initialize() -> void:
	game = load(Scenes.SANDBOX).instantiate()
	root.add_child(game)


func _process(_dt: float) -> bool:
	frame += 1
	if frame < 5:
		return false
	if not game.builder.store_grades or not game.builder.grounding:
		push_error("Use --store-grades on seed 4242 or 32395")
		quit(1)
		return true
	for town: MapData.Town in game.map.towns:
		var occupied := 0
		for lot in town.growth_lots:
			if lot.store_drive.size() < 3 or not lot.completed:
				continue
			if Frontage.accepts(lot):
				focus = lot.store_drive[-3]
				count = 0
				split = 0
				missing = 0
				worst = 0
				pavement = Surface.new()
				index_meshes(lot)
				var arrivals: Array[PackedVector3Array] = []
				var exits: Array[PackedVector3Array] = []
				var streets := Drives.new().rebuild(town, arrivals, exits)
				var arm := streets / Layout.TICKET_LANES.size() + occupied
				for cab in VehicleSpec.TRACTORS:
					for tow in VehicleSpec.TRAILERS:
						for fps in [30, 60]:
							drive(cab, tow, exits[arm], fps)
				print(
					town.name,
					" tyre samples ",
					count,
					" uncovered ",
					missing,
					" worst gap ",
					worst,
					" articulated steps ",
					split
				)
				if missing != 0 or split == 0 or absf(worst) > .14:
					failed = true
			occupied += 1
	var expected := 160 if game.map.map_seed == 4242 else 80
	if failed or cases != expected:
		push_error("Raised store coverage failed, completed %d of %d drives" % [cases, expected])
		quit(1)
	else:
		print("TEST PASSED")
		quit()
	return true


func index_meshes(lot: MapData.TownLot) -> void:
	for node in game.builder.root.get_children():
		if not node is Node3D or not node.visible:
			continue
		if node.name.begins_with("Street_") or node.name.begins_with("Junction_"):
			for road in [node] if node is MeshInstance3D else node.get_children():
				if (
					road is MeshInstance3D
					and (road.name == "Road" or road.name == "Join" or road == node)
					and road.mesh
					and (road.global_transform * road.get_aabb()).grow(40.).has_point(focus)
				):
					var faces: PackedVector3Array = road.global_transform * road.mesh.get_faces()
					pavement.add(faces)
		if node.name.begins_with("BigBox_") and node.global_position.distance_to(lot.pos) < 8:
			var verts: PackedVector3Array = (
				node.global_transform * node.get_child(0).mesh.get_faces()
			)
			var level := lot.lot_y + Frontage.DECK
			var pad := PackedVector3Array()
			for i in range(0, verts.size(), 3):
				if (
					absf(verts[i].y - level) < .001
					and verts[i].y == verts[i + 1].y
					and verts[i].y == verts[i + 2].y
				):
					pad.append_array(verts.slice(i, i + 3))
			pavement.add(pad)


func drive(model: String, trailer: String, path: PackedVector3Array, fps: int) -> void:
	var car := VehicleFactory.from_parts(true, model, 0, trailer, 0)
	root.add_child(car)
	car.road_traffic = RoadTraffic.new()

	car.road_traffic.fit_wheels = game.builder.grounding.fit
	car.position = path[0]
	var fwd := path[1] - path[0]
	car.rotation.y = atan2(fwd.x, fwd.z)
	car.straighten()
	car.drive(path, car.finish_road_exit)
	var tow := car.trailer.get_child(0) as MeshInstance3D
	var cab_seen := false
	var tow_seen := false
	for tick in 4000:
		car.advance_service(4. / fps)
		if car.path.is_empty():
			break
		if car.position.distance_to(focus) > 60:
			continue
		var wheels := tow.get_node_or_null("Bogie") as MeshInstance3D
		if wheels:
			split += 1
		for part: MeshInstance3D in [wheels if wheels else tow, car.get_child(0)]:
			if not cache.has(part.mesh):
				# The split meshes share a vertex buffer. Only indexed triangles are drawn.
				var pts := PackedVector3Array()
				for v in part.mesh.get_faces():
					if v.y <= part.mesh.get_aabb().position.y + .02 and not pts.has(v):
						pts.append(v)
				cache[part.mesh] = pts
			for point: Vector3 in cache[part.mesh]:
				var world := part.global_transform * point
				if world.distance_to(focus) > 32:
					continue
				var h := pavement.height(world)
				if not is_finite(h):
					if missing == 0:
						print("Uncovered ", model, " ", trailer, " ", tick, " ", world)
					missing += 1
					continue
				if part == car.get_child(0):
					cab_seen = true
				else:
					tow_seen = true
				count += 1
				var gap := world.y - h
				if absf(gap) > absf(worst):
					worst = gap
	if cab_seen and tow_seen and car.path.is_empty():
		cases += 1
	car.free()
