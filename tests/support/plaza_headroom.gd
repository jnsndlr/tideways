extends RefCounted
## Compare the top of each tilted body with the fixtures directly above it.
const View = preload("res://scripts/world/northpoint_plaza.gd")
const Plan = preload("res://scripts/map/terminal_junction.gd")
var grounding := preload("res://scripts/world/vehicle_grounding.gd").new()
var minimum := INF
var closest := ""
var samples := Vector2i.ZERO
var _frame: Transform3D
var _fixtures: Array[AABB] = []
var _span: AABB


func prepare(town: MapData.Town, plan: Plan) -> bool:
	var mesh := MeshBuilder.new()
	mesh.xform = town.lot_xform()
	_frame = mesh.xform.affine_inverse()
	grounding.surface.cells.clear()
	View.build(mesh, GlowBuilder.new(), plan, town, grounding.surface)
	_fixtures.clear()
	var underside := INF
	# Horizontal undersides of the rendered boxes. The sloped truss members
	# sit above the bottom beam. The posts are checked separately.
	for i in range(0, mesh.verts.size(), 3):
		if mesh.normals[i].y > -.999:
			continue
		var a := _frame * mesh.verts[i]
		if a.y <= Layout.LOT_Y + 1.1:
			continue
		var plate := AABB(a, Vector3.ZERO).expand(_frame * mesh.verts[i + 1]).expand(
			_frame * mesh.verts[i + 2]
		)
		if plate.position.y > Layout.LOT_Y + 7.0:
			continue
		_span = plate if _fixtures.is_empty() else _span.merge(plate)
		underside = minf(underside, plate.position.y)
		_fixtures.append(plate)
	return is_equal_approx(underside, Layout.LOT_Y + plan.apron.LOWEST)


func measure(car: Vehicle, context: String) -> void:
	for i in 2:
		var parent := car if i == 0 else car.trailer
		var body := parent.get_child(0) as MeshInstance3D
		var pose := _frame * body.global_transform
		var bounds := body.mesh.get_aabb()
		var box := pose * bounds
		if not is_finite(clearance(box, _span)):
			continue
		samples[i] += 1
		for plate in _fixtures:
			if clearance(box, plate) >= minimum:
				continue
			var margin := headroom(pose, bounds, plate)
			if margin < minimum:
				minimum = margin
				closest = (
					"%s %s/%s at %s under %s"
					% [context, car.model, car.trailer_model, box.position, plate]
				)


static func clearance(box: AABB, plate: AABB) -> float:
	if box.end.x < plate.position.x or box.position.x > plate.end.x:
		return INF
	if box.end.z < plate.position.z or box.position.z > plate.end.z:
		return INF
	return plate.position.y - box.end.y


## Pitch changes the roof height along the length of the truck. Clip its
## footprint to the obstruction before measuring the highest point beneath it.
static func headroom(pose: Transform3D, bounds: AABB, plate: AABB) -> float:
	var roof := PackedVector2Array()
	var underside := PackedVector2Array()
	for i in [2, 3, 7, 6]:
		var p := pose * bounds.get_endpoint(i)
		var q := plate.get_endpoint(i)
		roof.append(Vector2(p.x, p.z))
		underside.append(Vector2(q.x, q.z))
	var normal := pose.basis.y
	var origin := pose * bounds.end
	var result := INF
	for polygon in Geometry2D.intersect_polygons(roof, underside):
		for p: Vector2 in polygon:
			var slope: float = (
				(normal.x * (p.x - origin.x) + normal.z * (p.y - origin.z)) / normal.y
			)
			result = minf(result, plate.position.y - origin.y + slope)
	return result
