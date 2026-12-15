extends "res://tests/support/company_snapshot_case.gd"
const Plan = preload("res://scripts/map/terminal_junction.gd")
const Choice = preload("res://scripts/sim/plaza_attendant.gd")


func _initialize() -> void:
	_run.call_deferred()


func _two_lanes() -> Simulation:
	var region := TinyRegion.build(3)
	var town := region.map.towns[0]
	town.open_lanes = MapData.Town.PURCHASED_SITE_LANES
	town.lane_extension_price = 2500
	town.plaza = Plan.new()
	town.plaza.build_for_town(town)
	var sim := Simulation.new(VehicleFactory.create, true, true, Passenger.create)
	root.add_child(sim)
	sim.setup(region.map, region.terrain)
	return sim


## A purchased lane joins the first group until the next schedule change.
## Rebuilding balanced groups at each width would miss these real assignments.
func _run() -> void:
	var sim := _two_lanes()
	_empty_queues(sim)
	var port: Terminal = sim.terminals[0]
	var remaining := port.site_lanes.size()
	var initial := port.capacity()
	var balance := sim.available_cash
	check(remaining == 8 and initial == 14, "Two open lanes with eight sites left")
	for purchase in remaining:
		var next := port.extension_offset()
		if not port.buy_holding_lane():
			check(false, "Purchase lane %d" % purchase)
			break
		port.advance_service(1.0)
		port.advance_service(Terminal.BUILD_MINUTES / Units.MINUTES_PER_SECOND + 1.0)
		check(port.work_stage == Terminal.WorkStage.OPEN, "Finish paving")
		check(port.lane_at_offset(next) in port.lanes[1], "First destination owns the lane")
		check(port.site_lanes.size() == remaining - purchase - 1, "Consume one vacant site")
		check(port.capacity() == initial + (purchase + 1) * port.slots_per_lane, "Capacity")
		check(sim.available_cash == balance - (purchase + 1) * 2500, "One charge per purchase")
		_check_readers(port)
		var data := _save(sim)
		var copy := CompanySnapshot.restore(data, _two_lanes, VehicleFactory.from_parts)
		check(copy != null, "Reopen after purchase %d" % purchase)
		if copy:
			check(_save(copy) == data, "Preserve purchased lanes and ledger")
			_check_readers(copy.terminals[0])
			copy.free()
	check(port.find_upgrade(TerminalUpgrade.Kind.LANE) == null, "No extra land beyond the site")
	print("Sequential lane purchases ", remaining, " capacity ", port.capacity())
	sim.free()
	finish()


func _check_readers(port: Terminal) -> void:
	check(port.lane_keys() == [1, 2], "Both destinations stay open")
	for group: Array in port.lanes.values():
		for heading in [-1, 0, 1]:
			var choice := Choice.new(port.town.plaza.gates)
			choice.consider(group, port.staging_lanes, port.slots_per_lane, 4, true, heading, 0)
			check(choice.lane in group, "Long truck can still reach its own lane")
