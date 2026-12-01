extends "res://tests/support/company_snapshot_case.gd"
## A map edit can change a label while a paid sailing is in progress.
## If it removes that service, the original company must remain recoverable.

enum Revision { ORIGINAL, RENAMED_TOWN, REMOVED_ROUTE }


func _initialize() -> void:
	_run.call_deferred()


func _build_map(revision: Revision) -> Simulation:
	var region := TinyRegion.build(3)
	if revision == Revision.RENAMED_TOWN:
		region.map.towns.back().name = "North Harbor"
	elif revision == Revision.REMOVED_ROUTE:
		var retired: MapData.Route = region.map.routes.pop_back()
		for town in region.map.towns:
			for slip in town.slips:
				slip.routes.erase(retired.id)
	var scenario := Scenario.from_network(region.map, ["Paid ferry"], [2, 2, 2])
	scenario.schedules[0].stops = scenario.schedules.back().stops.duplicate()
	scenario.schedules.resize(1)
	scenario.fleet.resize(1)
	var sim := Simulation.new(VehicleFactory.create, true)
	root.add_child(sim)
	sim.setup(region.map, region.terrain, scenario)
	return sim


func _run() -> void:
	var original := _build_map(Revision.ORIGINAL)
	var writer := SaveGame.new()
	writer.remember_region(original)
	_empty_queues(original)
	var ferry := original.ferries[0]
	_enqueue(ferry.here(), 2)
	for step in 8000:
		_step(ferry)
		if ferry.state == Ferry.State.SAILING and ferry.traveled > 30:
			break
	check(
		(
			ferry.state == Ferry.State.SAILING
			and ferry.aboard.size() == 1
			and ferry.aboard[0].fare_paid > 0
		),
		"Start with a paid vehicle aboard the route that the revision removes"
	)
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
