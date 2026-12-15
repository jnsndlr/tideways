extends "res://tests/rule_test_case.gd"
## Exercise production lane grouping and reader alignment, including shared slips.
const Plan = preload("res://scripts/map/terminal_junction.gd")
const Choice = preload("res://scripts/sim/plaza_attendant.gd")
var checks := 0
var closures := 0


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
			for routes in range(1, mini(count, 3) + 1):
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
	term.free()
	sim.free()
	print("Live truck approaches %d, staged layouts %d" % [checks, closures])
	check(closures == 9 and checks == 675, "Unexpected legal assignment matrix")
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
