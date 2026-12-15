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
	audit.apron.add(
		PackedVector3Array([points[0] + Vector3.UP, points[1] + Vector3.UP, points[2] + Vector3.UP])
	)
	check(audit.classify(edge + Vector3.UP) == "road", "An apron covers the lower sidewalk")
	var staged := Audit.new()
	staged.add(points, uv, detail, false)
	check(staged.classify(edge) == "road", "Gravel has no sidewalk")
	var faded := Audit.new()
	faded.add(points, uv, PackedVector2Array([walk, Vector2(0, walk.y), walk]), true)
	check(faded.classify(edge) == "road", "A faded shoulder is paved")
	finish()
