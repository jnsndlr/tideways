extends "res://tests/support/company_snapshot_case.gd"
## A company saved with the old right-of-way rules reopens with the current ones.
## Seed 777 holds cars on approaches, at booths and leaving when it is saved.

const LEAD_IN := 4000
const ENOUGH := 3
const FOLLOW := 4500


func _initialize() -> void:
	_run.call_deferred()


func _open_company(arguments: PackedStringArray) -> WorldSession:
	Scenes.launch_options = SessionLaunchOptions.new(arguments)
	RegionEntryState.prepare_sandbox(777)
	var game: WorldSession = load(Scenes.SANDBOX).instantiate()
	root.add_child(game)
	return game


func _run() -> void:
	var launch := Scenes.launch_options
	seed(777)
	Engine.time_scale = 4.
	var game := _open_company(["--old-right-of-way"])
	for town in game.sim.map.dock_towns():
		check(
			not town.trial_inbound_merge and not town.trial_street_entry, "Save under the old rules"
		)
	var arriving := 0
	var leaving := 0
	for tick in LEAD_IN:
		await physics_frame
		arriving = 0
		leaving = 0
		for car: Vehicle in game.sim.traffic.get_children():
			arriving += int(car.entering_lot)
			leaving += int(car.is_leaving_terminal())
		if arriving >= ENOUGH and leaving >= ENOUGH:
			break
	print("Saved with %d arriving and %d leaving" % [arriving, leaving])
	check(arriving >= ENOUGH and leaving >= ENOUGH, "Vehicles on the road in both directions")
	var saved := _save(game.sim)
	check(not saved.is_empty(), "Save company")
	game.free()

	RegionEntryState.pending_save = {"snapshot": saved}
	var reopened := _open_company([])
	check(reopened.sim != null, "Continue under the current rules")
	if reopened.sim:
		var sim := reopened.sim
		check(_same(_save(sim), saved), "Keep every vehicle, fare and reservation")
		var waiting: Array[Vehicle] = []
		for car: Vehicle in sim.traffic.get_children():
			if car.entering_lot:
				check(car.trial_merge, "Arrivals follow the current rules")
				waiting.append(car)
			elif car.is_leaving_terminal():
				waiting.append(car)
		check(waiting.size() == arriving + leaving, "Reopen every moving vehicle")
		for tick in FOLLOW:
			await physics_frame
			waiting = waiting.filter(
				func(car: Variant) -> bool:
					return (
						is_instance_valid(car)
						and not car.is_queued_for_deletion()
						and (car.entering_lot or car.is_leaving_terminal())
					)
			)
			if waiting.is_empty():
				print("All clear after %d steps" % (tick + 1))
				break
		check(waiting.is_empty(), "%d vehicles never finished their drive" % waiting.size())
	reopened.free()
	Scenes.launch_options = launch
	Engine.time_scale = 1.
	finish()


## Rounding in the saved body pitch can differ in its last digit after a reload.
func _same(a: Variant, b: Variant) -> bool:
	if a is Dictionary and b is Dictionary:
		var same: bool = a.size() == b.size()
		for key: Variant in a:
			same = same and b.has(key) and _same(a[key], b[key])
		return same
	if a is Array and b is Array:
		var same: bool = a.size() == b.size()
		for i in mini(a.size(), b.size()):
			same = same and _same(a[i], b[i])
		return same
	if a is float and b is float:
		return absf(a - b) < 1e-6
	return a == b
