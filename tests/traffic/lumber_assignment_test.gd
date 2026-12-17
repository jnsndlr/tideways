extends "res://tests/rule_test_case.gd"

const Attendant = preload("res://scripts/sim/plaza_attendant.gd")
const Plan = preload("res://scripts/map/terminal_junction.gd")


func _initialize() -> void:
	var groups: Array = []
	for positions in Layout.lane_positions(72., 3):
		var group: Array[TerminalLane] = []
		for v in positions:
			group.append(TerminalLane.new(v))
		groups.append(group)
	var gates := Plan.service_gates(groups, [])
	check(gates.size() == 3, "Each destination has a reader")
	for group: Array in groups:
		var truck := Attendant.new(gates)
		truck.fill_in_order = true
		truck.consider(group, [], 10, 3, true, 0., 1)
		check(truck.lane.v == gates[truck.gate], "Truck drives straight through its reader")
		var car := Attendant.new(gates)
		car.fill_in_order = true
		car.consider(group, [], 10, 1, false, 0., 1)
		check(car.lane != truck.lane, "Keep aligned lane available for trucks")
		check(car.gate == truck.gate, "Use the same destination reader")
		car.lane.reserve_arrival(1, 1, false)
		var next := Attendant.new(gates)
		next.fill_in_order = true
		next.consider(group, [], 10, 1, false, 0., 0)
		check(next.lane == car.lane, "Keep filling the current car lane")
		car.lane.reserve_arrival(2, 9, false)
		var overflow := Attendant.new(gates)
		overflow.fill_in_order = true
		overflow.consider(group, [truck.lane], 10, 1, false, 0., 2)
		check(
			overflow.lane != car.lane and overflow.lane != truck.lane, "Skip full and closed lanes"
		)
	var adjacent := TerminalLane.new(37.5)
	adjacent.enqueue(1, 1)
	adjacent.enqueue(2, 4)
	var box := Attendant.new(PackedFloat32Array([30.3]))
	box.fill_in_order = true
	box.consider([adjacent], [], 7, 2, true, 0., 0)
	check(box.lane == null, "Wait when the queue tail occupies the diagonal turn")
	adjacent.take_front()
	box.consider([adjacent], [], 7, 2, true, 0., 0)
	check(box.lane == adjacent, "Retry after the tail moves forward")
	finish()
