extends "res://tests/support/company_snapshot_case.gd"

var _bramble := false


## Exercise actual scene startup twice, including reader alignment before construction.
func _initialize() -> void:
	_bramble = "--seed=123" in OS.get_cmdline_user_args()
	_run.call_deferred()


func _open_company() -> WorldSession:
	RegionEntryState.prepare_sandbox(123 if _bramble else 42)
	var game: WorldSession = load(Scenes.SANDBOX).instantiate()
	root.add_child(game)
	game.process_mode = Node.PROCESS_MODE_DISABLED
	return game


func _port(sim: Simulation) -> Terminal:
	var town := "Bramble Bay" if _bramble else "Orca Point"
	for term: Terminal in sim.terminals.values():
		if term.town.name == town:
			return term
	return null


func _run() -> void:
	var game := _open_company()
	var sim := game.sim
	var port := _port(sim)
	if not port or not port.town.plaza:
		check(false, "Expected an uphill terminal with the pilot enabled")
		game.free()
		finish()
		return
	print("Checking uphill Continue at ", port.town.name)
	var plan = port.town.plaza
	var readers: PackedFloat32Array = plan.gates.duplicate()
	var shape: Array = plan.apron.rows.duplicate()
	var paths := port.admissions.paths.duplicate(true)
	var alt := port.admissions.rigid.duplicate(true)
	var capacity := port.capacity()
	var cash := sim.available_cash
	check(not alt.is_empty(), "separate rigid approaches")
	_empty_queues(sim)
	check(port.buy_holding_lane(), "buy lane")
	port.advance_service(1.)
	check(port.staging_lanes.size() == 2, "two closed")
	var saved := _save(sim)
	check(not saved.is_empty(), "save company")
	port.advance_service(Terminal.BUILD_MINUTES / Units.MINUTES_PER_SECOND + 1.)
	var result := _save(sim)
	game.free()
	RegionEntryState.pending_save = {"snapshot": saved}
	var reopened := _open_company()
	if not reopened.sim:
		check(false, "scene Continue")
	else:
		var restored := _port(reopened.sim)
		check(restored.town.plaza.gates == readers, "aligned readers")
		check(
			restored.capacity() == capacity - 2 * restored.slots_per_lane,
			"capacity during construction"
		)
		check(restored.town.plaza.apron.rows == shape, "pavement")
		check(restored.admissions.paths == paths, "paths")
		check(restored.admissions.rigid == alt, "alternatives")
		check(_save(reopened.sim) == saved, "identical company")
		restored.advance_service(Terminal.BUILD_MINUTES / Units.MINUTES_PER_SECOND + 1.)
		check(restored.capacity() == capacity + restored.slots_per_lane, "new lane")
		check(restored.sim.available_cash == cash - 2500, "one charge")
		check(_save(reopened.sim) == result, "same finish")
	reopened.free()
	finish()
