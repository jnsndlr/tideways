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
var _frontages: Dictionary[Vector2i, Frontage] = {}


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


static func set_stage(node: Node3D, stage: int) -> void:
	node.visible = stage >= 0
	(node.get_node("Road") as GeometryInstance3D).set_instance_shader_parameter(
		"road_stage", float(maxi(stage, 0))
	)
	(node.get_node("Lamps") as Node3D).visible = stage == TownStreetSurface.Stage.PAVED
	if node.has_meta("glow"):
		(node.get_meta("glow") as Node3D).visible = stage == TownStreetSurface.Stage.PAVED


static func refresh_junctions(
	town_id: int, junction_nodes: Dictionary, stages: PackedInt32Array
) -> void:
	for key: Vector2i in junction_nodes:
		if key.x != town_id:
			continue
		var j: Array = junction_nodes[key]
		var best := -1
		for li: int in j[1]:
			best = maxi(best, stages[li])
		(j[0] as MeshInstance3D).visible = best >= 0
		(j[0] as MeshInstance3D).set_instance_shader_parameter("road_stage", float(maxi(best, 0)))


func refresh(
	isl: MapData.Town,
	street_nodes: Dictionary,
	junction_nodes: Dictionary,
	grounding: RefCounted,
	show_routes: bool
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
		set_stage(node, stages[li])
	refresh_junctions(isl.id, junction_nodes, stages)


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
			return 0.5 + 0.5 * smoothstep(t0, t0 + 5.0, s) * smoothstep(t1, t1 + 5.0, length - s)
		var lane_style: RoadMesh.Style = (
			zone_style[plan.edges[li].zone] if by_plan else RoadMesh.Style.DASHED
		)
		# Plan streets are their own nodes, hidden until a lot along them builds and
		# paved by stages as it fills (refresh_streets).
		var rise: float = plan.edges[li].get("raise_by", 0.0) if by_plan and store_grades else 0.0
		var lane_mb := MeshBuilder.new()
		RoadMesh.strip(
			lane_mb,
			line,
			RoadMesh.ASPHALT_COLOR,
			lane_style,
			show,
			t0,
			length - t1,
			isl.plaza,
			Callable(),
			RoadMesh.SKIRT + rise
		)
		if isl.plaza or store_grades:
			grounding.surface.add(lane_mb.verts)
		var node := create(isl.id, li, lane_mb.commit(road_mat))
		if store_grades:
			_frontages[Vector2i(isl.id, li)] = Frontage.new(
				line, lane_style, show, t0, length - t1, rise
			)
		root.add_child(node)
		street_nodes[Vector2i(isl.id, li)] = node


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
