extends "res://tests/support/company_snapshot_case.gd"

const Scan = preload("res://tests/traffic/road_entry_scan.gd")


func _initialize() -> void:
	_run.call_deferred()


func _network() -> Simulation:
	var region := TinyRegion.build()
	for town in region.map.towns:
		town.construction_staging_lanes = 1
		town.lane_extension_price = 2500
		town.trial_queue_following = true
		town.trial_signal = true
		town.trial_inbound_merge = true
		town.trial_street_entry = true
	var sim := Simulation.new(VehicleFactory.create, true, false)
	root.add_child(sim)
	sim.setup(region.map, region.terrain, Scenario.from_network(region.map, ["Signal"], [3]))
	return sim


func _run() -> void:
	var sim := _network()
	_empty_queues(sim)
	var ferry := sim.ferries[0]
	_enqueue(ferry.here(), 1)
	_enqueue(ferry.here(), 2)
	for tick in 10000:
		_step(ferry)
		if ferry.here().unloading_ferry == ferry:
			break
	var port := ferry.here()
	check(port.unloading_ferry == ferry, "Reached vehicle unloading")
	var car := VehicleFactory.from_parts(false, "sedan_boxy", 0)
	car.road_traffic = sim.road_traffic
	sim.traffic.add_child(car)
	car.dest = port.lane_keys()[0]
	var lane: TerminalLane = port.lanes[car.dest][0]
	lane.reserve_arrival(car.get_instance_id(), car.slots, false)
	var route := PackedVector3Array()
	for z in [-145., -100., -80., -75., -73.]:
		route.append(port.town.lot_xform() * Vector3(-2.4, Layout.LOT_Y, z))
	port.depart_for_lot(car, lane, route)
	check(car.pending_entry and not car.visible, "Reserve without spawning on red")
	_check_waits(sim, port)
	var capacity := port.capacity()
	check(port.buy_holding_lane(), "Start a lane purchase while traffic is held")
	check(port.staging_lanes.has(lane), "The reserved lane must drain before work starts")
	check(port.capacity() == capacity - port.slots_per_lane, "Crew closes one lane")
	var saved := _save(sim)
	var copy := CompanySnapshot.restore(saved, _network, VehicleFactory.from_parts)
	check(copy != null, "Continue during red")
	if copy:
		var key := port.town.key
		check(copy.road_traffic.signals[key].red(), "Red restored")
		var restored := _waiting(copy)
		check(restored != null, "Same pending arrival")
		if restored:
			check(restored.model == car.model and not restored.visible, "Still waiting offscreen")
			for tick in 500:
				_step(ferry)
				_step(copy.ferries[0])
				check(car.pending_entry == restored.pending_entry, "Release on identical tick")
				if not car.pending_entry:
					break
			check(not restored.pending_entry and restored.visible, "Admit after unloading")
			var restored_lane: TerminalLane = copy.terminals[port.town.id].lanes[car.dest][0]
			var reopened: Terminal = copy.terminals[port.town.id]
			check(reopened.staging_lanes.has(restored_lane), "Preserve closure while draining")
			check(reopened.capacity() == port.capacity(), "Match capacity after Continue")
			check(restored_lane.enroute == car.slots, "Reserve this driver's space once")
			for tick in 500:
				_step(ferry)
				_step(copy.ferries[0])
				if lane.enroute == 0 and restored_lane.enroute == 0:
					break
			check(lane.enroute == 0 and restored_lane.enroute == 0, "Both reservations consumed")
			check(sim.ledger.revenue_total == copy.ledger.revenue_total, "Same fares")
			check(sim.ledger.cars_total == copy.ledger.cars_total, "Same bookings")
		copy.free()
	sim.free()
	finish()


func _waiting(sim: Simulation) -> Vehicle:
	for car: Vehicle in sim.traffic.get_children():
		if car.pending_entry:
			return car
	return null


func _check_waits(sim: Simulation, port: Terminal) -> void:
	var scan := Scan.new()
	for tick in Scan.LIMIT:
		scan.inspect(sim)
	var site: Scan.Site = scan.sites[port.town.key]
	check(site.longest_green == 0 and site.red_frames == Scan.LIMIT, "Count red separately")
	check(site.longest == Scan.LIMIT and scan.stalls == 1, "A stuck signal still raises an alarm")
