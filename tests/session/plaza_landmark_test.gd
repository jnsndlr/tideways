extends "res://tests/support/company_snapshot_case.gd"

const Plan = preload("res://scripts/map/terminal_junction.gd")
const Site = preload("res://scripts/sim/town_build_site.gd")
const KIND = MapData.TownLot.Kind


func _initialize() -> void:
	_run.call_deferred()


func _company() -> Simulation:
	var sim := _world()
	var town := sim.map.towns[0]
	town.plaza = Plan.new()
	town.plaza.build_for_town(town)
	var frame: Transform3D = town.plaza.square_frame.affine_inverse()
	# Cordova's centre is paved. Gull Rock's centre is outside but its building isn't.
	for point: Vector3 in [Vector3(12.5, 1, -4.86), Vector3(-8.73, 1, -10.38)]:
		_add(town, frame * point)
	var st := sim.town_growth.state_for_town(town)
	st.pending_milestones.append({"id": "tier_1500", "model": "glass_hall"})
	st.built_commercial = 1000
	st.built_houses = 1000
	return sim


func _add(town: MapData.Town, pos: Vector3) -> void:
	var lot := MapData.TownLot.new()
	lot.kind = KIND.LANDMARK
	lot.pos = pos
	lot.lot_y = pos.y
	town.growth_lots.append(lot)


func _clear_site() -> Simulation:
	var sim := _company()
	var town := sim.map.towns[0]
	_add(town, town.plaza.square_frame.affine_inverse() * Vector3(10, 1, -35))
	return sim


func _check_models() -> void:
	var library := LandmarkMeshes.new()
	for model: String in Site.BOUNDS:
		var mesh := library.mesh_for(model)
		check(mesh != null, "Missing landmark model " + model)
		if mesh:
			var box := mesh.get_aabb()
			var bounds: Rect2 = Site.BOUNDS[model]
			var actual := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
			check(bounds.grow(0.001).encloses(actual), "Update landmark footprint for " + model)


func _run() -> void:
	_check_models()
	var sim := _company()
	var town := sim.map.towns[0]
	var st := sim.town_growth.state_for_town(town)
	town.growth_lots[1].kind = KIND.COMMERCIAL
	sim.town_growth.step(1.0)
	check(st.pending_milestones.size() == 1, "Wait if even the fallback crosses the apron")
	check(not town.growth_lots[0].occupied and not town.growth_lots[1].occupied, "No stale claims")
	_add(town, town.plaza.square_frame.affine_inverse() * Vector3(10, 1, -35))
	town.growth_lots[2].kind = KIND.COMMERCIAL
	sim.town_growth.step(1.0)
	check(
		town.growth_lots[2].occupied and st.pending_milestones.is_empty(),
		"Retry on a free commercial site"
	)
	sim.free()

	sim = _clear_site()
	sim.town_growth.step(1.0)
	check(sim.map.towns[0].growth_lots[2].occupied, "Choose the clear reserved landmark")
	var reopened := CompanySnapshot.restore(_save(sim), _clear_site, VehicleFactory.from_parts)
	check(reopened != null, "Reopen during construction")
	if reopened:
		var lots := reopened.map.towns[0].growth_lots
		check(
			not lots[0].occupied and not lots[1].occupied and lots[2].occupied, "Keep the safe site"
		)
		reopened.town_growth.step(TownGrowth.LANDMARK_BUILD_MINUTES + 1)
		check(lots[2].completed, "Finish on the same lot")
		reopened.free()
	sim.free()

	sim = _clear_site()
	sim.map.towns[0].plaza = null
	sim.town_growth.step(1.0)
	check(sim.map.towns[0].growth_lots[0].occupied, "Default service keeps its first choice")
	sim.free()
	finish()
