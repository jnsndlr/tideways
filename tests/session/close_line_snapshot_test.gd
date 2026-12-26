extends "res://tests/support/company_snapshot_case.gd"
## A captain who goes close in changes the line only at a dock, and a company reopens
## on the line the boat was sailing, whichever version saved it.


func _initialize() -> void:
	call_deferred("_run")


## The passage with a longer ordinary line, bowed out to the side, and the direct one
## kept for a captain who may pass 50 m off.
func _world(
	relief := false, slip_guides := false, settings := SimulationLaunchSettings.new()
) -> Simulation:
	var sim := super._world(relief, slip_guides, settings)
	var route := sim.map.routes[0]
	var bowed := Curve3D.new()
	bowed.bake_interval = 3.0
	var s := 0.0
	while s < route.length:
		var share := clampf((s - 60.0) / (route.length - 120.0), 0.0, 1.0)
		var out := 60.0 * pow(sin(share * PI), 2.0)
		bowed.add_point(route.curve.sample_baked(s) + Vector3(0.0, 0.0, out))
		s += 6.0
	bowed.add_point(route.curve.sample_baked(route.length))
	var close := MapData.Line.new()
	close.id = sim.map.routes.size() + route.id
	close.key = route.key + "@50"
	close.clearance = 50.0
	close.reshape(route.curve)
	route.close_lines.append(close)
	route.reshape(bowed)
	for ferry in sim.ferries:
		ferry.route_reshaped(route)
		ferry.follow_captain()
	sim.marine.refresh_corridors()
	return sim


func _run() -> void:
	var live := _world()
	_empty_queues(live)
	var ferry := live.ferries[0]
	var route := ferry.route
	var close := route.close_lines[0]
	var pool := live.captains
	var ordinary := pool.by_id("haugland")
	var skilled := pool.by_id("tran")
	pool.hired.append(skilled)
	check(ferry.captain == ordinary and ferry.line == route, "Others keep the ordinary line")
	check(
		(
			is_equal_approx(ferry.minutes_saved_close_in(ordinary), 0.0)
			and ferry.minutes_saved_close_in(skilled) > 0.0
		),
		"Only the skilled captain saves time close in"
	)

	_sail_to(ferry, 0.4)
	var before := ferry.position
	check(pool.command(ferry, skilled), "Give her the skilled captain at sea")
	check(ferry.line == route and ferry.position == before, "She finishes on the line she is on")
	_check_reopens(live, route.key, "on the ordinary line, a skilled captain waiting")
	_check_older(live)
	_land(ferry)
	check(ferry.captain == skilled and ferry.line == close, "The new captain takes the close line")

	_sail_to(ferry, 0.4)
	check(ferry.line == close, "She sails it")
	check(
		(
			is_equal_approx(ferry.run_length(), close.length + 2.0 * ferry.dock_inset())
			and close.length < route.length
		),
		"And it is shorter"
	)
	check(ferry.pos2().distance_to(_near(close, ferry)) < 1.0, "Her hull is on it")
	_check_reopens(live, close.key, "on the close line")
	check(pool.command(ferry, ordinary), "Take the skilled captain off again")
	check(ferry.line == close, "She still finishes on the close line")
	_check_reopens(live, close.key, "on the close line, an ordinary captain waiting")
	_check_bad_lines(live)
	_land(ferry)
	check(ferry.line == route, "The ordinary captain goes back to the ordinary line")
	live.free()
	finish()


func _near(line: MapData.Line, ferry: Ferry) -> Vector2:
	var p := line.curve.get_closest_point(Vector3(ferry.position.x, 0.0, ferry.position.z))
	return Vector2(p.x, p.z)


func _sail_to(ferry: Ferry, share: float) -> void:
	for frame in 12000:
		_step(ferry)
		if (
			ferry.state == FerryVoyage.State.SAILING
			and ferry.traveled >= ferry.run_length() * share
		):
			return
	check(false, "The ferry never got under way: " + ferry.status_text())


func _land(ferry: Ferry) -> void:
	for frame in 12000:
		_step(ferry)
		if ferry.state != FerryVoyage.State.SAILING:
			return
	check(false, "The ferry never came in: " + ferry.status_text())


func _check_reopens(live: Simulation, key: String, when: String) -> void:
	var saved := _save(live)
	check(not saved.is_empty(), "Save " + when)
	var restored := CompanySnapshot.restore(saved, _world, VehicleFactory.from_parts)
	check(restored != null, "Reopen " + when)
	if restored == null:
		return
	var ferry := live.ferries[0]
	var hull := restored.ferries[0]
	check(hull.line.key == key, "She reopens %s: %s" % [when, hull.line.key])
	check(hull.position.distance_to(ferry.position) < 0.01, "In the same place, " + when)
	check(hull.next_captain.id == ferry.next_captain.id, "With the same captain to come, " + when)
	_land(hull)
	check(
		hull.line == hull.route.line_for(hull.captain.shore_clearance),
		"And takes her captain's line once she is in, " + when
	)
	restored.free()


## A version 10 company put its skilled captains on the ordinary line too.
func _check_older(live: Simulation) -> void:
	var saved := _save(live)
	saved.version = 10
	var voyage: Dictionary = saved.voyages.values()[0]
	voyage.service.captain = "tran"
	var restored := CompanySnapshot.restore(saved, _world, VehicleFactory.from_parts)
	check(restored != null, "Reopen an older company at sea")
	if restored == null:
		return
	var hull := restored.ferries[0]
	check(hull.captain.id == "tran" and hull.line == hull.route, "She finishes on the old line")
	_land(hull)
	check(hull.line != hull.route, "Then takes the close one")
	restored.free()


func _check_bad_lines(live: Simulation) -> void:
	for wrong: Variant in ["nowhere", 5]:
		var saved := _save(live)
		saved.voyages.values()[0].line = wrong
		check(
			CompanySnapshot.restore(saved, _world, VehicleFactory.from_parts) == null,
			"Reject a line the route does not have"
		)
	var early := _save(live)
	early.version = 10
	check(
		CompanySnapshot.restore(early, _world, VehicleFactory.from_parts) == null,
		"No earlier version saved a line"
	)
