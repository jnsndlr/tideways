extends "res://tests/support/company_snapshot_case.gd"
## A freight reservation survives Continue even before the truck joins the visible road.
const Plan = preload("res://scripts/map/terminal_junction.gd")


func _initialize() -> void:
	_run.call_deferred()


func _network() -> Simulation:
	var region := TinyRegion.build()
	var town := region.map.towns[0]
	town.plaza = Plan.new()
	town.plaza.build_for_town(town)
	town.freight_entry = preload("res://scripts/map/freight_entry.gd").new(town, Vector3.ZERO)
	return region.start(root)


func _run() -> void:
	var live := _network()
	_empty_queues(live)
	var port: Terminal = live.terminals[0]
	# The same sharp turn feeds every reader. Drive the production admission
	# path, including the travel time to the covered entrance.
	var paths := port.admissions.paths
	paths.clear()
	for gate in port.town.plaza.gates:
		paths.append(
			PackedVector3Array(
				[
					Vector3.LEFT * 80,
					Vector3.LEFT * 4,
					Vector3.ZERO,
					Vector3.FORWARD * 5,
					Vector3.FORWARD * 80,
					port.lot_point(gate, Layout.LOT_BACK)
				]
			)
		)
	port.admissions.street_count = paths.size()
	var rig := VehicleFactory.from_parts(true, "tractor_classic", 1, "trailer_carhauler", 1)
	rig.road_traffic = live.road_traffic
	live.traffic.add_child(rig)
	rig.dest = port.lane_keys()[0]
	check(port.admissions.request(port, rig, 0), "Accept articulated delivery")
	check(rig.pending_entry and rig.delay > .5, "Preserve upstream travel time")
	var spawn := rig.position
	var travel := rig.delay
	rig.advance_service(.5)
	var saved := _save(live)
	var fresh := CompanySnapshot.restore(saved, _network, VehicleFactory.from_parts)
	check(fresh != null, "Continue with truck en route")
	if fresh:
		check(_save(fresh) == saved, "One reservation and same remaining time")
		for sim in [live, fresh]:
			var truck: Vehicle = sim.traffic.get_child(0)
			check(
				truck.pending_entry and not truck.visible and truck not in sim.moving_vehicles,
				"No phantom truck"
			)
			var car := VehicleFactory.from_parts(false, "sedan_boxy", 0)
			car.road_traffic = sim.road_traffic
			sim.traffic.add_child(car)
			car.position = spawn
			car.drive(PackedVector3Array([spawn + Vector3.BACK * 50.]))
			for tick in ceili(travel * 10) + 2:
				truck.advance_service(.1)
			check(truck.pending_entry, "Occupied entrance stays blocked")
			car.free()
			truck.advance_service(.1)
			check(
				truck.visible and not truck.pending_entry and truck in sim.moving_vehicles,
				"Release truck once"
			)
		check(_save(live) == _save(fresh), "Identical release")
		fresh.free()
	live.free()
	finish()
