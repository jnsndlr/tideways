extends "res://tests/rule_test_case.gd"


class Shoal:
	extends Terrain
	var shoal_starts := 70.0
	var depth := -10.0

	func height_at(x: float, z: float) -> float:
		return -1.0 if x == 14.0 and z >= shoal_starts else depth


func _initialize() -> void:
	var region := MapData.new()
	region.islands.append(MapData.Island.new())
	var marina := MapData.Marina.new()
	marina.dir = Vector3.BACK
	var terrain := Shoal.new(0, 10.0)
	var layout := MarinaDockLayout.new(region, terrain, marina)
	check(layout.branch_runs(0, 1, 8) == 2, "Third outer-edge sample is too shallow")
	check(layout.branch_runs(0, -1, 8) == 8, "Opposite arm still has eight deep sections")
	terrain.shoal_starts = 64.0
	check(layout.branch_runs(0, 1, 8) == 0, "One section is too short for a usable branch")
	check(
		not layout.sides[0].positions.is_empty() and not layout.sides[1].positions.is_empty(),
		"Deep head water allows branches on both sides"
	)
	terrain.depth = -1.0
	marina.extra_arm = Vector3i(200, 2, 2)
	var shallow := MarinaDockLayout.new(region, terrain, marina)
	check(
		shallow.sides[0].positions.is_empty() and shallow.sides[1].positions.is_empty(),
		"Neither side builds branches in shallow head water"
	)
	check(
		shallow.reach == [21.0, 21.0] and shallow.extension == Vector3i.ZERO,
		"Shallow marina keeps the visitor head and omits the extra fleet arm"
	)
	finish()
