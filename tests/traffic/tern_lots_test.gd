extends "res://tests/rule_test_case.gd"
## A change to Tern's commercial choices used to reroll later towns and fares.
const View = preload("res://scripts/world/exit_connector_view.gd")
const Surface = preload("res://scripts/world/road_surface.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for region_seed in [123, 777]:
		var standard := await _layout(region_seed, false)
		var pilot := await _layout(region_seed, true)
		check(
			standard == pilot,
			"Seed %d keeps buildings, arrivals and other towns' lots" % region_seed
		)
	finish()


func _layout(region_seed: int, pilot: bool) -> Dictionary:
	var gen := MapGenerator.new()
	var region := gen.generate(region_seed)
	if pilot:
		(
			SessionLaunchOptions
			. new(["--tern-exit" if region_seed == 123 else "--tern-bypass"])
			. prepare_terminal_pilot(region)
		)
	var frames := BuildFrameBudget.new()
	var ground := TownGround.new(gen.terrain)
	await ground.prepare(region, frames)
	var catalog := TownBuildingCatalog.new()
	var opening := TownOpening.new(ground)
	var shops := {}
	var view := View.new()
	if pilot:
		for town in region.dock_towns():
			if town.exit_connector:
				view.build(town.exit_connector, Surface.new())
		check(not view.outline.is_empty(), "Pilot built")
		opening.house_placed.connect(
			func(
				i: int, pose: Transform3D, _yaw: float, _scale: float, _yard: Vector2, _wet: bool
			) -> void:
				_clear(view.outline, pose, catalog.house_plans[i])
		)
	opening.shop_placed.connect(
		func(id: int, i: int, pose: Transform3D, _wet: bool) -> void:
			if not shops.has(id):
				shops[id] = []
			shops[id].append(i)
			if pilot:
				_clear(view.outline, pose, catalog.shop_plans[i])
	)
	await opening.prepare(region, catalog, frames)
	var result := {}
	for town in region.dock_towns():
		var arrivals: Array[PackedVector3Array] = []
		var exits: Array[PackedVector3Array] = []
		Terminal.Drives.new().rebuild(town, arrivals, exits)
		var variants: Array = shops.get(town.id, [])
		var lots := []
		if town.name == "Tern Island":
			variants.sort()
			check(not variants.is_empty(), "Tern commercial buildings")
			if pilot:
				for lot in town.growth_lots:
					check(
						not Geometry2D.is_point_in_polygon(
							Vector2(lot.pos.x, lot.pos.z), view.outline
						),
						"Growth site outside exit"
					)
		else:
			for lot in town.growth_lots:
				lots.append([lot.pos, lot.variant, lot.kind])
		result[town.id] = [variants, town.initial_houses, town.initial_commercial, arrivals, lots]
	return result


func _clear(outline: PackedVector2Array, pose: Transform3D, plan: Rect2) -> void:
	var poly := PackedVector2Array()
	for c: Vector2 in [
		plan.position,
		Vector2(plan.end.x, plan.position.y),
		plan.end,
		Vector2(plan.position.x, plan.end.y)
	]:
		var p := pose * Vector3(c.x, 0, c.y)
		poly.append(Vector2(p.x, p.z))
	check(
		Geometry2D.intersect_polygons(poly, outline).is_empty(),
		"Building clear of exit at %s" % pose.origin
	)
