extends RefCounted
## A street and its lamps appear in stages. A junction inherits the most
## advanced surface among the connected streets.
const Frontage = preload("res://scripts/world/store_frontage.gd")
# road_lanes holds the plan's edges in order: each street's zone picks its look.
const ZONE_STYLES := [
	RoadMesh.Style.CORE_WALK,
	RoadMesh.Style.CORE_WALK,
	RoadMesh.Style.DASHED,
	RoadMesh.Style.CORE_WALK
]
var grade_trial: RefCounted
var ticket_caps: Dictionary[int,float] = {}
var exit_outline := PackedVector2Array()
var _frontages: Dictionary[Vector2i, Frontage] = {}


func build_ticket_curve(
	aprons: MeshBuilder,
	road: MeshBuilder,
	town: MapData.Town,
	white: Color,
	trims: Dictionary,
	terrain: Terrain
) -> void:
	var start := road.verts.size()
	RoadMesh.ticket_approach(aprons, road, town, white, trims.get("apron"))
	RoadMesh.cap_ticket_edge(road.verts, start, terrain, ticket_caps)


static func create(town_id: int, edge: int, mesh: Mesh) -> Node3D:
	var node := Node3D.new()
	node.name = "Street_%d_%d" % [town_id, edge]
	node.visible = false
	var road := MeshInstance3D.new()
	road.name = "Road"
	road.mesh = mesh
	road.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(road)
	return node


static func set_stage(node: Node3D, stage: int, pilot := false, wide_dirt := false) -> void:
	node.visible = stage >= 0
	_set_gravel(node.get_node("Road"), stage, pilot, wide_dirt)
	(node.get_node("Road") as GeometryInstance3D).set_instance_shader_parameter(
		"road_stage", float(maxi(stage, 0))
	)
	(node.get_node("Lamps") as Node3D).visible = stage == TownStreetSurface.Stage.PAVED
	if node.has_meta("glow"):
		(node.get_meta("glow") as Node3D).visible = stage == TownStreetSurface.Stage.PAVED


## Only two-way pilot roads need room for tyres at the 2.4 m lane offset.
static func _set_gravel(road: GeometryInstance3D, stage: int, pilot: bool, wide_dirt: bool) -> void:
	road.set_instance_shader_parameter(
		"two_way_gravel",
		(
			pilot
			and (
				stage == TownStreetSurface.Stage.GRAVEL
				or (wide_dirt and stage == TownStreetSurface.Stage.DIRT)
			)
		)
	)


static func refresh_junctions(
	town_id: int,
	junction_nodes: Dictionary,
	stages: PackedInt32Array,
	pilot := false,
	plan: StreetPlan = null,
	wide_dirt := false
) -> void:
	for key: Vector2i in junction_nodes:
		if key.x != town_id:
			continue
		var j: Array = junction_nodes[key]
		var best := -1
		var hidden := 0
		for arm in j[1].size():
			var stage := stages[j[1][arm]]
			best = maxi(best, stage)
			if stage < 0 and arm < 31:
				hidden |= 1 << arm
		(j[0] as MeshInstance3D).set_instance_shader_parameter("hidden_arms", hidden)
		if plan:
			var boundary := closed_edge(plan, key.y, j[1], stages)
			j[0].set_instance_shader_parameter("closed_edge", boundary)
		_set_gravel(j[0], best, pilot, wide_dirt)
		(j[0] as MeshInstance3D).visible = best >= 0
		(j[0] as MeshInstance3D).set_instance_shader_parameter("road_stage", float(maxi(best, 0)))


func refresh(
	isl: MapData.Town,
	street_nodes: Dictionary,
	junction_nodes: Dictionary,
	grounding: RefCounted,
	show_routes: bool,
	gravel := false
) -> void:
	if not _frontages.is_empty():
		for lot in isl.growth_lots:
			var key := Vector2i(isl.id, lot.street)
			if _frontages.has(key) and Frontage.accepts(lot):
				_frontages[key].refresh(street_nodes[key], lot, grounding)
				_frontages.erase(key)
	var stages := TownStreetSurface.stages(isl, show_routes)
	for li in isl.street_plan.edges.size():
		var node: Node3D = street_nodes.get(Vector2i(isl.id, li))
		if node == null:
			continue
		set_stage(node, stages[li], gravel or isl.plaza != null, isl.trial_exit_fold)
	refresh_junctions(
		isl.id,
		junction_nodes,
		stages,
		gravel or isl.plaza != null,
		isl.street_plan if gravel else null,
		isl.trial_exit_fold
	)
	if grade_trial and grade_trial.fork and grade_trial.junction.x == isl.id:
		for key: Vector2i in junction_nodes:
			if grade_trial.is_fork(key):
				grade_trial.refresh(key, junction_nodes[key], stages)


## Carry the verge between opposite open streets while a fourth street is unbuilt.
## Use the through road for alignment even when the future branch is oblique.
static func closed_edge(
	plan: StreetPlan, node: int, arms: Array, stages: PackedInt32Array
) -> Vector3:
	if arms.size() != 4:
		return Vector3.ZERO
	var closed := Vector2.ZERO
	var open: Array[Vector2] = []
	for index: int in arms:
		var outward := _outward(plan, node, index)
		if stages[index] < 0:
			closed = outward
		else:
			open.append(outward)
	if open.size() != 3:
		return Vector3.ZERO
	# The plan stores arms in construction order. Find the near-straight pair.
	for i in 3:
		var a := open[i]
		var b := open[(i + 1) % 3]
		if a.dot(b) > -0.995:
			continue
		var normal := (a - b).normalized().orthogonal()
		if normal.dot(closed) < 0.:
			normal = -normal
		if normal.dot(open[(i + 2) % 3]) >= 0.:
			return Vector3.ZERO
		var centre := plan.nodes[node]
		return Vector3(normal.x, normal.y, normal.dot(Vector2(centre.x, centre.z)))
	return Vector3.ZERO


static func _outward(plan: StreetPlan, node: int, index: int) -> Vector2:
	var edge: Dictionary = plan.edges[index]
	var line: PackedVector3Array = edge.pts
	var delta := line[1] - line[0] if edge.a == node else line[-2] - line[-1]
	return Vector2(delta.x, delta.z).normalized()


## Build the main street and crossing arms. Return their centrelines for lamps.
static func build_arms(
	mb: MeshBuilder, isl: MapData.Town, style: RoadMesh.Style, trims: Dictionary
) -> Array[PackedVector3Array]:
	var main := isl.road_main_a.duplicate()
	var centre := RoadGeometry.length_of(isl.road_main_a)
	if isl.road_main_b.size() > 1:
		main.append_array(isl.road_main_b.slice(1))
	var total := RoadGeometry.length_of(main)
	var crossed := not isl.road_cross.is_empty()
	var main_stop: float = total - float(trims.get("lot", 0.0))
	# No markings over the lot's apron, through the junction or right at the end.
	var show_main := func(s: float) -> float:
		var k := smoothstep(3.0, 9.0, s) * smoothstep(0.0, 4.0, main_stop - s)
		k = k * smoothstep(6.0, 11.0, absf(s - centre)) if crossed else k
		return 0.5 + 0.5 * k  # the sidewalk runs right up to the lot and the junction
	if not isl.plaza:
		RoadMesh.strip(
			mb,
			main,
			RoadMesh.ASPHALT_COLOR,
			style,
			show_main,
			0.0,
			main_stop if trims.has("lot") else INF,
			null,
			Callable(),
			RoadMesh.SKIRT,
			false,
			trims.has("apron")
		)
	var lines: Array[PackedVector3Array] = [main]
	for line in isl.road_cross:
		var length := RoadGeometry.length_of(line)
		var show := func(s: float) -> float:
			return (
				smoothstep(RoadMesh.HALF, RoadMesh.HALF + 5.0, s) * smoothstep(0.0, 4.0, length - s)
			)
		RoadMesh.strip(mb, line, RoadMesh.ASPHALT_COLOR, RoadMesh.Style.DASHED, show, RoadMesh.HALF)
		lines.append(line)
	return lines


func build_lanes(
	isl: MapData.Town,
	plan: StreetPlan,
	trims: Dictionary,
	zone_style: Array,
	road_mat: Material,
	grounding: RefCounted,
	store_grades: bool,
	root: Node3D,
	street_nodes: Dictionary
) -> void:
	var by_plan := plan != null
	for li in isl.road_lanes.size():
		var line: PackedVector3Array = plan.edges[li].pts if by_plan else isl.road_lanes[li]
		if line.size() < 2:
			continue
		var length := RoadGeometry.length_of(line)
		var t0: float = trims.get("%d_0" % li, RoadMesh.HALF)
		var t1: float = trims.get("%d_1" % li, RoadMesh.HALF)
		var show := func(s: float) -> float:
			var detail := (
				0.5 + 0.5 * smoothstep(t0, t0 + 5.0, s) * smoothstep(t1, t1 + 5.0, length - s)
			)
			# Stop the sidewalk before it intersects the flared ticket approach.
			if isl.exit_connector:
				var square := isl.road_main_a[-1]
				if line[0].is_equal_approx(square):
					return detail * smoothstep(t0, t0 + 6., s)
				if line[-1].is_equal_approx(square):
					return detail * smoothstep(t1, t1 + 6., length - s)
			return detail
		var lane_style: RoadMesh.Style = (
			zone_style[plan.edges[li].zone] if by_plan else RoadMesh.Style.DASHED
		)
		# Plan streets are their own nodes, hidden until a lot along them builds and
		# paved by stages as it fills (refresh_streets).
		var rise: float = plan.edges[li].get("raise_by", 0.0) if by_plan and store_grades else 0.0
		var lane_mb := MeshBuilder.new()
		var uphill: bool = isl.plaza and isl.plaza.trial_approach and li in isl.plaza.setbacks
		var wall := MeshBuilder.new() if uphill else null
		var retain := Callable()
		if uphill:
			# The road material puts grass on vertical shoulders. Use the same
			# concrete as the terminal for exposed sides along a raised feeder.
			retain = func(a: Vector3, b: Vector3, out: Vector3) -> void:
				preload("res://scripts/world/northpoint_plaza.gd").retaining_face(wall, a, b, out)
		var fit := Callable()
		if isl.street_fork and li == isl.street_fork.feed_edge:
			for lot in isl.growth_lots:
				if Frontage.fork_drive(isl, lot):
					fit = Frontage.drive_verge(lot, grounding.surface, root)
					break
		RoadMesh.strip(
			lane_mb,
			line,
			RoadMesh.ASPHALT_COLOR,
			lane_style,
			show,
			t0,
			length - t1,
			isl.plaza,
			retain,
			RoadMesh.SKIRT + rise,
			by_plan and plan.edges[li].get("graded_verge", false),
			false,
			plan.edges[li].get("fork_width", 0.) if by_plan else 0.,
			plan.edges[li].get("fork_end", false) if by_plan else false,
			fit
		)
		if uphill:
			lane_mb = _trim(lane_mb, isl.plaza, grounding.surface)
		if isl.exit_connector:
			lane_mb = clip_exit(lane_mb, grounding.surface)
		if isl.plaza or store_grades or isl.exit_connector:
			grounding.surface.add(lane_mb.verts)
		var node := create(isl.id, li, lane_mb.commit(road_mat))
		if wall and not wall.verts.is_empty():
			var face := MeshInstance3D.new()
			face.name = "RetainingWall"
			face.mesh = wall.commit()
			node.add_child(face)
		if store_grades:
			_frontages[Vector2i(isl.id, li)] = Frontage.new(
				line, lane_style, show, t0, length - t1, rise
			)
		root.add_child(node)
		street_nodes[Vector2i(isl.id, li)] = node


func _trim(src: MeshBuilder, plan: RefCounted, surface: RefCounted) -> MeshBuilder:
	var outline := PackedVector2Array()
	var local: Transform3D = plan.square_frame
	for row in plan.apron.rows:
		outline.append(Vector2(row.y, row.x))
	for j in range(plan.apron.rows.size() - 1, -1, -1):
		var row: Vector3 = plan.apron.rows[j]
		outline.append(Vector2(row.z, row.x))
	return _clip(src, surface, outline, local, plan.apron)


func clip_exit(src: MeshBuilder, surface: RefCounted, first := 0) -> MeshBuilder:
	return _clip(src, surface, exit_outline, Transform3D.IDENTITY, null, first)


func _clip(
	src: MeshBuilder,
	surface: RefCounted,
	outline: PackedVector2Array,
	local: Transform3D,
	apron: RefCounted,
	first := 0
) -> MeshBuilder:
	var bounds := Rect2(outline[0], Vector2.ZERO)
	for point in outline:
		bounds = bounds.expand(point)
	var result := MeshBuilder.new()
	if first > 0:
		result.verts = src.verts.slice(0, first)
		result.normals = src.normals.slice(0, first)
		result.colors = src.colors.slice(0, first)
		result.uvs = src.uvs.slice(0, first)
		result.uv2s = src.uv2s.slice(0, first)
	for i in range(first, src.verts.size(), 3):
		var tri := PackedVector2Array()
		for k in 3:
			var v := local * src.verts[i + k]
			tri.append(Vector2(v.x, v.z))
		var u := tri[1] - tri[0]
		var v := tri[2] - tri[0]
		var det := u.cross(v)
		var far := (
			tri[0].length() > 65.
			if apron
			else not bounds.intersects(
				Rect2(tri[0], Vector2.ZERO).expand(tri[1]).expand(tri[2]), true
			)
		)
		if absf(det) < .0001 or far:
			var inside := (
				bool(apron.contains(local * src.verts[i]))
				if apron
				else (not far and Geometry2D.is_point_in_polygon(tri[0], outline))
			)
			if not inside:
				for j in range(i, i + 3):
					result.verts.append(src.verts[j])
					result.normals.append(src.normals[j])
					result.colors.append(src.colors[j])
					result.uvs.append(src.uvs[j])
					result.uv2s.append(src.uv2s[j])
			continue
		for poly in Geometry2D.clip_polygons(tri, outline):
			var indices := Geometry2D.triangulate_polygon(poly)
			for k in range(0, indices.size(), 3):
				for offset in [0, 1, 2] if det > 0 else [0, 2, 1]:
					var point: Vector2 = poly[indices[k + offset]]
					var d := point - tri[0]
					var b := d.cross(v) / det
					var c := u.cross(d) / det
					var a := 1. - b - c
					var vertex := src.verts[i] * a + src.verts[i + 1] * b + src.verts[i + 2] * c
					if point not in tri:
						var h: float = surface.height(vertex)
						if is_finite(h):
							vertex.y = h
					result.verts.append(vertex)
					result.normals.append(src.normals[i])
					result.colors.append(src.colors[i])
					result.uvs.append(src.uvs[i] * a + src.uvs[i + 1] * b + src.uvs[i + 2] * c)
					result.uv2s.append(src.uv2s[i] * a + src.uv2s[i + 1] * b + src.uv2s[i + 2] * c)
	return result


## Trim adjacent strips to the mouths generated for the same junction.
func build_junctions(
	mb: MeshBuilder,
	plan: StreetPlan,
	town: MapData.Town,
	lot_style: int,
	mat: Material,
	root: Node3D,
	junction_nodes: Dictionary,
	grounding: RefCounted,
	store_grades: bool,
	gravel: bool
) -> Dictionary:
	var at := junction_arms(plan, town.road_main_a, lot_style, ZONE_STYLES)
	var trims := {}
	var shapes := plan_mouths(plan, at, trims, town, gravel)
	for n: int in shapes:
		var mouths: Mouths = shapes[n]
		var keys: Array = at[n][2]
		if keys.has("lot"):
			mouths.build_square(mb, keys, trims, town)
		else:
			# Off the square, a junction shows (and paves) with the streets it joins.
			var plaza := town.plaza
			var id := Vector2i(town.id, n)
			var flush: bool = (
				grade_trial != null and grade_trial.matched and grade_trial.junction == id
			)
			var fork: bool = grade_trial != null and grade_trial.is_fork(id)
			var jmb := mouths.street_mesh(plan, keys, plaza, store_grades, flush, gravel or fork)
			if plaza or store_grades:
				grounding.surface.add(jmb.verts)
			add_junction(root, junction_nodes, id, jmb.commit(mat), keys)
			if fork:
				grade_trial.capture(id, mouths)
	return trims


## Use the same cut points for the geometry audit without creating scene nodes.
static func plan_mouths(
	plan: StreetPlan, at: Dictionary, trims: Dictionary, town: MapData.Town = null, gravel := false
) -> Dictionary:
	var shapes := {}
	for n: int in at:
		var arms: Array[Vector3] = at[n][1]
		if arms.size() < 2 or (arms.size() == 2 and arms[0].dot(arms[1]) < -0.9):
			for k: String in at[n][2]:
				trims[k] = 0.0  # a dead end or a street running straight on
			continue
		var mouths := mouths_for(plan, at[n], town, gravel)
		shapes[n] = mouths
		for i in arms.size():
			trims[at[n][2][i]] = mouths.reach[i]
	return shapes


static func junction_arms(
	plan: StreetPlan, lot_road: PackedVector3Array, lot_style: int, zone_style: Array
) -> Dictionary:
	# node → [centre, arms, keys]: key "li_end" names which street end each arm is.
	var at := {}
	if lot_road.size() > 2:
		var sqn := 0
		var end := lot_road[lot_road.size() - 1]
		for i in plan.nodes.size():
			if plan.nodes[i].distance_to(end) < plan.nodes[sqn].distance_to(end):
				sqn = i
		at[sqn] = [
			end,
			[RoadGeometry.heading(lot_road, true)] as Array[Vector3],
			["lot"],
			[[lot_road, true, lot_style]]
		]
	for li in plan.edges.size():
		var e: Dictionary = plan.edges[li]
		var pts: PackedVector3Array = e.pts
		if pts.size() < 2:
			continue
		for end: int in [0, 1]:
			var n: int = e.a if end == 0 else e.b
			if n < 0:
				continue
			if not at.has(n):
				at[n] = [pts[0] if end == 0 else pts[pts.size() - 1], [] as Array[Vector3], [], []]
			at[n][1].append(RoadGeometry.heading(pts, end == 1))
			at[n][3].append([pts, end == 1, zone_style[e.zone]])
			at[n][2].append("%d_%d" % [li, end])
	return at


static func junction_reach(
	arms: Array[Vector3], at: Array, plaza: RefCounted, gravel := false
) -> PackedFloat32Array:
	var reach := RoadGeometry.junction_reach(arms)
	if plaza and plaza.truck_corner:
		for i in arms.size():
			var key: String = at[2][i]
			if key != "lot":
				var edge_index := int(key.get_slice("_", 0))
				reach[i] = maxf(reach[i], plaza.truck_corner.reach_at(edge_index, at[0]))
	# The Lumber Bay flatbed cuts inside the turn from edge 44 onto 56.
	var freight: bool = gravel and at[2].has("44_1") and at[2].has("56_1")
	if freight or (plaza and arms.size() == 2 and not at[2].has("lot")):
		# Ease the outer kerb before the front axle reaches the turn.
		# Leave room for a second bend at the other end of a short link.
		for i in arms.size():
			if freight and at[2][i] not in ["44_1", "56_1"]:
				continue
			var length := RoadGeometry.length_of(at[3][i][0])
			# Stop before a second turn changes the mouth tangent by over 18 degrees.
			# Leave the frontage beside 44 clear. The trailer straightens later on 56.
			var limit := 12.0
			if freight:
				limit = 12.5 if at[2][i] == "44_1" else 14.5
			var extended := minf(limit, length * .4)
			var line: PackedVector3Array = at[3][i][0]
			var reverse: bool = at[3][i][1]
			var end := RoadGeometry.point_along(line, reverse, extended)
			var direction := RoadGeometry.point_along(line, reverse, extended + 1.0) - end
			direction.y = 0.0
			if direction.normalized().dot(arms[i]) > .95:
				reach[i] = maxf(reach[i], extended)
	return reach


static func needs_surface(town: MapData.Town) -> bool:
	return (
		town.street_fork != null
		or town.exit_connector != null
		or town.trial_ticket_curve
		or town.trial_exit_fold
	)


static func mouths_for(plan: StreetPlan, entry: Array, town: MapData.Town, gravel: bool) -> Mouths:
	var reach := junction_reach(entry[1], entry, town.plaza if town else null, gravel)
	var turn := Vector2i(-1, -1)
	if town and town.trial_ticket_curve and not entry[2].has("lot"):
		turn = freight_turn(plan, entry, reach)
	var widths := PackedFloat32Array()
	for i in entry[2].size():
		var key: String = entry[2][i]
		var width := 0.
		if key != "lot" and key.get_slice("_", 0).is_valid_int():
			var edge := plan.edges[int(key.get_slice("_", 0))]
			if edge.has("fork_end") and edge.fork_end == key.ends_with("_1"):
				width = edge.fork_width
				if not edge.fork_end:
					reach[i] = maxf(reach[i], minf(21., RoadGeometry.length_of(edge.pts) * .4))
		widths.append(width)
	var mouths := Mouths.new(entry, reach)
	mouths.shoulder_widths = widths
	mouths.freight_turn = turn
	return mouths


## Find the right turn into the feeder one block from the terminal.
## Keep each trim short enough to leave the opposite junction intact.
static func freight_turn(plan: StreetPlan, entry: Array, reach: PackedFloat32Array) -> Vector2i:
	var arms: Array[Vector3] = entry[1]
	for i in arms.size():
		var line: PackedVector3Array = entry[3][i][0]
		var far := line[0] if entry[3][i][1] else line[-1]
		if not far.is_equal_approx(plan.square_position()):
			continue
		var side := arms[i].cross(Vector3.UP)
		for j in arms.size():
			if side.dot(arms[j]) < .9:
				continue
			for arm in [i, j]:
				var length := RoadGeometry.length_of(entry[3][arm][0])
				reach[arm] = maxf(reach[arm], minf(17. if arm == i else 20., length * .4))
			return Vector2i(i, j)
	return Vector2i(-1, -1)


static func add_junction(
	root: Node3D, nodes: Dictionary, id: Vector2i, mesh: Mesh, keys: Array
) -> void:
	var jmi := MeshInstance3D.new()
	jmi.name = "Junction_%d_%d" % [id.x, id.y]
	jmi.mesh = mesh
	jmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	jmi.visible = false
	root.add_child(jmi)
	var lanes: Array[int] = []
	for k: String in keys:
		lanes.append(int(k.get_slice("_", 0)))
	nodes[id] = [jmi, lanes]


## Sample each street where its strip ends. The tangent can differ from
## the heading at the centre of a curved approach.
class Mouths:
	var shoulder_widths := PackedFloat32Array()
	var reach: PackedFloat32Array
	var freight_turn := Vector2i(-1, -1)
	var centre: Vector3
	var points := PackedVector3Array()
	var tangents := PackedVector3Array()
	var styles: Array[int] = []

	func _init(entry: Array, distances: PackedFloat32Array) -> void:
		reach = distances
		centre = entry[0]
		var arms: Array[Vector3] = entry[1]
		for i in arms.size():
			styles.append(entry[3][i][2])
			var pts: PackedVector3Array = entry[3][i][0]
			var from_end: bool = entry[3][i][1]
			var m := RoadGeometry.point_along(pts, from_end, reach[i])
			points.append(m)
			var t := RoadGeometry.point_along(pts, from_end, reach[i] + 1.0) - m
			t.y = 0.0
			tangents.append(t.normalized() if t.length() > 0.01 else arms[i])

	func build(
		mesh: MeshBuilder,
		color: Color,
		lot: int,
		plaza: RefCounted,
		skirt := RoadMesh.SKIRT,
		flush := false,
		connector := false,
		gravel := false
	) -> void:
		RoadMesh.junction(
			mesh,
			centre,
			points,
			tangents,
			styles,
			color,
			lot,
			plaza,
			skirt,
			flush,
			connector,
			gravel,
			freight_turn,
			shoulder_widths
		)

	func build_square(
		mesh: MeshBuilder, keys: Array, trims: Dictionary, town: MapData.Town
	) -> void:
		var plaza = town.plaza if town else null
		# The uphill apron already spans the square. Retain its trims.
		if plaza and plaza.trial_approach:
			return
		if town and town.trial_ticket_curve and keys[0] == "lot" and keys.size() == 2:
			trims["apron"] = self
		var connector := town != null and town.exit_connector != null
		build(
			mesh, RoadMesh.ASPHALT_COLOR, keys.find("lot"), plaza, RoadMesh.SKIRT, false, connector
		)

	func street_mesh(
		plan: StreetPlan,
		keys: Array,
		plaza: RefCounted,
		store_grades: bool,
		flush: bool,
		gravel: bool
	) -> MeshBuilder:
		var rise := 0.
		if store_grades:
			for key: String in keys:
				rise = maxf(rise, plan.edges[int(key.get_slice("_", 0))].get("raise_by", 0.0))
		var mesh := MeshBuilder.new()
		build(mesh, RoadMesh.ASPHALT_COLOR, -1, plaza, RoadMesh.SKIRT + rise, flush, false, gravel)
		return mesh
