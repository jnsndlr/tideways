extends "res://tests/support/company_snapshot_case.gd"
## Seed 777. Four exits double back over their followers at the uphill bend.
const Drives = preload("res://scripts/sim/terminal_drives.gd")
const TURN := Vector3(102.9439, 18.5218, 156.6554)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	seed(777)
	var gen := MapGenerator.new()
	var region := gen.generate(777)
	await TownOpening.prepare_without_scenery(region, gen.terrain)
	var town: MapData.Town
	for site in region.dock_towns():
		if site.name == "Gull Rock":
			town = site
	var arrivals: Array[PackedVector3Array] = []
	var exits: Array[PackedVector3Array] = []
	var original: Array[PackedVector3Array] = []
	var inbound: Array[PackedVector3Array] = []
	Drives.new().rebuild(town, inbound, original)
	SessionLaunchOptions.new(["--gull-exit"]).prepare_terminal_pilot(region)
	for site in region.dock_towns():
		check(site.trial_exit_fold == (site == town), "Only Gull Rock opts in")
	Drives.new().rebuild(town, arrivals, exits)
	check(arrivals == inbound and exits.size() == original.size(), "Same arrivals and destinations")
	var corrected := 0
	for i in original.size():
		var expected := original[i].duplicate()
		for j in expected.size():
			if expected[j].distance_to(TURN) < .01:
				expected.remove_at(j)
				corrected += 1
				if corrected == 1:
					for fps in [30, 60]:
						_continue_turn(exits[i].slice(j - 2, j + 5), fps)
				break
		check(exits[i] == expected, "Only remove the overshoot")
	check(corrected == 4, "Exercise all four uphill exits")
	finish()


func _continue_turn(route: PackedVector3Array, fps: int) -> void:
	var live := _world()
	var fresh := _world()
	for sim in [live, fresh]:
		_empty_queues(sim)
		sim.ferries[0].here().town.trial_exit_bends = true
	var original := VehicleFactory.from_parts(false, "suv_threerow", 0)
	original.road_traffic = live.road_traffic
	live.traffic.add_child(original)
	original.position = route[0]
	original.drive(route, original.finish_road_exit)
	original.approach(live.ferries[0].here().town)
	original.advance_service(.23)
	var rows: Array = OutboundTrafficSnapshot.capture(live)
	var ok := OutboundTrafficSnapshot.restore(rows, fresh, VehicleFactory.from_parts)
	check(ok, "Reopen before turning")
	if ok:
		var copy := fresh.traffic.get_child(0) as Vehicle
		check(copy.exit_site == fresh.ferries[0].here().town, "Continue restores bend clearance")
		var farthest := -INF
		for tick in fps:
			original.advance_service(1. / fps)
			copy.advance_service(1. / fps)
			check(copy.position.is_equal_approx(original.position), "Same turn after Continue")
			farthest = maxf(farthest, copy.position.z)
		check(farthest < 153. and copy.position.x < 97., "Clear the turn without backing up")
	fresh.free()
	live.free()
