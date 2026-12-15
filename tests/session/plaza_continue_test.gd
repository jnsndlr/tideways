extends "res://tests/support/company_snapshot_case.gd"
## Reopen while a departing cab is clear but its trailer still holds the crossing.
const Plan = preload("res://scripts/map/terminal_junction.gd")
const Samples = preload("res://tests/traffic/vehicle_contact_samples.gd")


func _initialize() -> void:
	_run.call_deferred()


func _network(compact: bool) -> Simulation:
	var region := TinyRegion.build()
	var town := region.map.towns[0]
	town.plaza = Plan.new()
	var gates := Plan.standard_gates()
	if compact:
		gates.append(8.7)
	town.plaza.build_for_town(town, gates)
	return region.start(root)


func _run() -> void:
	for exit_first in [false, true]:
		for fps in [30, 60]:
			for compact in [false, true]:
				_compare(exit_first, fps, compact)
	finish()


func _compare(exit_first: bool, fps: int, compact: bool) -> void:
	var live := _network(compact)
	_empty_queues(live)
	var port: Terminal = live.terminals[0]
	var plan: Plan = port.town.plaza
	check(plan.compact == compact, "Exercise both compact and regular traffic")
	var frame := plan.square_frame.affine_inverse()
	var incoming := VehicleFactory.from_parts(true, "tractor_classic", 1, "trailer_carhauler", 1)
	var outgoing := VehicleFactory.from_parts(true, "tractor_day", 2, "trailer_container", 5)
	var lane: TerminalLane = port.lanes[port.lane_keys()[0]][0]
	# Two perpendicular test drives isolate right of way from the shape of the feeder roads.
	for car: Vehicle in [outgoing, incoming] if exit_first else [incoming, outgoing]:
		car.road_traffic = live.road_traffic
		live.traffic.add_child(car)
		if car == incoming:
			car.dest = port.lane_keys()[0]
			var stop := 25.0 if plan.compact else 21.0
			var start := frame * (Vector3.RIGHT * (stop + car.length * .5 + car.center_offset))
			lane.reserve_arrival(car.get_instance_id(), car.slots, false)
			port.depart_for_lot(
				car, lane, PackedVector3Array([start, frame * (Vector3.LEFT * 150)])
			)
		else:
			car.position = frame * (Vector3.BACK * (-14 + car.length * .5 + car.center_offset))
			var heading := -frame.basis.z
			car.rotation.y = atan2(heading.x, heading.z)
			car.straighten()
			car.drive(PackedVector3Array([frame * (Vector3.FORWARD * 150)]), car.finish_road_exit)
			car.approach(port.town)
	var waiting_position := incoming.position
	var dt := 1.0 / fps
	for tick in fps * 6:
		incoming.advance_service(dt)
	check(
		waiting_position.distance_to(incoming.position) < .001, "Hold through the deadlock timeout"
	)
	check((plan.square_frame * outgoing.tail_position()).z > 0, "Save with trailer across square")
	var saved := _save(live)
	var fresh := CompanySnapshot.restore(saved, _network.bind(compact), VehicleFactory.from_parts)
	check(fresh != null, "Restore both sides of the crossing")
	if fresh != null:
		check(fresh.terminals[0].town.plaza.compact == compact, "Keep the same crossing geometry")
		var copy := fresh.traffic.get_children()
		if copy.size() == 2:
			var waiting: Vehicle = copy[int(exit_first)]
			var leaving: Vehicle = copy[int(not exit_first)]
			check(waiting.position.distance_to(incoming.position) < .001, "Same waiting cab")
			check(
				leaving.tail_position().distance_to(outgoing.tail_position()) < .001,
				"Same departing trailer position"
			)
		var expected := _release(live, exit_first, dt)
		var actual := _release(fresh, exit_first, dt)
		print(
			(
				"RELEASE rate=%d exit_first=%s compact=%s live=%d restored=%d"
				% [fps, exit_first, compact, expected, actual]
			)
		)
		check(actual == expected, "Same release on Continue")
		fresh.free()
	live.free()


func _release(sim: Simulation, exit_first: bool, dt: float) -> int:
	var port: Terminal = sim.terminals[0]
	var plan: Plan = port.town.plaza
	var lane: TerminalLane = port.lanes[port.lane_keys()[0]][0]
	var cars := sim.traffic.get_children()
	check(cars.size() == 2, "One waiting and one departing rig")
	if cars.size() != 2:
		return -1
	var incoming: Vehicle = cars[int(exit_first)]
	var outgoing: Vehicle = cars[int(not exit_first)]
	check(incoming.entering_lot and outgoing.is_leaving_terminal(), "Same driver order")
	check(incoming.plaza == plan and outgoing.plaza == plan, "Both use the rebuilt crossing")
	check(
		lane.enroute == incoming.slots and lane.approaching.has(incoming.get_instance_id()),
		"One lane reservation"
	)
	var start := incoming.position
	var before := outgoing.tail_position()
	for car: Vehicle in cars:
		car.advance_service(0.0)
	check(
		incoming.position == start and outgoing.tail_position().is_equal_approx(before),
		"Pause preserves both drivers"
	)
	var limit := -25.0 if plan.compact else -6.0
	var clear_tick := -1
	var released := -1
	var hits := 0
	for tick in roundi(4.0 / dt):
		for car: Vehicle in cars:
			if (
				car == incoming
				and clear_tick < 0
				and (plan.square_frame * outgoing.tail_position()).z <= limit
			):
				clear_tick = tick
			car.advance_service(dt)
			if car == incoming and released < 0 and start.distance_to(car.position) > .001:
				released = tick
		if Samples.surfaces_intersect(incoming, outgoing):
			hits += 1
	check(
		hits == 0 and released > 0 and released == clear_tick,
		"Release on first safe update without contact"
	)
	return released
