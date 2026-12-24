extends SceneTree
## Diagnostic only. Run with godot --headless --path . --script tools/road_audit.gd
## Add -- --surfaces for opening road geometry, service alignment and first
## flagged centre per category and route. Samples are at most one metre apart.
## Report candidates on both default and pilot routes. These are not observed contacts.
## REVERSE is the first turn exceeding 120 degrees. PATH records the first
## same-grade interior self-crossing of a rounded rigid route, or INF if clear.

const Turns = preload("res://tools/road_turn_audit.gd")
const SurfaceAudit = preload("res://tools/road_audit_surface.gd")
const Plan = preload("res://scripts/map/terminal_junction.gd")
const Admissions = preload("res://scripts/sim/plaza_admissions.gd")
const Drives = preload("res://scripts/sim/terminal_drives.gd")
const WALK = RoadMesh.Style.CORE_WALK
const ZONES = [WALK, WALK, RoadMesh.Style.DASHED, WALK]


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	if "--turns" in OS.get_cmdline_user_args():
		print("TURN AUDIT")
	for key: String in ["123", "7", "42", "32395", "4242", "777", "opening"]:
		var generator := MapGenerator.new()
		var data := _region(key, generator)
		await TownOpening.prepare_without_scenery(data, generator.terrain)
		if data.dock_towns().is_empty():
			push_error("No docks for " + key)
			quit(1)
			return
		var surfaces := "--surfaces" in OS.get_cmdline_user_args()
		var service := surfaces or "--service" in OS.get_cmdline_user_args()
		var baseline := SurfaceAudit.new(data, generator.terrain) if surfaces else null
		audit(data, key, service, baseline)
		if service and not await _verify_service(data, key, generator):
			quit(1)
			return
		await process_frame
	print("AUDIT COMPLETE")
	quit()


func audit(data: MapData, key: String, service: bool, baseline: SurfaceAudit) -> void:
	var builder := WorldBuilder.new(data, null)
	var docks := data.dock_towns()
	for town: MapData.Town in data.towns:
		if town.road_main_a.is_empty():
			continue
		var name := "%s|%s" % [key, town.name]
		print("SQUARE|", name, "|", town.road_main_a[-1])
		var plan := StreetJunctionPlan.for_town(town)
		if plan == null:
			print("NO_PLAN|", name)
		else:
			var mesh := MeshBuilder.new()
			var trims := builder._junctions(
				mesh, plan, town.road_main_a, RoadMesh.Style.DASHED_EDGES, ZONES
			)
			for mode: String in ["source", "joined"]:
				var streets := town.street_plan if mode == "source" else plan
				for i in disconnected(streets, town.road_main_a[-1]):
					push_error(
						(
							"Disconnected %s %s edge %d at %s"
							% [name, mode, i, streets.edges[i].pts[0]]
						)
					)
			topology(name, town, plan, trims)
			if town in docks:
				_store_access(town, plan, name)
		if town in docks:
			paths(name + "|default", town, null, baseline)
			var original := town.plaza
			var pilot := Plan.new()
			pilot.build_for_town(town)
			town.plaza = pilot
			paths(name + "|pilot", town)
			if not service:
				town.plaza = original


## Use the opening schedules to align the pilot readers. Only change the
## diagnostic region, and rebuild each route independently of the live arrays.
func _verify_service(data: MapData, key: String, generator: MapGenerator) -> bool:
	var sim := Simulation.new(VehicleFactory.create, false, false)
	root.add_child(sim)
	var scenario := Scenario.load_file("res://maps/opening.json") if key == "opening" else null
	await sim.setup(data, generator.terrain, scenario)
	# Opening a closed terminal can realign the readers and change the apron.
	for town in data.dock_towns():
		if not sim.terminals.has(town.id):
			sim.open_terminal(town)
	var surface: SurfaceAudit
	if "--surfaces" in OS.get_cmdline_user_args():
		surface = SurfaceAudit.new(data, generator.terrain)
	var valid := true
	for town in data.dock_towns():
		var term: Terminal = sim.terminals.get(town.id)
		var label := "%s|%s|service" % [key, town.name]
		if not term or not town.plaza:
			push_error("Missing service terminal " + label)
			valid = false
			continue
		print("READERS|", label, "|", town.plaza.gates)
		if not paths(label, town, term, surface):
			valid = false
	sim.free()
	return valid


func topology(label: String, town: MapData.Town, plan: StreetPlan, trims: Dictionary) -> void:
	var seen := {}
	var nodes := {}
	for i in plan.edges.size():
		var e := plan.edges[i]
		var pts: PackedVector3Array = e.pts
		if pts != town.street_plan.edges[i].pts:
			print("REMAP|", label, "|", i, "|", town.street_plan.edges[i].pts[0], "|", pts.size())
		if pts.is_empty():
			continue
		if pts.size() < 2:
			print("EMPTY_EDGE|", label, "|", i)
			continue
		var start: float = trims.get("%d_0" % i, RoadMesh.HALF)
		var end: float = trims.get("%d_1" % i, RoadMesh.HALF)
		if RoadGeometry.length_of(pts) <= start + end:
			print("SHORT|", label, "|", i, "|", pts[0])
		if e.b >= 0:
			var pair := Vector2i(mini(e.a, e.b), maxi(e.a, e.b))
			if seen.has(pair):
				print("DUP|", label, "|", i, "|", pts[0])
			seen[pair] = true
		for side in 2:
			var n: int = e.a if side == 0 else e.b
			if n < 0:
				continue  # contour cul-de-sac
			var point := pts[0 if side == 0 else -1]
			var incident: Array = nodes.get_or_add(n, [])
			if incident.size() > 0 and point.distance_to(incident[0]) > 0.05:
				print("GAP|", label, "|", i, "|", point, "|", incident[0])
			incident.append(point)
		for j in range(1, pts.size()):
			var d := pts[j] - pts[j - 1]
			if absf(d.y) > MapGenerator.ROAD_GRADE_STEEP * Vector2(d.x, d.z).length() + 0.001:
				print("GRADE|", label, "|", i, "|", pts[j])
				break
	for n: int in nodes:
		print("NODE|", label, "|", n, "|", nodes[n][0], "|", nodes[n].size())


func paths(
	label: String, town: MapData.Town, live: Terminal = null, surface: SurfaceAudit = null
) -> bool:
	var arrivals: Array[PackedVector3Array] = []
	var exits: Array[PackedVector3Array] = []
	Drives.new().rebuild(town, arrivals, exits)
	if (
		live
		and (
			arrivals.is_empty()
			or exits.is_empty()
			or arrivals != live.admissions.paths
			or exits != live._outbound
		)
	):
		push_error("Service route mismatch " + label)
		return false
	var valid := true
	var car := Vehicle.new()
	for direction: String in ["in", "out"]:
		var routes := arrivals if direction == "in" else exits
		for index in routes.size():
			var route: PackedVector3Array = routes[index]
			if route.size() < 2:
				valid = false
				print("EMPTY|", label, "|", direction, "|", index)
				continue
			var path := driven_path(car, route)
			if surface:
				surface.report("%s|%s|%d" % [label, direction, index], path)
			if "--turns" in OS.get_cmdline_user_args():
				for apex in Turns.reversals(path):
					print("TURN|", label, "|", direction, "|", index, "|", path[apex])
			var crossing := first_crossing(path)
			for i in range(1, route.size() - 1):
				var a := route[i] - route[i - 1]
				var b := route[i + 1] - route[i]
				if a.normalized().dot(b.normalized()) < -0.5:
					print("REVERSE|", label, "|", direction, "|", index, "|", route[i])
					break
			print("PATH|", label, "|", direction, "|", index, "|", crossing, "|", route[-1])
	car.free()
	return valid


## Reuse the route the vehicle will drive, including its first segment.
static func driven_path(car: Vehicle, route: PackedVector3Array) -> PackedVector3Array:
	car.position = route[0]
	car.drive(route)
	var path := PackedVector3Array([car.position])
	for point in car.path:
		if point.distance_to(path[-1]) > 0.001:
			path.append(point)
	return path


func first_crossing(path: PackedVector3Array) -> Vector3:
	for i in range(1, path.size()):
		var a := Vector2(path[i - 1].x, path[i - 1].z)
		var b := Vector2(path[i].x, path[i].z)
		for j in range(i + 2, path.size()):
			var c := Vector2(path[j - 1].x, path[j - 1].z)
			var d := Vector2(path[j].x, path[j].z)
			var hit = Geometry2D.segment_intersects_segment(a, b, c, d)
			if hit == null:
				continue
			if (
				minf(
					minf(a.distance_to(hit), b.distance_to(hit)),
					minf(c.distance_to(hit), d.distance_to(hit))
				)
				<= 0.01
			):
				continue
			var p := path[i - 1].lerp(path[i], a.distance_to(hit) / a.distance_to(b))
			var q := path[j - 1].lerp(path[j], c.distance_to(hit) / c.distance_to(d))
			if absf(p.y - q.y) < 1.0:
				return p
	return Vector3.INF


func _region(label: String, generator: MapGenerator) -> MapData:
	if label.is_valid_int():
		seed(int(label))
		return generator.generate(int(label))
	var plan := Scenario.load_file("res://maps/opening.json").region_plan()
	generator.route_cache_path = "res://maps/routes/main_story-opening.json"
	generator.town_lots_cache_path = "user://road-audit-opening.bin"
	return generator.generate_from(MapLayout.load_file(MapLayout.MAIN_STORY), plan)


## Check reserved stores too, without opening their streets or changing service.
## BigBoxes.drive ends with the road turn, aisle entrance and parking point.
func _store_access(town: MapData.Town, plan: StreetPlan, label: String) -> void:
	var rig := VehicleFactory.from_parts(true, "tractor_longnose", 0, "trailer_container", 0)
	var routes := Admissions.new()
	routes.street_count = 0
	for lot in town.growth_lots:
		if lot.kind != MapData.TownLot.Kind.BIG_BOX:
			continue
		var drive := lot.store_drive
		var site := "%s|%s|%d" % [label, lot.model, lot.street]
		if lot.street < 0 or lot.street >= plan.edges.size() or drive.size() < 3:
			push_error("Missing store access " + site)
			continue
		var street: PackedVector3Array = plan.edges[lot.street].pts
		var turn := drive[-3]
		var offset := INF
		for i in street.size() - 1:
			var nearest := Geometry3D.get_closest_point_to_segment(turn, street[i], street[i + 1])
			offset = minf(offset, turn.distance_to(nearest))
		if offset > RoadMesh.ASPHALT_HALF:
			push_error("Store turn outside its street " + site)
		for spot in TownGround.street_lamp_spots(street, town.road_main_a[-1]):
			if _blocks_aisle(spot[0], drive):
				push_error("Lamp inside store aisle " + site)
		routes.paths = Drives.new().arrivals_for_drive(town, drive)
		if routes.paths.is_empty():
			push_error("No store readers " + site)
		for reader in routes.paths.size():
			var fitted := routes.arrival_path(reader, rig)
			if fitted.size() >= routes.paths[reader].size() or fitted.size() < 3:
				push_error("No trailer space %s reader %d" % [site, reader])
		print("DRIVEWAY|", site)
	rig.free()


func _blocks_aisle(post: Vector3, drive: PackedVector3Array) -> bool:
	var p := Vector2(post.x, post.z)
	for i in [-3, -2]:
		var a := Vector2(drive[i].x, drive[i].z)
		var b := Vector2(drive[i + 1].x, drive[i + 1].z)
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)) < BigBoxes.LANE * 0.5:
			return true
	return false


## Skip removed joins. The -1 ends of contour streets are separate cul-de-sacs.
static func disconnected(plan: StreetPlan, square: Vector3) -> Array[int]:
	var adjacent := {}
	var pending: Array[int] = []
	for i in plan.nodes.size():
		if plan.nodes[i].is_equal_approx(square):
			pending.append(i)
			break
	for edge in plan.edges:
		if edge.pts.size() >= 2 and edge.b >= 0:
			adjacent.get_or_add(edge.a, []).append(edge.b)
			adjacent.get_or_add(edge.b, []).append(edge.a)
	var seen := {}
	while not pending.is_empty():
		var node: int = pending.pop_back()
		if seen.has(node):
			continue
		seen[node] = true
		for neighbor: int in adjacent.get(node, []):
			pending.append(neighbor)
	var missing: Array[int] = []
	for i in plan.edges.size():
		var edge := plan.edges[i]
		if edge.pts.size() >= 2 and not seen.has(edge.a):
			missing.append(i)
	return missing
