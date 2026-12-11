extends "res://tests/support/company_snapshot_case.gd"
## A map edit can change a label while a paid sailing is in progress.
## If it removes that service, the original company must remain recoverable.

enum Revision { ORIGINAL, RENAMED_TOWN, REMOVED_ROUTE, PAID_SITE, FREE_SITE }


func _initialize() -> void:
	_run.call_deferred()


func _build_map(revision: Revision, saved := {}) -> Simulation:
	var region := TinyRegion.build(3)
	if revision == Revision.RENAMED_TOWN:
		region.map.towns.back().name = "North Harbor"
	elif revision == Revision.REMOVED_ROUTE:
		var retired: MapData.Route = region.map.routes.pop_back()
		for town in region.map.towns:
			for slip in town.slips:
				slip.routes.erase(retired.id)
	if revision in [Revision.PAID_SITE, Revision.FREE_SITE]:
		var site := region.map.towns[2]
		site.site = 0
		region.map.island_of(site).dock_sites.append(MapData.DockSite.new())
		site.built = revision == Revision.FREE_SITE
		site.open_lanes = 0 if site.built else MapData.Town.PURCHASED_SITE_LANES
	var scenario := Scenario.from_network(region.map, ["Paid ferry"], [2, 2, 2])
	if revision in [Revision.PAID_SITE, Revision.FREE_SITE]:
		scenario.cash = 10000000
	else:
		scenario.schedules[0].stops = scenario.schedules.back().stops.duplicate()
	scenario.schedules.resize(1)
	scenario.fleet.resize(1)
	if (
		not saved.is_empty()
		and not DockSiteSnapshot.prepare_authored_opening(saved, region.map, scenario)
	):
		return null
	var sim := Simulation.new(VehicleFactory.create, true)
	root.add_child(sim)
	sim.setup(region.map, region.terrain, scenario)
	return sim


func _run() -> void:
	var original := _build_map(Revision.ORIGINAL)
	var writer := SaveGame.new()
	writer.remember_region(original)
	_start_paid_crossing(original)
	var folder := "user://map-revision-%d" % OS.get_process_id()
	DirAccess.make_dir_absolute(folder)
	var previous := SaveGame._path
	SaveGame._path = folder.path_join("company.json")
	if writer.save_company(original, "", "Map revision", false) == OK:
		_check_revisions(CompanySaveSlot.new(SaveGame._path), original)
	else:
		check(false, "Write the paid crossing before changing the map")
	SaveGame._path = previous
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))
	DirAccess.remove_absolute(folder)
	original.free()
	_check_changed_opening()
	finish()


func _check_revisions(slot: CompanySaveSlot, original: Simulation) -> void:
	var record := slot.read_for_continue()
	if record.is_empty():
		check(false, "Read the original company envelope")
		return
	var renamed := CompanySnapshot.restore(
		record.snapshot, _build_map.bind(Revision.RENAMED_TOWN), VehicleFactory.from_parts
	)
	check(renamed != null, "Stable identities survive a town label change")
	if renamed:
		check(_save(renamed) == _save(original), "Restore the whole company after a rename")
		renamed.free()
		check(slot.finish_load(record._source, record._digest, true) == OK, "Confirm the company")
	var missing := CompanySnapshot.restore(
		record.snapshot, _build_map.bind(Revision.REMOVED_ROUTE), VehicleFactory.from_parts
	)
	check(missing == null, "An absent paid route cannot produce a partial company")
	if missing:
		missing.free()
	check(
		slot.finish_load(record._source, record._digest, false) == OK, "Preserve the rejected save"
	)
	for file in [slot.path, slot.path + ".confirmed", slot.path + ".rejected-" + record._digest]:
		check(FileAccess.get_sha256(file) == record._digest, "Keep the exact saved bytes")
	var retry := slot.read_for_continue()
	if retry.is_empty():
		check(false, "Keep the company available when its map is restored")
		return
	var restored := CompanySnapshot.restore(
		retry.snapshot, _build_map.bind(Revision.ORIGINAL), VehicleFactory.from_parts
	)
	check(restored != null, "Reinstating the original map reopens the company")
	if restored:
		check(_save(restored) == _save(original), "Recover assets, paid cargo, ledger and voyage")
		restored.free()


func _check_changed_opening() -> void:
	var original := _build_map(Revision.PAID_SITE)
	var town := original.map.towns[2]
	_start_paid_crossing(original)
	var unowned := _save(original)
	check(original.buy_dock(town), "Purchase the original site")
	original._advance_docks(72.5)
	var pending := _save(original)
	original._advance_docks(1000.0)
	var owned := _save(original)
	original.free()
	for saved: Dictionary in [unowned, pending, owned]:
		var restored := _reopen_site(saved)
		check(restored != null, "Reopen the older company on the newly free map")
		if restored == null:
			continue
		check(
			_save(restored) == saved, "Preserve queues, paid traffic, voyage, site timer and ledger"
		)
		var site := restored.map.towns[town.id]
		if not saved.docks.sites.has(town.key):
			check(
				restored.buy_dock(site) and not restored.buy_dock(site),
				"Previously unowned site still sells once"
			)
		elif saved.docks.sites[town.key] > 0:
			check(not restored.buy_dock(site), "Unfinished construction is already paid")
			check(
				site.open_lanes == MapData.Town.PURCHASED_SITE_LANES,
				"Keep the paid site’s initial lanes"
			)
			var openings: Array[int] = []
			restored.terminal_opened.connect(func(term: Terminal): openings.append(term.town.id))
			restored._advance_docks(647.25)
			check(
				openings.is_empty() and is_equal_approx(restored.dock_building(site), 0.25),
				"Wait the saved remaining time"
			)
			restored._advance_docks(0.25)
			restored._advance_docks(720.0)
			check(openings == [site.id] and not restored.buy_dock(site), "Complete exactly once")
			check(
				_save(restored).ledger == owned.ledger, "Finishing the dock makes no second charge"
			)
		restored.free()
	var damaged := owned.duplicate(true)
	damaged.terminals.erase(town.key)
	var rejected := _reopen_site(damaged)
	check(rejected == null, "Reject an open dock with a missing terminal record")
	if rejected:
		rejected.free()
	var fresh := _build_map(Revision.FREE_SITE)
	var free_site := fresh.map.towns[town.id]
	check(
		(
			fresh.terminals.has(free_site.id)
			and free_site.open_lanes == 0
			and not fresh.buy_dock(free_site)
		),
		"A new company after Continue receives the free terminal and its full lot"
	)
	fresh.free()


func _reopen_site(saved: Dictionary) -> Simulation:
	return CompanySnapshot.restore(
		saved, _build_map.bind(Revision.FREE_SITE, saved), VehicleFactory.from_parts
	)


func _start_paid_crossing(original: Simulation) -> void:
	_empty_queues(original)
	var ferry := original.ferries[0]
	_enqueue(ferry.here(), 2)
	for step in 8000:
		_step(ferry)
		if ferry.state == FerryVoyage.State.SAILING and ferry.traveled > 30:
			break
	check(
		(
			ferry.state == FerryVoyage.State.SAILING
			and ferry.aboard.size() == 1
			and ferry.aboard[0].fare_paid > 0
		),
		"Keep a paid vehicle on the crossing"
	)
