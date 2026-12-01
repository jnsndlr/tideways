extends "res://tests/rule_test_case.gd"


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var marina := MapData.Marina.new()
	var arrival := Sailboat.new()
	var neighbor := Sailboat.new()
	root.add_child(arrival)
	root.add_child(neighbor)
	arrival.state = Sailboat.State.ARRIVING
	arrival._arriving = true
	arrival.dest = marina
	arrival.dest_berth = 15
	arrival.path = NavPath.new(PackedVector2Array([Vector2(0, -40), Vector2(0, -20), Vector2.ZERO]))
	arrival.s = 20.0
	arrival.position = Vector3(0, 0, -20)
	arrival.free_nav = false
	arrival.half_seg = 3.54
	arrival.hull_radius = 2.7
	arrival.claim_step = 6.0
	arrival.cruise = 8.0
	neighbor.state = Sailboat.State.MOORED
	neighbor.marina = marina
	neighbor.berth = 14
	neighbor.half_seg = arrival.half_seg
	neighbor.hull_radius = arrival.hull_radius
	neighbor.position.x = 6.0
	var boats: Array[Vessel] = [arrival, neighbor]
	var clearance := MarineClearance.new()
	clearance.update(boats, 1.0 / 30)
	check(
		is_inf(arrival.clear),
		"The assigned finger can accept a boat with 0.6 m between parked hulls"
	)
	neighbor.position.x = 5.5
	clearance.update(boats, 1.0 / 30)
	check(arrival.blocker == neighbor, "A 0.1 m gap still blocks the final approach")
	neighbor.position.x = 6.0
	neighbor.berth = arrival.dest_berth
	clearance.update(boats, 1.0 / 30)
	check(arrival.blocker == neighbor, "An occupied destination keeps its normal margin")
	neighbor.berth = 14
	arrival.s = 19.9
	clearance.update(boats, 1.0 / 30)
	check(arrival.blocker == neighbor, "Keep the open-water margin before the final leg")
	arrival.s = 20.0
	neighbor.marina = MapData.Marina.new()
	clearance.update(boats, 1.0 / 30)
	check(arrival.blocker == neighbor, "A vessel at another marina keeps the normal margin")
	neighbor.marina = marina
	arrival._arriving = false
	clearance.update(boats, 1.0 / 30)
	check(arrival.blocker == neighbor, "An ordinary channel keeps the open-water margin")
	arrival.free()
	neighbor.free()
	finish()
