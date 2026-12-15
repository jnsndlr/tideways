extends "res://tests/support/company_snapshot_case.gd"
const Admissions = preload("res://scripts/sim/plaza_admissions.gd")
const Drives = preload("res://scripts/sim/terminal_drives.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var routes := Admissions.new()
	var town := MapData.Town.new()
	town.road_main_a = PackedVector3Array([Vector3.ZERO, Vector3(0, 0, 80)])
	town.road_main_b = PackedVector3Array([Vector3(0, 0, 80), Vector3(0, 0, 180)])
	var store := MapData.TownLot.new()
	store.kind = MapData.TownLot.Kind.BIG_BOX
	store.store_drive = PackedVector3Array(
		[Vector3(0, 0, 80), Vector3(60, 0, 80), Vector3(60, 0, 86), Vector3(60, 0, 98)]
	)
	town.growth_lots.append(store)
	var exits: Array[PackedVector3Array] = []
	var drives := Drives.new()
	var width := Layout.TICKET_LANES.size()
	town.trial_store_access = true
	routes.street_count = drives.rebuild(town, routes.paths, exits)
	check(
		routes.street_count == width and routes.paths.size() == width,
		"Unfinished store has no arrivals"
	)
	town.trial_store_access = false
	store.completed = true
	check(drives.rebuild(town, routes.paths, exits) == -1, "No fitting outside the trial")
	var ordinary := exits[-1][-1]
	town.trial_store_access = true
	routes.street_count = drives.rebuild(town, routes.paths, exits)
	check(
		routes.street_count == width and routes.paths.size() == width * 2,
		"Separate store and street paths"
	)
	check(is_equal_approx(store.store_drive[-1].z, 98.0), "Cached aisle unchanged")
	check(
		is_equal_approx(ordinary.distance_to(exits[-1][-1]), 1.839), "Exit nose clears storefront"
	)
	var box := VehicleFactory.from_parts(true, "truck_box", 0)
	check(
		is_equal_approx(ordinary.z - routes.arrival_path(width, box)[0].z, 1.839),
		"Same setback on arrival"
	)
	check(
		is_equal_approx(routes.paths[width][0].z, ordinary.z), "Unchanged starting point for cars"
	)
	box.free()
	var rig := VehicleFactory.from_parts(true, "tractor_longnose", 0, "trailer_container", 0)
	var car := VehicleFactory.from_parts(false, "sedan_compact", 0)
	var line := PackedVector3Array(
		[
			Vector3(0, 0, -12),
			Vector3(0, 0, -6),
			Vector3.ZERO,
			Vector3(4, 0, 0),
			Vector3(4, 0, 20),
			Vector3(4, 0, 42),
			Vector3(4, 0, 58)
		]
	)
	for i in width:
		var selected := width + i
		var original := line.duplicate()
		original.append(Vector3(i, 0, 65))
		routes.paths[selected] = original
		check(routes.arrival_path(i, rig) == routes.paths[i], "Street stays unchanged")
		check(routes.arrival_path(selected, car) == original, "Sedan keeps store aisle")
		var shifted := routes.arrival_path(selected, rig)
		check(shifted == original.slice(4), "Use the first straight that fits the full rig")
		shifted.append(Vector3.ZERO)
		check(routes.paths[selected] == original, "Reservation cannot mutate the catalog")
	_check_continue(routes, width, rig)
	car.free()
	finish()


func _check_continue(routes: Admissions, selected: int, rig: Vehicle) -> void:
	var live := _world()
	_empty_queues(live)
	var port: Terminal = live.terminals[0]
	rig.road_traffic = live.road_traffic
	live.traffic.add_child(rig)
	rig.dest = port.lane_keys()[0]
	var lane: TerminalLane = port.lanes[rig.dest][0]
	lane.reserve_arrival(rig.get_instance_id(), rig.slots, false)
	port.depart_for_lot(rig, lane, routes.arrival_path(selected, rig))
	rig.advance_service(DT)
	var reopened := CompanySnapshot.restore(_save(live), _world, VehicleFactory.from_parts)
	check(reopened != null, "Continue with an arriving truck")
	if reopened:
		check(reopened.traffic.get_child_count() == 1, "Only one truck")
		if reopened.traffic.get_child_count() == 1:
			var copy: Vehicle = reopened.traffic.get_child(0)
			var reserved: TerminalLane = reopened.terminals[0].lanes[rig.dest][0]
			check(copy.entering_lot and copy.path == rig.path, "Keep the fitted path")
			check(copy.tail_position().distance_to(rig.tail_position()) < .001, "Same trailer tail")
			check(
				reserved.enroute == rig.slots and reserved.approaching.has(copy.get_instance_id()),
				"One reservation"
			)
		reopened.free()
	live.free()
