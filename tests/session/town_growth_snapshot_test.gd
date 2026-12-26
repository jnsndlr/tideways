extends "res://tests/support/company_snapshot_case.gd"


class StreetBuilder:
	extends WorldBuilder

	# This fixture has no water shader or terrain tiles to refresh.
	func rebuild_terrain(_rect: Rect2i) -> void:
		pass


func _initialize() -> void:
	call_deferred("_run")


func _with_lots() -> Simulation:
	var sim := _world()
	var town := sim.map.towns[0]
	town.community_type = "rural"
	var landmark := MapData.TownLot.new()
	landmark.kind = MapData.TownLot.Kind.LANDMARK
	landmark.pos = Vector3(57, 5, 36)
	for i in 3:
		var lot := MapData.TownLot.new()
		lot.kind = MapData.TownLot.Kind.HOUSE
		lot.pos = Vector3(17.0 * i, 3.0, 21.5)
		town.growth_lots.append(lot)
	town.growth_lots.append(landmark)
	var tower := MapData.TownLot.new()
	tower.kind = MapData.TownLot.Kind.RADIO_TOWER
	tower.pos = Vector3(400, 22, 105)
	sim.map.islands[0].radio_tower_lot = tower
	return sim


func _run() -> void:
	var sim := _with_lots()
	var town := sim.map.towns[0]
	var growth := sim.town_growth
	var st := growth.state_for_town(town)
	sim.research_done.append("test_research")
	st.population_exact = town.population + 0.75
	st.wildlife_photos = 7
	st.stable_days = 6
	st.recreation_bonus = 3.25
	st.built_houses -= 2
	growth.step(1.0)
	check(st.active_builds.size() == 2, "The town starts both house sites")
	if st.active_builds.size() != 2:
		sim.free()
		finish()
		return
	st.active_builds[0].elapsed = st.active_builds[0].duration - 0.5
	growth.step(1.0)
	check(
		growth.completed_builds.size() == 1 and st.active_builds.size() == 1,
		"One house finishes while the next is underway"
	)
	var saved := _save(sim)
	var reopened := CompanySnapshot.restore(saved, _with_lots, VehicleFactory.from_parts)
	check(reopened != null, "Reopen a growing company")
	if reopened != null:
		var restored := reopened.town_growth
		var copy := restored.state_for_town(reopened.map.towns[0])
		check(
			reopened.has_research("test_research") and copy.wildlife_photos == 7,
			"Keep earned research and town bonuses"
		)
		check(
			copy.built_houses == st.built_houses and restored.completed_builds.size() == 1,
			"Keep the completed house once"
		)
		check(
			copy.active_builds.size() == 1 and copy.active_builds[0].id == st.active_builds[0].id,
			"Rebind the existing in-flight job"
		)
		check(
			copy.active_builds[0].lot == reopened.map.towns[0].growth_lots[1],
			"Resolve the restored site in the rebuilt map"
		)
		var view := TownConstruction.new()
		root.add_child(view)
		view.setup(reopened, null)
		check(view._active.has(copy.active_builds[0].id), "Reattach the visible construction stage")
		view.free()
		for delta: float in [1.5, 14, 240]:
			growth.step(delta)
			restored.step(delta)
		var baseline := TownGrowthSnapshot.capture(sim)
		var actual := TownGrowthSnapshot.capture(reopened)
		check(
			(
				is_equal_approx(copy.population_exact, st.population_exact)
				and copy.built_houses == st.built_houses
			),
			"Continue fractional growth and complete the next house once"
		)
		check(
			actual.jobs == baseline.jobs and actual.next_job == baseline.next_job,
			"Matching construction history and next job identity"
		)
		reopened.free()
	for key in ["next_job", "metrics_elapsed", "observatory", "towns", "jobs", "research"]:
		var broken := saved.duplicate(true)
		broken.progression.erase(key)
		check(
			CompanySnapshot.restore(broken, _with_lots, VehicleFactory.from_parts) == null,
			"Reject missing " + key
		)
	var duplicate := saved.duplicate(true)
	duplicate.progression.jobs.append(duplicate.progression.jobs[0])
	check(
		CompanySnapshot.restore(duplicate, _with_lots, VehicleFactory.from_parts) == null,
		"Reject two jobs for one occupied site"
	)
	var damaged := saved.duplicate(true)
	damaged.progression.jobs[0].site = "missing pad"
	check(
		CompanySnapshot.restore(damaged, _with_lots, VehicleFactory.from_parts) == null,
		"Reject a missing regenerated site"
	)
	_check_street_migration(saved, town)
	var older := saved.duplicate(true)
	older.version = 2
	older.erase("captains")
	older.erase("sold_opening")
	older.erase("sale_tows")
	older.erase("progression")
	var legacy := CompanySnapshot.restore(older, _with_lots, VehicleFactory.from_parts)
	check(legacy != null, "Older snapshots load their regenerated town defaults")
	if legacy != null:
		check(legacy.research_done.is_empty(), "Older snapshots have the initial research state")
		legacy.free()
	sim.free()
	_check_landmarks()
	_check_opening_store()
	_check_old_store_job()
	_check_road_history()
	_check_big_box()
	finish()


func _check_street_migration(saved: Dictionary, town: MapData.Town) -> void:
	var legacy := saved.duplicate(true)
	var progression: Dictionary = legacy.progression
	progression.erase("street_layout_version")
	progression.towns[town.key].milestones.append("airfield_4000")
	progression.towns[town.key].pending.append("airfield_4000")
	# The displaced, completed house is closest to the active job's exact site.
	var jobs: Array = progression.jobs
	var exact: String = jobs[1].site
	var coords := exact.split("/")
	jobs[0].site = "%s/%d/%s" % [coords[0], coords[1].to_int() + 1, coords[2]]
	var input := legacy.duplicate(true)
	var reopened := CompanySnapshot.restore(legacy, _with_lots, VehicleFactory.from_parts)
	check(reopened != null, "Older construction reopens on the new streets")
	check(legacy == input, "Loading never rewrites the source save")
	if reopened == null:
		return
	var next := CompanySnapshot.capture(reopened)
	var migrated: Array = JSON.parse_string(JSON.stringify(next.progression.jobs))
	check(migrated[1] == jobs[1], "Reserve the active project's exact site and saved progress")
	var expected: Dictionary = jobs[0].duplicate()
	expected.site = migrated[0].site
	check(
		migrated[0] == expected and expected.site == "0/3400/2150",
		"Relocate only the completed project's site"
	)
	check(
		next.progression.towns[town.key].pending.count("airfield_4000") == 0,
		"A retired reward is never queued again"
	)
	var again := CompanySnapshot.restore(next, _with_lots, VehicleFactory.from_parts)
	check(again != null, "The migrated save reopens a second time")
	if again != null:
		check(
			CompanySnapshot.capture(again).progression == next.progression,
			"A second restore leaves every site and reward unchanged"
		)
		again.free()
	reopened.free()
	var invalid := legacy.duplicate(true)
	invalid.progression.jobs[0].site = "0/xyz/1"
	check(
		CompanySnapshot.restore(invalid, _with_lots, VehicleFactory.from_parts) == null,
		"Reject malformed legacy coordinates"
	)


func _check_landmarks() -> void:
	var sim := _with_lots()
	var town := sim.map.towns[0]
	var island := sim.map.island_of(town)
	island.inhabited = true
	island.is_mainland = false
	island.radio_tower_built = false
	var growth := sim.town_growth
	var st := growth.state_for_town(town)
	st.population_exact = 6010.5
	growth.dev_max_builds = 0  # (no free crews, so the milestone stays queued to save)
	growth.step(1.0)
	check(
		growth.observatory_claimed_town == town.id and not st.pending_milestones.is_empty(),
		"Save the unique observatory claim and pending milestone queue"
	)
	check(growth.island_builds.has(island.id), "Crossing 6,000 residents starts a radio tower")
	var saved := _save(sim)
	var reopened := CompanySnapshot.restore(saved, _with_lots, VehicleFactory.from_parts)
	check(reopened != null, "Restore pending and in-flight landmarks")
	if reopened != null:
		var restored := reopened.town_growth
		var copied := restored.state_of(town.id)
		check(
			(
				restored.observatory_claimed_town == town.id
				and copied.pending_milestones == st.pending_milestones
			),
			"Preserve the town that claimed the observatory and landmark order"
		)
		check(
			(
				restored.island_builds.has(island.id)
				and reopened.map.islands[island.id].radio_tower_built
			),
			"Keep the in-flight radio tower and island bonus"
		)
		var advance := TownGrowth.LANDMARK_BUILD_MINUTES + 1
		growth.step(advance)
		restored.step(advance)
		check(
			(
				restored.island_builds.is_empty()
				and restored.completed_builds.size() == growth.completed_builds.size()
			),
			"Complete the restored radio tower just once"
		)
		check(
			copied.milestone_growth_bonus == st.milestone_growth_bonus,
			"Restoration never awards the tower twice"
		)
		reopened.free()
	sim.free()


func _with_store_site() -> Simulation:
	var sim := _world()
	var lot := MapData.TownLot.new()
	lot.kind = MapData.TownLot.Kind.BIG_BOX
	lot.pos = Vector3(37, 3, 84)
	sim.map.towns[0].growth_lots.append(lot)
	return sim


func _check_big_box() -> void:
	var sim := _with_store_site()
	sim.town_growth.step(1.0)
	var builds := sim.town_growth.state_for_town(sim.map.towns[0]).active_builds
	check(
		builds.size() == 1 and builds[0].kind == MapData.TownLot.Kind.BIG_BOX,
		"Start store construction"
	)
	if builds.size() == 1:
		for minutes: float in [1.5, TownGrowth.BIG_BOX_BUILD_MINUTES]:
			sim.town_growth.step(minutes)
			var saved := _save(sim)
			var copy := CompanySnapshot.restore(saved, _with_store_site, VehicleFactory.from_parts)
			check(copy != null, "Reopen active and completed store construction")
			if copy:
				check(
					TownBuildSnapshot.capture(copy) == TownBuildSnapshot.capture(sim),
					"Keep the store site and construction progress"
				)
				copy.free()
			saved.progression.jobs[0].kind = MapData.TownLot.Kind.size()
			check(
				CompanySnapshot.restore(saved, _with_store_site, VehicleFactory.from_parts) == null,
				"Reject unknown construction kinds"
			)
	sim.free()


func _with_opening_store() -> Simulation:
	var sim := _with_store_site()
	var town := sim.map.towns[0]
	var lot := town.growth_lots.back() as MapData.TownLot
	lot.street = 0
	town.complete_lot(lot)
	sim.town_growth.setup(sim)
	return sim


func _check_opening_store() -> void:
	var sim := _with_opening_store()
	var copy := CompanySnapshot.restore(_save(sim), _with_opening_store, VehicleFactory.from_parts)
	check(copy != null, "Reopen a store present before any construction")
	if copy:
		var town := copy.map.towns[0]
		check(town.growth_lots.back().occupied, "Continue preserves the opening store")
		copy.town_growth.step(1.0)
		check(TownBuildSnapshot.capture(copy).is_empty(), "Never start a second store on that site")
		copy.free()
	sim.free()


func _street_company() -> Simulation:
	var sim := _with_store_site()
	var town := sim.map.towns[0]
	var square := town.road_main_a[-1]
	var end := square - town.dock_dir * 70.0
	var plan := StreetPlan.new()
	plan.nodes = PackedVector3Array([square, end])
	plan.edges.append({a = 0, b = 1, pts = plan.nodes, zone = StreetPlan.Zone.OUTER})
	town.street_plan = plan
	town.street_lots[0] = 2
	var store := town.growth_lots.back() as MapData.TownLot
	store.street = 0
	store.model = "hearth_and_home"
	store.store_drive = PackedVector3Array([square, end, end + town.lateral() * 48.0])
	var house := MapData.TownLot.new()
	house.street = 0
	house.pos = end - town.lateral() * 20.0
	town.growth_lots.append(house)
	sim.town_growth.state_for_town(town).built_houses -= 1
	return sim


func _roads(sim: Simulation) -> Array:
	var town := sim.map.towns[0]
	var probe := preload("res://tests/traffic/town_layout_records.gd").RecordingTerminal.new()
	probe.setup(sim, town)
	var paths := probe.approaches()
	probe.free()
	var sites := []
	for lot in town.growth_lots:
		sites.append([lot.occupied, lot.completed])
	return [sites, town.street_built.duplicate(), town.street_pinned.duplicate(), paths]


func _trip(sim: Simulation) -> Array:
	var terminal: Terminal = sim.terminals[0]
	var before := sim.traffic.get_child_count()
	var start := 480 * Simulation.ARRIVAL_TICKS_PER_MINUTE
	for tick in range(start, start + 20 * Simulation.ARRIVAL_TICKS_PER_MINUTE):
		terminal.advance_arrivals(tick)
		if sim.traffic.get_child_count() > before:
			var car := sim.traffic.get_child(before) as Vehicle
			return [tick, car.dest, car.path]
	check(false, "Expected a seeded road arrival")
	return []


func _check_road_history() -> void:
	var live := _street_company()
	var bare := _street_company()
	var view := TownConstruction.new()
	live.add_child(view)
	view.setup(live, StreetBuilder.new(live.map, live.terrain))
	var town := live.map.towns[0]
	var baseline := _roads(live)
	for sim: Simulation in [live, bare]:
		sim.town_growth.step(1.0)
		sim.terminals[0].refresh_road_paths()
	check(_roads(live)[3] == baseline[3], "A reserved store contributes no driveway")
	for sim: Simulation in [live, bare]:
		sim.town_growth.step(TownGrowth.HOUSE_BUILD_MINUTES)
	var first := _roads(live)
	check(first == _roads(bare), "First house opens the same street without drawing")
	check(first[1] == {0: 1} and first[2].is_empty(), "Only the house counts")
	check(first[3] != baseline[3], "House opens its street")
	var active := CompanySnapshot.restore(_save(live), _street_company, VehicleFactory.from_parts)
	check(active != null and _roads(active) == first, "Reopen before the shop opens")
	for sim: Simulation in [live, bare, active]:
		if sim:
			sim.town_growth.step(TownGrowth.BIG_BOX_BUILD_MINUTES)
	var opened := _roads(live)
	check(town.street_built == {0: 2} and town.street_pinned == {0: true}, "Store paves the street")
	check(opened[3][1].size() == first[3][1].size() + 1, "One new store driveway")
	var jobs := TownBuildSnapshot.capture(live)
	check(not TownBuildSnapshot.restore(jobs + jobs, live), "Reject duplicate sites")
	check(_roads(live) == opened and TownBuildSnapshot.capture(live) == jobs, "Reject atomically")
	var saved := _save(live)
	var trip := _trip(live)
	for sim: Simulation in [bare, active]:
		if sim:
			check(_roads(sim) == opened and _trip(sim) == trip, "Same completed streets and trip")
			sim.free()
	for i in 2:
		var copy := CompanySnapshot.restore(saved, _street_company, VehicleFactory.from_parts)
		check(copy != null, "Reopen completed street %d" % i)
		if copy:
			saved = _save(copy)
			check(_roads(copy) == opened and _trip(copy) == trip, "Stable approaches and next trip")
			copy.free()
	live.free()


func _check_old_store_job() -> void:
	# Older Continue cleared the store, then queued a second copy on the same pad.
	var sim := _with_store_site()
	sim.town_growth.step(1.0)
	for completed in [false, true]:
		if completed:
			sim.town_growth.step(TownGrowth.BIG_BOX_BUILD_MINUTES)
		var saved := _save(sim)
		check(saved.progression.jobs.size() == 1, "One redundant store record")
		var corrupt := saved.duplicate(true)
		corrupt.progression.jobs.append(corrupt.progression.jobs[0])
		check(
			(
				CompanySnapshot.restore(corrupt, _with_opening_store, VehicleFactory.from_parts)
				== null
			),
			"Still reject duplicate history on an opening pad"
		)
		var copy := CompanySnapshot.restore(saved, _with_opening_store, VehicleFactory.from_parts)
		check(copy != null, "Recover a company with an already standing store")
		if copy:
			copy.town_growth.step(1.0)
			check(TownBuildSnapshot.capture(copy).is_empty(), "Keep the store only once")
			check(copy.map.towns[0].street_built == {0: 1}, "Never count the same frontage twice")
			copy.free()
	sim.free()
