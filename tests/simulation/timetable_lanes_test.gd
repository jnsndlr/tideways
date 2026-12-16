extends SceneTree
## Three destinations on two lanes require a shared departure.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game = load(Scenes.MAIN_MAP).instantiate()
	root.add_child(game)
	var error := _check(game.sim)
	game.queue_free()
	await process_frame
	await process_frame
	if error.is_empty():
		print("TEST PASSED")
	else:
		push_error(error)
	quit(0 if error.is_empty() else 1)


func _check(sim: Simulation) -> String:
	var ferry := sim.ferries[0]
	var port := ferry.here()
	var p := port.town.id
	var m := ferry.stops[1]
	var g := ferry.stops[2]
	var c := sim.ferries[1].stops[1]
	var separate: Array[int] = [p, m, p, g, p, c]
	var combined: Array[int] = [p, m, g, m, c, m]
	var before := TerminalHoldingSnapshot.capture(port)
	var cash := sim.available_cash
	var reason := sim.stops_problem(ferry, separate)
	if not reason.contains(port.town.name) or not reason.contains(sim.map.towns[m].name):
		return "Expected the port and stranded destination, got '%s'" % reason
	if sim.reschedule(ferry, separate, []) or not ferry.itinerary.pending.stops.is_empty():
		return "Three separate trips were saved with two lanes"
	if TerminalHoldingSnapshot.capture(port) != before or sim.available_cash != cash:
		return "Rejected service changed the running terminal"
	if sim.stops_problem(ferry, combined) != "":
		return "The combined trip must be valid on two lanes"
	if "--expand-first" in OS.get_cmdline_user_args():
		return _expand(sim, port, ferry, separate)
	return _pending(sim, port, ferry, combined, separate)


func _pending(
	sim: Simulation, port: Terminal, ferry: Ferry, combined: Array[int], separate: Array[int]
) -> String:
	var legs: Array[MapData.Route] = []
	for i in combined.size():
		legs.append(sim.route_between(combined[i], combined[(i + 1) % combined.size()]))
	ferry.plan_stops(combined, legs, [])
	if sim.reschedule(ferry, separate, []) or ferry.next_stops != combined:
		return "A rejected edit replaced the pending trip"
	if not sim.reschedule(ferry, combined, []):
		return "Through passengers should be able to share a lane"
	return _expand(sim, port, ferry, separate)


func _expand(sim: Simulation, port: Terminal, ferry: Ferry, separate: Array[int]) -> String:
	if not port.buy_holding_lane():
		return "Could not start the third lane"
	var paid := sim.available_cash
	port.advance_service(1.0)
	if sim.reschedule(ferry, separate, []):
		return "The third lane counted before opening"
	port.advance_service(Terminal.BUILD_MINUTES / Units.MINUTES_PER_SECOND + 1.0)
	if port.paved.is_empty():
		return "The third lane failed to open"
	if not sim.reschedule(ferry, separate, []) or sim.available_cash != paid:
		return "Three paved lanes should support all three trips without another purchase"
	ferry.apply_stops_now()
	for dest in [separate[1], separate[3], separate[5]]:
		if port.lanes.get(dest, []).is_empty():
			return "Missing lane after applying the timetable for %s" % dest
	return ""
