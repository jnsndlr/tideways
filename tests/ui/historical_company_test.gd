extends "res://tests/support/ui_test_driver.gd"
## Player-slot fixture written by the normal opening Save on 496e79c.
## The first bill carries the pay and fuel already owed in the file, then the rest of
## the crossing at the wage and economy of the captain who takes over from the old one.

const FIXTURE := "res://tests/fixtures/company/opening-496e79c.json"
var _checkpoint: Dictionary
var _matched := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1366, 1024)
	var folder := "user://historical-company-%d" % OS.get_process_id()
	DirAccess.make_dir_absolute(folder)
	SaveGame._path = folder.path_join("company.json")
	var bytes := FileAccess.get_file_as_string(FIXTURE)
	_checkpoint = JSON.parse_string(bytes).snapshot
	var ok := SavedText.replace(SaveGame._path, bytes) == OK
	if ok:
		node_added.connect(_watch)
		change_scene_to_file(Scenes.MENU)
		await scene_changed
		ok = await enter_game("Continue", Scenes.MAIN_MAP) and _matched
	if ok:
		var session := current_scene as WorldSession
		session.sim.process_mode = Node.PROCESS_MODE_INHERIT
		ok = await _receipts(session.sim)
		if ok:
			ok = await _continue_paid_boarding(session)
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))
	DirAccess.remove_absolute(folder)
	SaveGame._path = SaveGame.PATH
	if ok:
		print("TEST PASSED")
	else:
		fail("Historical company or its next receipt changed")
	quit(0 if ok else 1)


func _watch(node: Node) -> void:
	if node is WorldSession:
		node.world_ready.connect(_before_first_tick.bind(node), CONNECT_ONE_SHOT)


func _before_first_tick(session: WorldSession) -> void:
	var sim := session.sim
	sim.process_mode = Node.PROCESS_MODE_DISABLED
	session.hud.set_speed(2)
	var live: Dictionary = JSON.parse_string(
		JSON.stringify(CompanySnapshot.capture(sim), "", true, true)
	)
	var voyage: Dictionary = live.voyages["hull-0"]
	var saved: Dictionary = _checkpoint.voyages["hull-0"]
	# The file predates the hiring pool: its captain comes back under a new name.
	var service: Dictionary = saved.service.duplicate()
	for key in ["captain", "next_captain"]:
		service[key] = CaptainPoolSnapshot.RENAMED.get(service[key], service[key])
	_matched = (
		live.ledger == _checkpoint.ledger
		and live.clock == _checkpoint.clock
		and voyage.service == service
		and voyage.distance == saved.distance
		and voyage.vehicles == saved.vehicles
		and voyage.passengers == saved.passengers
	)


func _receipts(sim: Simulation) -> bool:
	var original: Dictionary = _checkpoint.ledger
	var first := false
	var deadline := Time.get_ticks_msec() + 90000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var ledger := sim.ledger
		if not first and ledger.today != original.today:
			if (
				roundi((ledger.today.crew - original.today.crew) * 100) != 4421
				or roundi((ledger.today.fuel - original.today.fuel) * 100) != 7516
			):
				return false
			first = true
		if ledger.revenue_total != original.revenue_total:
			return (
				first
				and roundi((ledger.revenue_total - original.revenue_total) * 100) == 600
				and ledger.cars_total == original.cars_total
				and ledger.passengers_total == original.passengers_total + 1
			)
	return false


## Save between dispatch and parking, while the follower still has a live leader.
func _continue_paid_boarding(session: WorldSession) -> bool:
	var ferry := session.sim.ferries[0]
	var deadline := Time.get_ticks_msec() + 90000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var car := ferry.dock_service.dispatch_leader
		if ferry.state != FerryVoyage.State.LOADING or not is_instance_valid(car):
			continue
		if car.path.is_empty() or not is_instance_valid(car.leader):
			continue
		if session.save_company() != OK:
			return fail("Could not save the paid boarding vehicle")
		_checkpoint = SaveGame.read().snapshot
		var entries: Array = _checkpoint.voyages[ferry.fleet_key].vehicles
		for entry: Dictionary in entries:
			if entry.last_sent and entry.has("boarding") and entry.boarding.leader >= 0:
				_matched = false
				change_scene_to_file(Scenes.MENU)
				await scene_changed
				if not await enter_game("Continue", Scenes.MAIN_MAP) or not _matched:
					return false
				return await _finish_paid_boarding(current_scene.sim, entries)
	return fail("No paid boarding vehicle with a saved leader")


## Check the first resumed parking against the receipts of this single-ferry
## company. Other vehicles can legitimately pay while the follower drives on.
func _finish_paid_boarding(sim: Simulation, saved: Array) -> bool:
	var ferry := sim.ferries[0]
	var follower := ferry.dock_service.dispatch_leader
	if not is_instance_valid(follower) or not is_instance_valid(follower.leader):
		return fail("Continue did not reconnect the paid follower")
	var paid_slots := {}
	for entry: Dictionary in saved:
		paid_slots[int(entry.slot)] = true
	var cars := sim.ledger.cars_total
	var fares := sim.ledger.revenue_total
	sim.process_mode = Node.PROCESS_MODE_INHERIT
	var deadline := Time.get_ticks_msec() + 90000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not ferry.aboard.has(follower):
			continue
		var manifest: Variant = FerryVehicleManifest.capture(ferry)
		if not manifest is Array:
			return fail("Could not read the manifest after the restored vehicle parked")
		for entry: Dictionary in manifest:
			if not paid_slots.has(int(entry.slot)):
				cars += 1
				fares += entry.fare_paid
		return (
			(sim.ledger.cars_total == cars and sim.ledger.revenue_total == fares)
			or fail("Parking the restored follower changed receipts beyond the new bookings")
		)
	return fail("The paid vehicle did not finish boarding after Continue")
