extends RefCounted
## Presentation-only trial at a four-way crossing and a long five-arm junction.
const Surface = preload("res://scripts/world/road_surface.gd")
const LEVEL := 8.0
const BLEND_END := 24.0
const CLEARANCE := .16
var junction: Vector2i
var centre: Vector3
var matched := false
var _registered := {}
var _opened: Dictionary[Vector2i, int] = {}


static func select(seed_value: int, flags: Dictionary) -> RefCounted:
	if (
		not flags.has("street-grades")
		or flags.has("terminal-pair")
		or flags.has("northpoint-plaza")
	):
		return null
	# Pair graph IDs with a location so a changed layout cannot select an unrelated street.
	match seed_value:
		123:
			return new(Vector2i(7, 30), Vector3(-1710.124, 14.934, 31.539))
		42:
			return new(Vector2i(3, 23), Vector3(-1741.609, 16.046, 1530.136))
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
	var plan := StreetPlan.new()
	plan.node_zone = source.node_zone
	plan.nodes = source.nodes
	plan.edges = source.edges.duplicate()
	for i in plan.edges.size():
		var edge := plan.edges[i]
		if junction.y not in [edge.a, edge.b]:
			continue
		var line: PackedVector3Array = edge.pts.duplicate()
		var end := line[0] if edge.a == junction.y else line[-1]
		for k in range(1, line.size() - 1):
			var distance := Vector2(line[k].x - end.x, line[k].z - end.z).length()
			# Climbing arms need to recover their height sooner to clear pinned yards.
			var start := LEVEL * .75 if line[k].y > end.y else LEVEL
			line[k].y = lerpf(end.y, line[k].y, smoothstep(start, BLEND_END, distance))
		plan.edges[i] = edge.duplicate()
		plan.edges[i].pts = line
		plan.edges[i].graded_verge = true
	return plan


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
	return _cut(terrain, caps, surface, centre, BLEND_END) if added else Rect2i()


## Streets only open. Gravel and paving change the shader on the same mesh.
func _register(road: MeshInstance3D, surface: Surface) -> bool:
	var id := road.get_instance_id()
	if _registered.has(id) or not road.mesh or not road.mesh.get_surface_count():
		return false
	surface.add(road.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	_registered[id] = true
	return true


## A terrain vertex just outside a kerb can lift a whole triangle through the walk.
## Sample adjacent half cells but keep pads and the simulation grid intact.
static func _cut(
	terrain: Terrain, caps: Dictionary[int,float], surface: Surface, position: Vector3, reach: float
) -> Rect2i:
	var changed := Rect2i()
	var mid := Vector2i(
		((Vector2(position.x, position.z) + Vector2.ONE * terrain.half_size) / Terrain.CELL).round()
	)
	var radius := ceili(reach / Terrain.CELL) + 2
	for j in range(maxi(0, mid.y - radius), mini(terrain.n, mid.y + radius) + 1):
		for i in range(maxi(0, mid.x - radius), mini(terrain.n, mid.x + radius) + 1):
			var index := j * (terrain.n + 1) + i
			if not terrain.pinned.is_empty() and terrain.pinned[index]:
				continue
			var p := Vector3(
				i * Terrain.CELL - terrain.half_size, 0, j * Terrain.CELL - terrain.half_size
			)
			var height := _kerb_height(surface, p)
			var ceiling := height - CLEARANCE
			if is_finite(height) and ceiling < caps.get(index, terrain.h_grid[index]):
				caps[index] = ceiling
				var cell := Rect2i(i, j, 1, 1)
				changed = changed.merge(cell) if changed.has_area() else cell
	return changed


static func _kerb_height(surface: Surface, p: Vector3) -> float:
	var lowest := INF
	for x in [-1, 0, 1]:
		for z in [-1, 0, 1]:
			var h := surface.height(p + Vector3(x, 0, z) * Terrain.CELL * .5)
			if is_finite(h):
				lowest = minf(lowest, h)
	return lowest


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
	caps: Dictionary[int, float]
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
			if road.mesh and road.mesh.get_surface_count():
				surface.add(road.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
		var cut := _cut(terrain, caps, surface, town.street_plan.nodes[key.y], 12.)
		if cut.has_area():
			area = area.merge(cut) if area.has_area() else cut
	return area
