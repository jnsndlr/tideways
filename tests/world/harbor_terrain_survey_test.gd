extends "res://tests/rule_test_case.gd"


class Coast:
	extends Terrain
	var shoreline := 24.0
	var depth := -9.0
	var shelf := false
	var fill := false

	func height_at(x: float, z: float) -> float:
		if x < shoreline:
			return 3.0
		if fill and absf(z - 4.5) < 1.0 and absf(x - shoreline - 63.0) < 1.0:
			return 2.0
		if shelf and z > 25.0 and x > shoreline + 45.0:
			return -5.0
		return depth


func _initialize() -> void:
	var island := MapData.Island.new()
	island.radius = 100.0
	var terrain := Coast.new(1, 200.0)
	var shore := Vector3.RIGHT * 24.0
	check_sites(terrain, island, shore, shore, "Deep coast at minimum reach")
	terrain.depth = -6.0
	check_sites(terrain, island, shore, Vector3.INF, "Marina depth is too shallow for a quay")
	terrain.depth = -8.7
	check_sites(terrain, island, shore, shore, "Minimum trawler depth")
	terrain.shelf = true
	check_sites(terrain, island, Vector3.INF, Vector3.INF, "Shoal across part of the approach")
	check(
		HarborTerrainSurvey.visitor_tracks_clear(terrain, shore, Vector3.RIGHT),
		"An outer shelf leaves the existing visitor pier usable"
	)
	terrain.shelf = false
	terrain.fill = true
	check(
		not HarborTerrainSurvey.visitor_tracks_clear(terrain, shore, Vector3.RIGHT),
		"Fill in one visitor track invalidates a previously safe reservation"
	)
	terrain.fill = false
	terrain.shoreline = 22.5
	check_sites(terrain, island, Vector3.INF, Vector3.INF, "Shore too close to island center")
	terrain.shoreline = 190.0
	check_sites(terrain, island, Vector3.INF, Vector3.INF, "No shore in survey range")
	finish()


func check_sites(
	terrain: Terrain, island: MapData.Island, marina: Vector3, quay: Vector3, label: String
) -> void:
	check(HarborTerrainSurvey.marina_shore(terrain, island, Vector3.RIGHT) == marina, label)
	check(HarborTerrainSurvey.quay_shore(terrain, island, Vector3.RIGHT) == quay, label)
