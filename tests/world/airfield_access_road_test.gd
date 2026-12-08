extends "res://tests/rule_test_case.gd"
## A road may pin a town street only after the whole connection clears the water.


class Coast:
	extends Terrain
	var channel := false

	func height_at(x: float, _z: float) -> float:
		return -1.0 if channel and absf(x) < 6.0 else 4.0


func _initialize() -> void:
	for channel: bool in [false, true]:
		check_road(channel)
	finish()


func check_road(channel: bool) -> void:
	var region := MapData.new()
	var island := MapData.Island.new()
	island.name = "Test"
	island.airstrip = true
	island.airstrip_at = Vector3(0, 4, 0)
	island.airstrip_dir = Vector3.RIGHT
	region.islands.append(island)
	var town := MapData.Town.new()
	town.road_lanes.append(PackedVector3Array([Vector3(70, 4, 30)]))
	town.road_lanes.append(PackedVector3Array([Vector3(40, 4, -44)]))
	town.road_lanes.append(PackedVector3Array([Vector3(120, 4, 80)]))
	town.street_pinned[2] = true
	region.towns.append(town)
	var coast := Coast.new(1, 300.0)
	coast.channel = channel
	var parent := Node3D.new()
	var airport := AirfieldConstruction.build(island, region, coast, parent, GlowBuilder.new())
	var road := parent.get_node_or_null("Test AirportRoad") as MeshInstance3D
	check((road != null) == (not channel), "Road mesh exists only across continuous land")
	if road:
		check(road.mesh.get_surface_count() > 0, "Land road contains geometry")
	check(town.street_pinned.has(1) == (not channel), "Only a completed road pins its target")
	check(
		town.street_pinned.has(2) and not town.street_pinned.has(0),
		"Other streets keep their state"
	)
	check(airport.road_reservations.is_empty() == channel, "Only a completed road reserves land")
	parent.free()
