extends RefCounted
## Sample the graded street at the fixed trim. Growth only changes the space
## between these ends, leaving the neighbouring lots and strips in place.
const Active = preload("res://scripts/map/active_junction.gd")
var active: Active
var shoulder_widths := PackedFloat32Array()
var reach: PackedFloat32Array
var freight_turn := Vector2i(-1, -1)
var centre: Vector3
var points := PackedVector3Array()
var tangents := PackedVector3Array()
var styles: Array[int] = []
var _plaza: RefCounted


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


func build_square(mesh: MeshBuilder, keys: Array, trims: Dictionary, town: MapData.Town) -> void:
	var plaza = town.plaza if town else null
	# The uphill apron already spans the square. Retain its trims.
	if plaza and plaza.trial_approach:
		return
	if town and town.trial_ticket_curve and keys[0] == "lot" and keys.size() == 2:
		trims["apron"] = self
	var connector := town != null and town.exit_connector != null
	build(mesh, RoadMesh.ASPHALT_COLOR, keys.find("lot"), plaza, RoadMesh.SKIRT, false, connector)


func street_mesh(
	plan: StreetPlan, keys: Array, plaza: RefCounted, store_grades: bool, flush: bool, gravel: bool
) -> MeshBuilder:
	_plaza = plaza
	var rise := 0.
	if store_grades:
		for key: String in keys:
			rise = maxf(rise, plan.edges[int(key.get_slice("_", 0))].get("raise_by", 0.0))
	var mesh := MeshBuilder.new()
	build(mesh, RoadMesh.ASPHALT_COLOR, -1, plaza, RoadMesh.SKIRT + rise, flush, false, gravel)
	return mesh


func refresh(entry: Array, stages: PackedInt32Array, downhill := false, keep_verge := true) -> bool:
	var next := Active.new(entry[1], stages, points, tangents, shoulder_widths)
	var node: MeshInstance3D = entry[0]
	node.set_instance_shader_parameter("hidden_arms", 0)
	node.set_instance_shader_parameter("closed_edge", Vector3.ZERO)
	if next.same_shape(active):
		return false
	active = next
	if active.arms.is_empty():
		return true
	var mb := MeshBuilder.new()
	if active.arms.size() == 1:
		# Carry the existing sidewalk and verge to the end of the open arm.
		# The strip is drawn inward, so follow the same tangent at its seam.
		var mouth := active.points[0]
		var run := mouth.distance_to(centre)
		var line := PackedVector3Array([mouth])
		if keep_verge and run > 2.:
			var inset := mouth - active.directions[0]
			inset.y = lerpf(mouth.y, centre.y, 1. / run)
			line.append(inset)
		line.append(centre)
		RoadMesh.strip(
			mb,
			line,
			RoadMesh.ASPHALT_COLOR,
			styles[active.arms[0]] if keep_verge else RoadMesh.Style.NONE,
			func(_s: float) -> float: return .5 if keep_verge else 0.,
			0.,
			INF,
			_plaza
		)
	else:
		var visible_styles: Array[int] = []
		for i in active.arms.size():
			visible_styles.append(
				styles[active.arms[i]] if active.paved[i] else RoadMesh.Style.DASHED
			)
		var pair := active.freight_corner() if downhill else active.turn(freight_turn)
		RoadMesh.junction(
			mb,
			centre,
			active.points,
			active.directions,
			visible_styles,
			RoadMesh.ASPHALT_COLOR,
			-1,
			_plaza,
			RoadMesh.SKIRT,
			true,
			false,
			true,
			pair,
			active.widths,
			true
		)
	node.mesh = mb.commit(node.mesh.surface_get_material(0))
	return true


func extent() -> float:
	var distance := 0.
	for length in reach:
		distance = maxf(distance, length)
	return distance + RoadMesh.HALF
