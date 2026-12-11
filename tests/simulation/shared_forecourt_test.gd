extends SceneTree
## Two working slips feed the same exit lane. A second ferry must hold her
## unloading stream until the first stream's tail clears the boarding approach.

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var region := TinyRegion.build(3)
	var sim := region.start(root)
	var first := sim.ferries[0]
	var second := sim.ferries[1]
	first.at_a = true
	second.at_a = true
	var terminal := first.here()
	var ok := terminal == second.here() and first.route.id != second.route.id
	for ferry: Ferry in [first, second]:
		var ramp := ferry.ramp_at(terminal)
		if ramp:
			ramp.snap_down()
		# (a car: the test places it by hand, and a rig's long tail would read as clear)
		ferry.unloading.vehicles.assign([sim.make_vehicle(ferry, 0.0)])
		ferry.state = FerryVoyage.State.UNLOADING
		ferry.dock_service.vehicle_dispatch = 0
	first._tick_unloading(0.1)
	second._tick_unloading(0.1)
	ok = ok and first.unloading.vehicles.is_empty() and second.unloading.vehicles.size() == 1
	if ok:
		var car := first.dock_service.dispatch_leader
		car.global_position = terminal.to_global(Vector3(0, Layout.LOT_Y, Layout.LOT_FRONT))
		first._tick_unloading(4.0)
		second._tick_unloading(0.1)
		ok = first.state == FerryVoyage.State.UNLOADING and second.unloading.vehicles.size() == 1
		car.global_position = terminal.to_global(Vector3(0, Layout.LOT_Y, Layout.LOT_BACK))
		first._tick_unloading(0.1)
		second._tick_unloading(0.1)
		ok = (
			ok and first.state == FerryVoyage.State.LOADING and second.unloading.vehicles.is_empty()
		)
	sim.free()
	if not ok:
		push_error("Competing slips must wait for the first outbound stream to clear the shared forecourt.")
		quit(1)
		return
	print("TEST PASSED")
	quit(0)
