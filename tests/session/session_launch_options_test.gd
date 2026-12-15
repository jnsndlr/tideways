extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var default_launch := SessionLaunchOptions.new([])
	var positional := SessionLaunchOptions.new(
		["input", "--classic-ferry", "--main=1", "--bench=1"]
	)
	var sandbox := SessionLaunchOptions.new(
		["input", "--main=1", "--seed=7", "--seed=123", "--shot=a=b.png", "--time="]
	)
	var expected := {"main": "1", "seed": "123", "shot": "a=b.png", "time": ""}
	var authored := SessionLaunchOptions.new(["--scenario=opening", "--full-network", "--seed=7"])
	if (
		default_launch.take_initial_entry() != SessionLaunchOptions.Entry.MENU
		or not default_launch.values.is_empty()
	):
		push_error("A normal launch should show the menu")
	elif positional.take_initial_entry() != SessionLaunchOptions.Entry.MENU:
		push_error("Positional, art and diagnostic arguments should leave the menu open")
	elif (
		sandbox.take_initial_entry() != SessionLaunchOptions.Entry.SANDBOX
		or sandbox.values != expected
	):
		push_error("Sandbox must preserve assigned values and select the last repeated option")
	elif (
		authored.take_initial_entry() != SessionLaunchOptions.Entry.MAIN_MAP
		or authored.values != {"scenario": "opening", "full-network": "1", "seed": "7"}
	):
		push_error("An authored scenario should open its map even when a seed follows")
	elif sandbox.take_initial_entry() != SessionLaunchOptions.Entry.MENU:
		push_error("A consumed seed should leave the menu open on return")
	elif (
		SessionLaunchOptions.new(["--seed=7", "--main"]).take_initial_entry()
		!= SessionLaunchOptions.Entry.MAIN_MAP
	):
		push_error("The exact --main switch should open the authored map")
	elif not authored.values.is_read_only():
		push_error("One session must not be able to change the next session's launch options")
	elif not _sandbox_seed_used_once(sandbox):
		push_error("One generated entry must not replace the explicit seed for later launches")
	elif not _check_audio():
		push_error("Only development runs without an exact listening opt-in should be muted")
	elif not _check_model_selection():
		push_error("Model selection leaked between configurations or changed launch flag semantics")
	elif not _check_simulation_options():
		push_error("Ferry sizes or rough landing overrides leaked between company sessions")
	else:
		print("TEST PASSED")
		quit(0)
		return
	quit(1)


func _check_audio() -> bool:
	var normal := SessionLaunchOptions.new([])
	var listening := SessionLaunchOptions.new(["--with-audio"])
	return (
		normal.mute_development_audio(true, false)
		and normal.mute_development_audio(false, true)
		and not normal.mute_development_audio(false, false)
		and not listening.mute_development_audio(true, false)
		and not listening.mute_development_audio(false, true)
		and not listening.mute_development_audio(true, true)
		and SessionLaunchOptions.new(["--with-audio=false"]).mute_development_audio(true, false)
	)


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
		["--ferry-sizes=2", "--ferry-sizes=0,9", "--rough-landings", "--classic-ferry"]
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
			if ferry.fc.authored_hull == options.models.enabled("classic-ferry"):
				sim.free()
				return false
			sizes.append(ferry.fc.size)
		actual.append(sizes)
		sim.free()
	return (
		actual[0] == actual[2]
		and actual[1] == [1, FerryClass.MAX_SIZE, 1]
		and actual[0] != actual[1]
	)


func _check_model_selection() -> bool:
	var authored := SessionLaunchOptions.new([]).simulation.hulls
	var options := SessionLaunchOptions.new(
		["--classic-ferry", "--classic-trees=1", "--mpine=10,20,30", "--card-tone=1,0.5"]
	)
	var classic := options.simulation.hulls
	if options.models.enabled("classic-trees") or not options.models.enabled("classic-ferry"):
		return false
	if (
		options.models.pine_distances != Vector3(10, 20, 30)
		or options.models.card_saturation != 0.5
	):
		return false
	if options.models.uses_asset("ferry", FerryHullAssets.HIYU_GLB):
		return false
	if ModelSelection.new([]).uses_asset("ferry", "res://missing-hull.glb"):
		return false
	var hiyu := authored.of(2)
	var portal := classic.of(2)
	if not hiyu.hiyu or not portal.portal or hiyu.capacity == portal.capacity:
		return false
	var authored_mesh := Models.ferry(hiyu)
	var classic_mesh := Models.ferry(portal)
	return authored_mesh != classic_mesh and Models.ferry(hiyu) == authored_mesh
