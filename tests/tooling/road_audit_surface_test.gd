extends "res://tests/rule_test_case.gd"
const Audit = preload("res://tools/road_audit_surface.gd")


func _initialize() -> void:
	var audit := Audit.new()
	var points := PackedVector3Array([Vector3(-6, 0, -6), Vector3(-1, 1, -6), Vector3(-6, 0, -1)])
	var uv := PackedVector2Array([Vector2.ZERO, Vector2(5, 0), Vector2.ZERO])
	var walk := Vector2(1, RoadMesh.Style.CORE_WALK)
	var detail := PackedVector2Array([walk, walk, walk])
	audit.add(points, uv, detail, true)
	var edge := Vector3(-2, 0.8, -5.5)
	check(audit.classify(edge) == "walk", "The outer metre is sidewalk")
	check(audit.classify(Vector3(-3, 0.6, -5.5)) == "road", "Interpolate UV inside the triangle")
	check(audit.classify(Vector3(-2, 0.8, -2)) == "gap", "Reject points outside the triangle")
	check(audit.classify(edge + Vector3.UP * 2) == "grade", "Ignore roads well below the route")
	audit.add_pavement(
		PackedVector3Array([points[0] + Vector3.UP, points[1] + Vector3.UP, points[2] + Vector3.UP])
	)
	check(audit.classify(edge + Vector3.UP) == "road", "An apron covers the lower sidewalk")
	var staged := Audit.new()
	staged.add(points, uv, detail, false)
	check(staged.classify(edge) == "road", "Gravel has no sidewalk")
	var faded := Audit.new()
	faded.add(points, uv, PackedVector2Array([walk, Vector2(0, walk.y), walk]), true)
	check(faded.classify(edge) == "road", "A faded shoulder is paved")
	_terrain_cover()
	_shared_edge()
	finish()


func _shared_edge() -> void:
	# The sloping shoulder is paved where it enters the apron. Just outside
	# the road triangle its extrapolated UV would incorrectly show a kerb.
	var road := PackedVector3Array([Vector3.ZERO, Vector3(8, 0, 0), Vector3(0, 0, 8)])
	var shoulder := PackedVector3Array([Vector3.ZERO, Vector3(-1, -.05, 0), Vector3(0, 0, 8)])
	var uv := PackedVector2Array([Vector2(3.7, 0), Vector2(-3.7, 0), Vector2(3.7, 8)])
	var edge := PackedVector2Array([Vector2(3.7, 0), Vector2(5.1, 0), Vector2(3.7, 8)])
	var walk := Vector2(1, RoadMesh.Style.CORE_WALK)
	var paved := Vector2(0, RoadMesh.Style.CORE_WALK)
	var detail := PackedVector2Array([walk, walk, walk])
	var fade := PackedVector2Array([paved, paved, paved])
	# Translate the edge off the cell boundary so both triangles are queried.
	for points in [road, shoulder]:
		for i in points.size():
			points[i].x += 1
	var tyre := Vector3(.9998, 0, 2)
	for reverse in [false, true]:
		var audit := Audit.new()
		if reverse:
			audit.add(shoulder, edge, fade, true)
		audit.add(road, uv, detail, true)
		if not reverse:
			audit.add(shoulder, edge, fade, true)
		check(audit.classify(tyre) == "road", "Prefer the containing paved shoulder")
	var seam := Audit.new()
	seam.add(road, uv, detail, true)
	check(seam.classify(tyre) != "gap", "Keep roundoff tolerance on an open seam")
	var curb := Audit.new()
	curb.add(road, uv, detail, true)
	curb.add(shoulder, edge, detail, true)
	check(curb.classify(tyre) == "walk", "A visible kerb still counts")
	curb.add_pavement(road)
	check(curb.classify(tyre) == "walk", "A nearby apron cannot hide a real kerb")


func _terrain_cover() -> void:
	var terrain := Terrain.new(123, 12.0)
	terrain.h_grid.resize((terrain.n + 1) * (terrain.n + 1))
	var audit := Audit.new(null, terrain)
	audit.add_pavement(PackedVector3Array([Vector3.ZERO, Vector3(6, 0, 0), Vector3(0, 0, 6)]))
	var tyre := Vector3(1, 0, 1)
	terrain.h_grid.fill(.04)
	check(audit.classify(tyre, true) == "road", "Ignore small terrain seams")
	terrain.h_grid.fill(.2)
	check(audit.classify(tyre, true) == "buried", "Grass covers the pavement")
	check(audit.classify(tyre) == "road", "Keep geometry-only wheel probes separate")
	check(audit.classify(-tyre, true) == "gap", "No pavement beneath the terrain")
	check(audit.classify(tyre + 2 * Vector3.UP, true) == "grade", "Keep route grade flags")
