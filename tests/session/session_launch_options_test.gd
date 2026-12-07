extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var default_launch := SessionLaunchOptions.new([])
	var positional := SessionLaunchOptions.new(["input"])
	var sandbox := SessionLaunchOptions.new(
		["input", "--main=1", "--seed=7", "--seed=123", "--shot=a=b.png", "--time="]
	)
	var expected := {"main": "1", "seed": "123", "shot": "a=b.png", "time": ""}
	var authored := SessionLaunchOptions.new(["--scenario=opening", "--main", "--full-network"])
	if (
		default_launch.entry != SessionLaunchOptions.Entry.MENU
		or not default_launch.values.is_empty()
	):
		push_error("A normal launch should show the menu")
	elif positional.entry != SessionLaunchOptions.Entry.SANDBOX:
		push_error("A positional argument should still skip the menu")
	elif sandbox.entry != SessionLaunchOptions.Entry.SANDBOX or sandbox.values != expected:
		push_error("Sandbox must preserve assigned values and select the last repeated option")
	elif (
		authored.entry != SessionLaunchOptions.Entry.MAIN_MAP
		or authored.values != {"main": "1", "scenario": "opening", "full-network": "1"}
	):
		push_error("The exact --main switch should open the authored map with its scenario options")
	elif not authored.values.is_read_only():
		push_error("One session must not be able to change the next session's launch options")
	elif not _sandbox_seed_used_once(sandbox):
		push_error("One generated entry must not replace the explicit seed for later launches")
	elif not _check_simulation_options():
		push_error("Ferry sizes or rough landing overrides leaked between company sessions")
	else:
		print("TEST PASSED")
		quit(0)
		return
	quit(1)


func _sandbox_seed_used_once(launch: SessionLaunchOptions) -> bool:
	RegionEntryState.prepare_sandbox(0)
	return (
		RegionEntryState.take_sandbox_seed(launch.values) == 0
		and RegionEntryState.take_sandbox_seed(launch.values) == 123
		and RegionEntryState.take_sandbox_seed(launch.values) == 123
	)


func _check_simulation_options() -> bool:
	var normal := SessionLaunchOptions.new([])
	var forced := SessionLaunchOptions.new(
		["--ferry-sizes=2", "--ferry-sizes=0,9", "--rough-landings"]
	)
	if (
		forced.simulation.ferry_sizes != [1, FerryClass.MAX_SIZE]
		or not forced.simulation.rough_landings
	):
		return false
	if normal.simulation.rough_landings or not normal.simulation.ferry_sizes.is_empty():
		return false
	var region := TinyRegion.build(3)
	var actual: Array = []
	for options in [normal, forced, normal]:
		var sim := Simulation.new(
			VehicleFactory.create, true, true, Passenger.create, options.simulation
		)
		root.add_child(sim)
		sim.setup(region.map, region.terrain)
		var sizes: Array[int] = []
		for ferry in sim.ferries:
			sizes.append(ferry.fc.size)
		actual.append(sizes)
		sim.free()
	return (
		actual[0] == actual[2]
		and actual[1] == [1, FerryClass.MAX_SIZE, 1]
		and actual[0] != actual[1]
	)
