class_name MarineChartBake
extends Resource
## Immutable opening water chart. Each company gets its own AStar grids, ground
## occupancy and anchorage reservations. Bump VERSION when chart rules change.
const VERSION := 1
const PATH := "res://maps/scenery/marine_charts.res"

@export var version: int
@export var key: String
@export var solid: PackedByteArray
@export var small_cost: PackedFloat32Array
@export var large_cost: PackedFloat32Array
@export var grounds: Array[Dictionary] = []
@export var coves: Array[Dictionary] = []


static func signature(map: MapData, terrain_key: String) -> String:
	var inputs := [terrain_key, map.map_seed, map.half_size, NavGrid.CELL]
	for island in map.islands:
		inputs.append([island.name, island.center, island.radius, island.is_mainland])
	for town in map.dock_towns():
		var offsets := PackedFloat32Array()
		for i in town.slips.size():
			offsets.append(town.slip_offset(i))
		inputs.append([town.shore, town.dock_dir, town.lot_half_width, offsets])
	for marina in map.marinas:
		inputs.append([marina.at(0, 0), marina.at(1, 0), marina.at(0, 1)])
	inputs.append(map.quays.size())
	for quay in map.wharves():
		inputs.append([quay.at(0, 0), quay.at(1, 0), quay.at(0, 1), quay.side])
	for haul in map.haul_outs:
		inputs.append(haul.kind)
		for spot in haul.spots:
			inputs.append(spot.edge)
	for route in map.routes:
		inputs.append(route.curve.get_baked_points())
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(var_to_bytes(inputs))
	return digest.finish().hex_encode()


func matches(map: MapData, terrain_key: String, side: int) -> bool:
	var cells := side * side
	return (
		version == VERSION
		and solid.size() == cells
		and small_cost.size() == cells
		and large_cost.size() == cells
		and key == signature(map, terrain_key)
	)


func restore_sites(charts: MarineCharts) -> void:
	for record in grounds:
		var g := FishingGround.new()
		g.center = record.center
		g.axis = record.axis
		g.half_length = record.half_length
		g.richness = record.richness
		charts.grounds.append(g)
	for record in coves:
		var c := Anchorage.new()
		c.center = record.center
		c.place = record.place
		c.shelter = record.shelter
		for p: Vector2 in record.spots:
			var spot := Anchorage.Spot.new()
			spot.pos = p
			spot.place = c.place
			c.spots.append(spot)
		charts.anchorages.append(c)
