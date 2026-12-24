extends RefCounted
## Presentation-only grading for selected crossings.
const Surface = preload("res://scripts/world/road_surface.gd")
const LEVEL := 8.0
const BLEND_END := 24.0
var level_radius := LEVEL
var blend_radius := BLEND_END
var junction: Vector2i
var centre: Vector3
var matched := false
var pad_diagonals: Dictionary[int,bool] = {}
var fork: MapData.Town.Fork
var _mouths := {}
var _active := {}
var _registered := {}
var _opened: Dictionary[Vector2i, int] = {}


static func select(seed_value: int, flags: Dictionary) -> RefCounted:
	if not flags.has("street-grades") or flags.has("northpoint-plaza"):
		return null
	var paired_probe := seed_value == 123 and flags.has("probe-paired-grade")
	if flags.has("terminal-pair") and not paired_probe:
		return null
	# Pair graph IDs with a location so a changed layout cannot select an unrelated street.
	match seed_value:
		777:
			# The acute arms meet the street strips 26.2 m from the centre.
			var fork := new(Vector2i(3, 24), MapData.BRAMBLE_FORK)
			fork.level_radius = 27.
			fork.blend_radius = 53.
			return fork
		123:
			return new(Vector2i(7, 30), Vector3(-1710.124, 14.934, 31.539))
		42:
			return new(Vector2i(3, 23), Vector3(-1741.609, 16.046, 1530.136))
		7:
			return new(Vector2i(6, 17), Vector3(1955.498, 19.01112, 286.7427))
	return null


func _init(key := Vector2i.ZERO, expected := Vector3.ZERO) -> void:
	junction = key
	centre = expected


func street_plan(town: MapData.Town, source: StreetPlan) -> StreetPlan:
	if not source or town.id != junction.x:
		return source
	if junction.y >= source.nodes.size() or source.nodes[junction.y].distance_to(centre) > .1:
		return source
	matched = true
	fork = town.street_fork
	var plan := StreetPlan.new()
	plan.node_zone = source.node_zone
	plan.nodes = source.nodes
	plan.edges = source.edges.duplicate()
	for i in plan.edges.size():
		var edge := plan.edges[i]
		var lower := -1
		if fork:
			for end_id: int in [edge.a, edge.b]:
				if end_id in fork.approaches:
					lower = end_id
		if junction.y not in [edge.a, edge.b] and lower < 0:
			continue
		var line: PackedVector3Array = edge.pts.duplicate()
		var end := line[0] if edge.a == junction.y else line[-1]
		if lower >= 0 and junction.y not in [edge.a, edge.b]:
			end = source.nodes[lower]
		for k in range(1, line.size() - 1):
			var distance := Vector2(line[k].x - end.x, line[k].z - end.z).length()
			# Climbing arms need to recover their height sooner to clear pinned yards.
			var start := level_radius * .75 if line[k].y > end.y else level_radius
			if lower >= 0 and junction.y not in [edge.a, edge.b]:
				line[k].y = lerpf(
					end.y, line[k].y, smoothstep(fork.GRADE_BLEND, fork.GRADE_BLEND * 2., distance)
				)
			else:
				line[k].y = lerpf(end.y, line[k].y, smoothstep(start, blend_radius, distance))
		if lower >= 0 and junction.y in [edge.a, edge.b]:
			# Ease the grade at the lower end of the same hill as well.
			for k in range(1, line.size() - 1):
				var run := line[k].distance_to(source.nodes[lower])
				line[k].y = lerpf(source.nodes[lower].y, line[k].y, smoothstep(0., 10., run))
		plan.edges[i] = edge.duplicate()
		plan.edges[i].pts = line
		plan.edges[i].graded_verge = true
		if fork and i == fork.feed_edge:
			# Room for the inside rear wheels as freight turns off the cross street.
			plan.edges[i].fork_width = -fork.FREIGHT_SHOULDER
			plan.edges[i].fork_end = false
		if junction == Vector2i(6, 17):
			# Signed widths follow the direction of each street away from the fork.
			# The unopened arm needs room for the rear of an arriving flatbed.
			var widths := {9: 5.8, 11: -1.3, 23: 4.5}
			if widths.has(i):
				plan.edges[i].fork_width = widths[i]
				plan.edges[i].fork_end = edge.b == junction.y
	return plan


func is_fork(key: Vector2i) -> bool:
	return fork != null and key.x == junction.x and (key == junction or key.y in fork.neighbours)


func capture(key: Vector2i, mouths: RefCounted) -> void:
	_mouths[key] = mouths


## StreetView calls this only when development changes. Keep the original
## strip ends so lot frontage and the road on either side do not move.
func refresh(key: Vector2i, entry: Array, stages: PackedInt32Array) -> void:
	if not _mouths.has(key):
		return
	var active := MapData.Town.Fork.open_arms(entry[1], stages)
	entry[0].set_instance_shader_parameter("hidden_arms", 0)
	var profile := PackedInt32Array()
	for index: int in entry[1]:
		profile.append(
			(
				stages[index]
				if stages[index] < 0
				else int(stages[index] == TownStreetSurface.Stage.PAVED)
			)
		)
	if _active.get(key) == profile or active.is_empty():
		return
	_active[key] = profile
	var mouths: RefCounted = _mouths[key]
	var node: MeshInstance3D = entry[0]
	var points := PackedVector3Array()
	var directions := PackedVector3Array()
	var styles: Array[int] = []
	var widths := PackedFloat32Array()
	for i in active:
		points.append(mouths.points[i])
		directions.append(mouths.tangents[i])
		var paved := stages[entry[1][i]] == TownStreetSurface.Stage.PAVED
		styles.append(mouths.styles[i] if paved else RoadMesh.Style.DASHED)
		widths.append(mouths.shoulder_widths[i])
	var mb := MeshBuilder.new()
	var pair := Vector2i(-1, -1)
	if key.y in fork.approaches:
		pair = fork.freight_corner(entry[1], active, directions, stages)
	if active.size() == 1:
		RoadMesh.strip(
			mb,
			PackedVector3Array([points[0], mouths.centre]),
			RoadMesh.ASPHALT_COLOR,
			RoadMesh.Style.NONE,
			func(_s: float) -> float: return 0.
		)
	else:
		RoadMesh.junction(
			mb,
			mouths.centre,
			points,
			directions,
			styles,
			RoadMesh.ASPHALT_COLOR,
			-1,
			null,
			RoadMesh.SKIRT,
			true,
			false,
			true,
			pair,
			widths,
			true
		)
	node.mesh = mb.commit(node.mesh.surface_get_material(0))
	_registered.erase(node.get_instance_id())


func prepare(
	streets: Dictionary,
	joins: Dictionary,
	terrain: Terrain,
	caps: Dictionary[int,float],
	surface: Surface
) -> Rect2i:
	if not matched or not joins.has(junction):
		return Rect2i()
	var entry: Array = joins[junction]
	var crossing: MeshInstance3D = entry[0]
	if not crossing.visible:
		return Rect2i()
	var added := _register(crossing, surface)
	for index: int in entry[1]:
		var node: Node3D = streets.get(Vector2i(junction.x, index))
		if node and node.visible:
			added = _register(node.get_node("Road"), surface) or added
	# The connecting street ends on a second junction. Keep fitting the
	# trailer while the cab crosses that seam onto the next street.
	if fork:
		for key: Vector2i in _mouths:
			if not joins.has(key) or not joins[key][0].visible:
				continue
			var edge_set: Array = joins[key]
			added = _register(edge_set[0], surface) or added
			for idx: int in edge_set[1]:
				var arm: Node3D = streets.get(Vector2i(key.x, idx))
				if arm and arm.visible:
					added = _register(arm.get_node("Road"), surface) or added
		return (
			surface.cut_ground(terrain, caps, centre, maxf(blend_radius, fork.reach))
			if added
			else Rect2i()
		)
	return surface.cut_ground(terrain, caps, centre, blend_radius) if added else Rect2i()


## Streets only open. Gravel and paving change the shader on the same mesh.
func _register(road: MeshInstance3D, surface: Surface) -> bool:
	var id := road.get_instance_id()
	if _registered.has(id) or not road.mesh or not road.mesh.get_surface_count():
		return false
	var vertices: PackedVector3Array = road.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	if fork:
		surface.replace(id, vertices)
	else:
		surface.add(vertices)
	_registered[id] = true
	return true


## Lamp placement needs future roads too. Never give that surface to moving cars.
func lamp_exclusion(town: int, streets: Dictionary, joins: Dictionary) -> Surface:
	if town != junction.x or not matched or not joins.has(junction):
		return null
	var result := Surface.new()
	var entry: Array = joins[junction]
	var crossing: MeshInstance3D = entry[0]
	result.add(crossing.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	for index: int in entry[1]:
		var node: Node3D = streets.get(Vector2i(town, index))
		if node:
			var road: MeshInstance3D = node.get_node("Road")
			if road.mesh and road.mesh.get_surface_count():
				result.add(road.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	return result


## A pilot junction can straddle two different grades. Use only its visible
## mesh and open arms here. The tyre index also contains future streets.
func open_crossings(
	town: MapData.Town,
	streets: Dictionary,
	joins: Dictionary,
	terrain: Terrain,
	caps: Dictionary[int, float],
	support: Surface = null
) -> Rect2i:
	var area := Rect2i()
	for key: Vector2i in joins:
		if key.x != town.id:
			continue
		var entry: Array = joins[key]
		if entry[1].size() < 3 or not entry[0].visible:
			continue
		var arms: Array[MeshInstance3D] = [entry[0]]
		for edge: int in entry[1]:
			var node: Node3D = streets.get(Vector2i(town.id, edge))
			if node and node.visible:
				arms.append(node.get_node("Road"))
		if arms.size() <= _opened.get(key, 0):
			continue
		_opened[key] = arms.size()
		var surface := Surface.new()
		for road in arms:
			if support:
				_register(road, support)
			if road.mesh and road.mesh.get_surface_count():
				surface.add(road.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
		var cut := surface.cut_ground(terrain, caps, town.street_plan.nodes[key.y], 12.)
		if cut.has_area():
			if town.trial_ticket_curve:
				clear_pads(terrain, caps, cut)
			area = area.merge(cut) if area.has_area() else cut
	return area


## A pinned yard can lift the middle of a terrain cell through the kerb.
## Use the lower diagonal only beside a graded street. Leave all vertices intact.
func clear_pads(terrain: Terrain, caps: Dictionary[int,float], cut: Rect2i) -> void:
	if terrain.pinned.is_empty():
		return
	var stride := terrain.n + 1
	for j in range(maxi(0, cut.position.y - 1), mini(terrain.n, cut.end.y)):
		for i in range(maxi(0, cut.position.x - 1), mini(terrain.n, cut.end.x)):
			var k := j * stride + i
			var a := k + (i + j) % 2
			var b := 2 * k + stride + 1 - a
			if not ((terrain.pinned[a] and caps.has(b)) or (terrain.pinned[b] and caps.has(a))):
				continue
			var c := 2 * k + 1 - a
			var d := 2 * k + stride + 1 - c
			var h := terrain.h_grid
			if caps.get(a, h[a]) + caps.get(b, h[b]) > caps.get(c, h[c]) + caps.get(d, h[d]):
				pad_diagonals[k] = true
