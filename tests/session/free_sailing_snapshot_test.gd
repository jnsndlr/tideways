extends "res://tests/support/company_snapshot_case.gd"
## A paid vehicle stays aboard a diverted ferry through save, free sailing and a dock order.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var live := _world()
	_empty_queues(live)
	var boat := live.ferries[0]
	_enqueue(boat.here(), 2)
	for frame in 8000:
		_step(boat)
		if boat.state == FerryVoyage.State.SAILING and boat.traveled > boat.run_length() * 0.35:
			break
	check(boat.aboard.size() == 1 and live.ledger.cars_total == 1, "Start with a paid crossing")
	boat.set_timetable([420, 780])
	boat.here()._spawn_car()
	check(live.moving_vehicles.size() == 1, "A vehicle is still approaching when service changes")
	boat.here()._spawn_passenger()
	check(not boat.here().passenger_queue.is_empty(), "A customer is waiting when service changes")
	check(boat.order_sail_to(boat.global_position + Vector3(50, 0, 100)), "Order a free sailing")
	check(not boat.here().departing_walkers.is_empty(), "The unserved customer walks to the door")
	_check_round_trip(live, false)
	for frame in 8:
		_step(boat)
	_check_round_trip(live, false)
	boat.request_return()
	check(boat.free_course.dock_join != null, "Order a return to service across open water")
	_check_round_trip(live, true)
	live.free()
	finish()


func _check_round_trip(live: Simulation, returning: bool) -> void:
	var ferry := live.ferries[0]
	var saved := _save(live)
	if saved.is_empty():
		check(false, "Capture a free ferry")
		return
	var copy := CompanySnapshot.restore(saved, _world, VehicleFactory.from_parts)
	if copy == null:
		check(false, "Restore a free ferry")
		return
	var boat := copy.ferries[0]
	check(
		boat.here().departing_walkers.size() == ferry.here().departing_walkers.size(),
		"Restore each departing customer"
	)
	var expected_status := "Manual · free sailing"
	if returning:
		var town := boat.sim.map.towns[boat.free_course.dock_join.to_town]
		expected_status = "Manual · heading for %s · back in service once she's there" % town.name
	var expected_reason := (
		FerryStatus.Reason.MANUAL_HEADING if returning else FerryStatus.Reason.FREE_SAILING
	)
	var restored := boat.status()
	check(
		restored.reason == expected_reason and restored.reason == ferry.status().reason,
		"Continue restores the active manual order ahead of ordinary sailing status"
	)
	check(
		restored.resume_due == returning and restored.town == ferry.status().town,
		"Continue restores the return destination and intent"
	)
	check(ferry.status_text() == expected_status, "Describe the active order away from the route")
	check(boat.status_text() == expected_status, "Keep the same order status after Continue")
	check(
		(
			TerminalHoldingSnapshot.capture(boat.here())
			== TerminalHoldingSnapshot.capture(ferry.here())
		),
		"Restore the approaching vehicle and its reserved space after its service disappears"
	)
	check(boat.free_sail and boat.berth == FerryLayUp.Berth.FREE, "Restore the steering mode")
	check(boat.global_transform.is_equal_approx(ferry.global_transform), "Restore the precise pose")
	check(
		(
			boat.free_course.path == ferry.free_course.path
			and boat.free_course.waypoint == ferry.free_course.waypoint
		),
		"Resume the saved path"
	)
	check(boat.itinerary.suspended.times == [420, 780], "Restore the original service")
	check(
		boat.aboard.size() == 1 and boat.aboard[0].fare_paid == ferry.aboard[0].fare_paid,
		"Restore paid cargo once"
	)
	check(boat.manual_orders.resume_due == returning, "Restore pending return to service")
	if returning:
		check(
			(
				boat.free_course.dock_join.route.key == ferry.free_course.dock_join.route.key
				and boat.free_course.dock_join.distance == ferry.free_course.dock_join.distance
				and boat.free_course.dock_join.from_town == ferry.free_course.dock_join.from_town
				and boat.free_course.dock_join.to_town == ferry.free_course.dock_join.to_town
				and boat.free_course.dock_join.slip == ferry.free_course.dock_join.slip
			),
			"Keep the requested route and slip"
		)
	for frame in 10:
		_step(ferry)
		_step(boat)
	check(
		boat.global_transform.is_equal_approx(ferry.global_transform),
		"The restored boat follows the same path"
	)
	check(
		copy.ledger.snapshot(copy.map.routes) == live.ledger.snapshot(live.map.routes),
		"Resume fuel and fares without duplicate charges"
	)
	if returning:
		for frame in 20000:
			_step(ferry)
			_step(boat)
			if (
				ferry.state == FerryVoyage.State.UNLOADING
				or boat.state == FerryVoyage.State.UNLOADING
			):
				break
		check(
			(
				ferry.state == FerryVoyage.State.UNLOADING
				and boat.state == FerryVoyage.State.UNLOADING
			),
			"The free sailing rejoins service and lands on the same tick"
		)
		check(boat.here().town.key == ferry.here().town.key, "Land at the same terminal")
		check(
			boat.aboard.size() == ferry.aboard.size() and copy.ledger.cars_total == 1,
			"Land with the same paid vehicle and a single booking"
		)
		check(
			(
				copy.ledger.revenue_total == live.ledger.revenue_total
				and copy.ledger.revenue_total == ferry.sim.ledger.vehicle_fare
			),
			"The single vehicle fare matches exactly through landing"
		)
		check(absf(copy.ledger.cash - live.ledger.cash) < 0.000001, "Landing cash matches")
	copy.free()
	var invalid := saved.duplicate(true)
	invalid.voyages[ferry.fleet_key].free_sailing.waypoint = -1
	check(
		CompanySnapshot.restore(invalid, _world, VehicleFactory.from_parts) == null,
		"Reject an invalid steering waypoint"
	)
