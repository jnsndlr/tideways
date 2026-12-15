extends RefCounted
## Diagnostic only. Query visible opening road triangles in XZ, including staged
## streets. A route centre on a shoulder is a candidate, not proof of wheel contact.
const Ground = preload("res://scripts/world/vehicle_grounding.gd")
const Plaza = preload("res://scripts/world/northpoint_plaza.gd")
const CELL := 6.0
const COVER_TOLERANCE := 0.05
var cells := {}
var grounding: Ground
var _terrain: Terrain


func _init(data: MapData = null, terrain: Terrain = null, show_routes := false) -> void:
	_terrain = terrain
	if not data:
		return
	var builder := WorldBuilder.new(data, terrain)
	builder.root = Node3D.new()
	builder.grounding = Ground.new()
	builder.show_routes = show_routes
	if show_routes:
		grounding = builder.grounding
	builder._build_roads()
	for town in data.towns:
		builder.refresh_streets(town)
		if town.has_dock:
			_lot(town)
		if town.plaza:
			var mb := MeshBuilder.new()
			mb.xform = town.lot_xform()
			Plaza._pave(mb, town.plaza, town, Apron.new(self))
	for node in builder.root.get_children():
		if not node.visible:
			continue
		if node.name == "Roads" or node.name.begins_with("Junction_"):
			_index(node)
		elif node.name.begins_with("Street_"):
			_index(node.get_node("Road"))
	# The full build parents these at night-light assembly, after road construction.
	for glow in builder._lane_glows:
		glow.free()
	builder.root.free()


## Outbound routes start on the lot. Count both paved and graded areas
## as support, without treating the holding area as a public street.
func _lot(town: MapData.Town) -> void:
	var frame := town.lot_xform()
	var half_width := town.lot_half_width
	var a := frame * Vector3(-half_width, Layout.LOT_Y, Layout.LOT_BACK)
	var b := frame * Vector3(half_width, Layout.LOT_Y, Layout.LOT_BACK)
	var c := frame * Vector3(half_width, Layout.LOT_Y, Layout.LOT_FRONT)
	var d := frame * Vector3(-half_width, Layout.LOT_Y, Layout.LOT_FRONT)
	add_pavement(PackedVector3Array([a, b, c, c, d, a]))


## Pass only the paving batches to the audit, leaving the apron skirts out.
class Apron:
	var _record: Callable

	func _init(audit: RefCounted) -> void:
		_record = audit.add_pavement

	func add(vertices: PackedVector3Array, first: int) -> void:
		_record.call(vertices.slice(first))


func add_pavement(points: PackedVector3Array) -> void:
	var blank := PackedVector2Array()
	blank.resize(points.size())
	add(points, blank, blank, true)


func _index(node: MeshInstance3D) -> void:
	if not node.mesh or not node.mesh.get_surface_count():
		return
	var stage = node.get_instance_shader_parameter("road_stage")
	var arrays := node.mesh.surface_get_arrays(0)
	add(
		arrays[Mesh.ARRAY_VERTEX],
		arrays[Mesh.ARRAY_TEX_UV],
		arrays[Mesh.ARRAY_TEX_UV2],
		stage == null or stage >= 1.5
	)


func add(
	vertices: PackedVector3Array, uv: PackedVector2Array, detail: PackedVector2Array, paved: bool
) -> void:
	for i in range(0, vertices.size(), 3):
		var a := vertices[i]
		var b := vertices[i + 1]
		var c := vertices[i + 2]
		var basis := Transform2D(
			Vector2(b.x - a.x, b.z - a.z), Vector2(c.x - a.x, c.z - a.z), Vector2.ZERO
		)
		if absf(basis.determinant()) < 0.0001:
			continue
		var tri := [
			a,
			basis.affine_inverse(),
			Vector2(b.y - a.y, c.y - a.y),
			Vector3(uv[i].x, uv[i + 1].x, uv[i + 2].x),
			Vector3(detail[i].x, detail[i + 1].x, detail[i + 2].x),
			roundi(detail[i].y),
			paved
		]
		var lo := a.min(b).min(c) / CELL
		var hi := a.max(b).max(c) / CELL
		for x in range(floori(lo.x), floori(hi.x) + 1):
			for z in range(floori(lo.z), floori(hi.z) + 1):
				var k := Vector2i(x, z)
				if not cells.has(k):
					cells[k] = []
				cells[k].append(tri)


## Match the road shader's structural bands. Dirt and gravel have procedural
## edges, so only report missing geometry on streets still under development.
func classify(p: Vector3, check_cover := false) -> String:
	var top := -INF
	var contained := false
	var kind := "gap"
	var key := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	for tri: Array in cells.get(key, []):
		var a: Vector3 = tri[0]
		var st: Vector2 = tri[1] * Vector2(p.x - a.x, p.z - a.z)
		var w := Vector3(1.0 - st.x - st.y, st.x, st.y)
		# Tolerate roundoff at seams only when no triangle contains the
		# point. Extrapolating a higher neighbour can invent a sidewalk.
		var minimum := w[w.min_axis_index()]
		var inside := minimum >= 0.0
		if minimum < -0.0001 or (contained and not inside):
			continue
		var height := a.y + st.dot(tri[2])
		if inside == contained and height <= top:
			continue
		contained = inside
		top = height
		kind = "road"
		if tri[6] and absf(w.dot(tri[3])) >= RoadMesh.ASPHALT_HALF and w.dot(tri[4]) >= 0.5:
			kind = (
				"walk"
				if (
					tri[5]
					in [
						RoadMesh.Style.DASHED_EDGES,
						RoadMesh.Style.DOUBLE_EDGES,
						RoadMesh.Style.CORE_WALK
					]
				)
				else "verge"
			)
	if is_finite(top) and absf(top - p.y) > 1.0:
		return "grade"
	# Report buried asphalt separately. Keep grade and kerb evidence intact.
	if check_cover and kind == "road" and _terrain and _terrain.height_v(p) > top + COVER_TOLERANCE:
		return "buried"
	return kind


func report(label: String, path: PackedVector3Array) -> void:
	var counts := {}
	var samples := 0
	for i in range(1, path.size()):
		var steps := maxi(1, ceili(path[i - 1].distance_to(path[i])))
		for j in range(0 if i == 1 else 1, steps + 1):
			var point := path[i - 1].lerp(path[i], float(j) / steps)
			var kind := classify(point, true)
			samples += 1
			if not counts.has(kind) and kind != "road":
				print("SURFACE|", label, "|", kind, "|", point)
			counts[kind] = counts.get(kind, 0) + 1
	print("SAMPLES|", label, "|", samples, "|", counts)
