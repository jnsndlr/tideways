extends "res://tests/support/company_snapshot_case.gd"
## Extra departures at East Landing cannot change the road home at West Landing.


func _initialize() -> void:
	run.call_deferred()


func network(local_exits := true) -> Simulation:
	var region := TinyRegion.build()
	for town in region.map.dock_towns():
		var square := town.road_main_a[-1]
		for side in [Vector3.LEFT, Vector3.RIGHT]:
			town.road_cross.append(PackedVector3Array([square, square + side * 50.]))
	if local_exits:
		SessionLaunchOptions.new(["--local-exits"]).prepare_terminal_pilot(region.map)
	return region.start(root)


func run() -> void:
	var a := network()
	var b := network()
	var west: Terminal = a.terminals[0]
	var east: Terminal = a.terminals[1]
	var control: Terminal = b.terminals[0]
	var initial := a.rng.state
	var routes: Array[PackedVector3Array] = []
	for i in 17:
		east.exit_path(0)
		var route := west.exit_path(0)
		check(route == control.exit_path(0), "Unrelated exit leaves route intact")
		if not routes.has(route):
			routes.append(route)
	check(routes.size() > 1, "Exercise more than one exit")
	check(a.rng.state == initial, "No draw from the service stream")
	var saved := _save(a)
	var copy := CompanySnapshot.restore(saved, network, VehicleFactory.from_parts)
	check(copy != null, "Open with both streams intact")
	if copy:
		for i in 16:
			for port: Terminal in [west, east]:
				check(
					port.exit_path(0) == copy.terminals[port.town.id].exit_path(0),
					"Same road after Continue"
				)
		copy.free()
	var corrupt: Dictionary = saved.clock.duplicate(true)
	corrupt.exit_states[east.town.key] = "invalid"
	var before := CompanyClockSnapshot.capture(a)
	check(not CompanyClockSnapshot.restore(corrupt, a), "Reject malformed sequence")
	check(CompanyClockSnapshot.capture(a) == before, "No partial restore")
	var ordinary := network(false)
	var state := ordinary.rng.state
	ordinary.terminals[0].exit_path(0)
	check(
		(
			state != ordinary.rng.state
			and not CompanyClockSnapshot.capture(ordinary).has("exit_states")
		),
		"Default keeps the existing stream and save"
	)
	ordinary.free()
	a.free()
	b.free()
	finish()
