extends "res://tests/rule_test_case.gd"

const Gate = preload("res://scripts/sim/entrance_signal.gd")


func _initialize() -> void:
	_run.call_deferred()


func _check_uphill_selection() -> void:
	for signal_on in [false, true]:
		for uphill in [false, true]:
			var map := MapData.new()
			map.map_seed = 777
			var town := MapData.Town.new()
			town.has_dock = true
			town.name = "Lumber Bay"
			map.towns.append(town)
			var flags := PackedStringArray(["--lumber-queue"])
			if signal_on:
				flags.append("--lumber-signal")
			if uphill:
				flags.append("--lumber-uphill")
			SessionLaunchOptions.new(flags).prepare_terminal_pilot(map)
			check(town.trial_signal == signal_on, "Signal requires its own flag")
			check(town.trial_uphill_queue == uphill, "Uphill requires its own flag")
			check(town.trial_inbound_merge == (uphill or signal_on), "Both pilots reserve entry")


func _run() -> void:
	_check_uphill_selection()
	var sim := Simulation.new(Callable())
	var port := Terminal.new()
	port.sim = sim
	port.town = MapData.Town.new()
	port.town.key = "harbor"
	port.town.trial_queue_following = true
	port.town.trial_signal = true
	var gate := Gate.new(port)
	var lot := port.town.lot_xform()
	var ferry := Ferry.new()
	var second := Ferry.new()
	var departing := Vehicle.new()
	var arriving := Vehicle.new()
	sim.road_traffic.signals[port.town.key] = gate
	var before := lot * Vector3(-3, 0, Gate.STOP - 1)
	var beyond := lot * Vector3(-3, 0, Gate.STOP + 1)
	check(gate.limit(before, 3.) == 3., "Green admits the full step")
	port.unloading_ferry = ferry
	check(gate.limit(before, 3.) == 1., "Stop the nose at the line")
	check(gate.limit(beyond, 3.) == 3., "Already committed traffic can clear")
	check(not gate.can_enter(arriving), "Do not spawn behind a red queue")
	port.unloading_ferry = second
	check(gate.red(), "Another unloading ferry retains the red phase")
	port.unloading_ferry = null
	check(not gate.red(), "Interrupted unloading without traffic releases the line")
	departing.length = 12.
	departing.transform = lot.rotated_local(Vector3.UP, PI)
	departing.position = lot * Vector3(2, 0, Gate.CLEAR - 2)
	departing.drive(PackedVector3Array([lot * Vector3(2, 0, -200)]), departing.finish_road_exit)
	departing.approach(port.town)
	sim.moving_vehicles.append(departing)
	check(Gate.new(port).red(), "Reconstructed phase waits for the last tail")
	departing.road_site = "another"
	check(not gate.red(), "Traffic at another site cannot block this entrance")
	departing.approach(port.town)
	departing.position = lot * Vector3(2, 0, Gate.CLEAR - 8)
	check(not gate.red(), "Tail beyond the conflict area releases arrivals")
	port.town.trial_paired_readers = true
	arriving.entering_lot = true
	arriving.road_site = port.town.key
	arriving.length = 12.
	arriving.transform = lot
	arriving.position = lot * Vector3(-2, 0, Gate.STOP + 5)
	root.add_child(arriving)
	sim.moving_vehicles.append(arriving)
	check(gate.limit(before, 3.) == 1., "Wait while the truck turns across the entrance")
	arriving.position = lot * Vector3(20, 0, Gate.STOP + 9)
	check(gate.limit(before, 3.) == 3., "The next car can enter once the tail clears")
	for node in [departing, arriving, ferry, second, port, sim]:
		node.free()
	finish()
