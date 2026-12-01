extends SceneTree
## Verifies exact building placement ratios: 1 house per 75 people and 1 commercial
## building per 250 people and zero shops in tiny hamlets under 250 people. Every
## town also gets a city hall and one of each civic kind (WorldBuilder.CIVIC_KINDS).

class TownBuilder extends WorldBuilder:
	var placements := {}

	func _multimesh(_mesh: Mesh, xforms: Array[Transform3D], _colors: Array[Color], node_name: String, _variant: Array = []) -> void:
		placements[node_name] = xforms

	func _add_mesh(_mesh: Mesh, _node_name: String, _shadows := true) -> MeshInstance3D:
		return null


func _initialize() -> void:
	var region := MapData.new()
	region.map_seed = 123
	var terrain := Terrain.new(region.map_seed, 620.0)
	terrain.h_grid.resize((terrain.n + 1) * (terrain.n + 1))
	terrain.h_grid.fill(10.0)
	var pops := [3000, 1500, 200]
	for i in 3:
		var town := MapData.Town.new()
		town.town_center.x = (i - 1) * 400.0
		town.population = pops[i]
		region.towns.append(town)
	var builder := TownBuilder.new(region, terrain)
	builder.root = Node3D.new()
	root.add_child(builder.root)
	await builder._build_towns()
	var halls := [0, 0, 0]
	var shops := [0, 0, 0]
	var civics := [0, 0, 0]
	var civic_names := []
	for kind: Array in WorldBuilder.CIVIC_KINDS:
		civic_names.append_array(kind)
	var houses := [0, 0, 0]
	for shop: String in WorldBuilder.SHOP_SHELLS:
		for placement: Transform3D in builder.placements[shop]:
			var town := roundi(placement.origin.x / 400.0) + 1
			if shop == WorldBuilder.CITY_HALL:
				halls[town] += 1
			elif shop in civic_names:
				civics[town] += 1
			else:
				shops[town] += 1
	for i in builder.house_meshes.size():
		for placement: Transform3D in builder.placements["Houses%d" % i]:
			var town := roundi(placement.origin.x / 400.0) + 1
			houses[town] += 1
	var kinds := WorldBuilder.CIVIC_KINDS.size()
	if (
		halls != [1, 1, 1]
		or civics != [kinds, kinds, kinds]
		or shops != [12, 6, 0]
		or houses != [40, 20, 2]
	):
		push_error(
			(
				"Unexpected town buildings: halls %s, civics %s, shops %s, houses %s"
				% [halls, civics, shops, houses]
			)
		)
		quit(1)
		return
	print("TEST PASSED")
	quit()
