extends "res://tests/rule_test_case.gd"
## Exercise production lane grouping and reader alignment, including shared slips.
const Plan = preload("res://scripts/map/terminal_junction.gd")
const Choice = preload("res://scripts/sim/plaza_attendant.gd")
var checks := 0
var closures := 0
var extensions := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var region := TinyRegion.build(3)
	var term := Terminal.new()
	var sim := Simulation.new(VehicleFactory.create, true)
	term.sim = sim
	root.add_child(term)
	term.town = region.map.towns[0]
	for slips in range(1, Layout.MAX_WORKING_SLIPS + 1):
		var town := term.town
		town.slips.clear()
		for i in slips:
			town.add_route_slip(i)
		town.lot_half_width = maxf(36, (slips - 1) * Layout.SLIP_SPACING * .5 + 15)
		town.construction_staging_lanes = 1 if slips == 1 else 2
		var capacity := Layout.lane_opening_order(town.lot_half_width).size()
		for count in range(2, capacity + 1):
			town.open_lanes = count
			town.plaza = Plan.new()
			town.plaza.build_for_town(town)
			# Shared slips can serve more destinations than there are slips.
			for routes in range(1, count + 1):
				var keys: Array[int] = []
				for key in routes:
					keys.append(key + 1)
				if routes == 1:
					term.build_lanes(keys)
				else:
					term.relane(keys)
				_verify(term)
				if count == capacity and term.can_stage_construction():
					closures += 1
					for i in town.construction_staging_lanes:
						term.staging_lanes.append(term.lanes[keys[0]][i])
					term.admissions.align(term)
					_verify(term)
					term.staging_lanes.clear()
					term.admissions.align(term)
					_verify(term)
		for services in range(1, capacity + 1):
			var keys: Array[int] = []
			for key in services:
				keys.append(key + 1)
			_check_extension(town, sim, keys)
	term.free()
	sim.free()
	print("Live truck approaches %d, staged layouts %d" % [checks, closures])
	print("Outside extensions ", extensions)
	check(
		closures == 19 and extensions == 13 and checks == 5526, "Unexpected legal assignment matrix"
	)
	finish()


func _verify(term: Terminal) -> void:
	for key in term.lane_keys():
		var group: Array = term.lanes[key]
		for approach in [-1, 0, 1]:
			var choice := Choice.new(term.town.plaza.gates)
			choice.consider(
				group, term.staging_lanes, Layout.slots_per_lane(), 4, true, approach, 1
			)
			check(
				choice.lane in group and choice.lane not in term.staging_lanes,
				"Truck cannot reach destination %d from %d" % [key, approach]
			)
			checks += 1


## Full sites start with open_lanes == 0. A crew closes the outer lanes
## and the new lane joins the first service until the next timetable edit.
func _check_extension(town: MapData.Town, sim: Simulation, keys: Array[int]) -> void:
	var port := Terminal.new()
	port.sim = sim
	port.town = town
	root.add_child(port)
	town.open_lanes = 0
	town.lane_extension_price = MapData.HOLDING_LANE_PRICE
	town.plaza = Plan.new()
	town.plaza.build_for_town(town)
	port.build_lanes(keys)
	var capacity := port.capacity()
	var crew := town.construction_staging_lanes
	# Full lots split into equal groups, unlike individually paved sites.
	var per_service := Layout.lane_opening_order(town.lot_half_width).size() / keys.size()
	if per_service <= crew:
		check(not port.buy_holding_lane(), "Cannot close the last dedicated lane")
		port.free()
		return
	extensions += 1
	var balance := sim.available_cash
	var offset := port.extension_offset()
	_verify(port)
	if not port.buy_holding_lane():
		check(false, "Outside lane purchase with %d services" % keys.size())
		port.free()
		return
	check(port.staging_lanes.size() == crew, "Close the actual crew lanes")
	check(port.capacity() == capacity - crew * port.slots_per_lane, "Deduct crew spaces")
	_verify(port)
	_check_reassignment(port, keys)
	port.advance_service(1.0)
	port.advance_service(Terminal.BUILD_MINUTES / Units.MINUTES_PER_SECOND + 1.0)
	check(port.work_stage == Terminal.WorkStage.OPEN, "Finish the outside lane")
	check(port.staging_lanes.is_empty(), "Crew releases all lanes")
	check(port.capacity() == capacity + port.slots_per_lane, "Restore capacity and add a lane")
	check(port.lane_at_offset(offset) in port.lanes[keys[0]], "New lane serves first destination")
	check(sim.available_cash == balance - town.lane_extension_price, "One construction charge")
	_verify(port)
	_check_reassignment(port, keys)
	check(port.capacity() == capacity + port.slots_per_lane, "Keep all lanes on a schedule edit")
	port.free()


func _check_reassignment(port: Terminal, keys: Array[int]) -> void:
	var changed: Array[int] = [1]
	if keys.size() == 1:
		changed.append(2)
	port.relane(changed)
	_verify(port)
	port.relane(keys)
	_verify(port)
