extends SceneTree
const Choice = preload("res://scripts/sim/plaza_attendant.gd")


func _initialize() -> void:
	var positions = [-30.3, -23.1, -15.9, -8.7, 8.7, 15.9, 23.1, 30.3]
	var lanes = []
	for value in positions:
		lanes.append(TerminalLane.new(value))
	for bits in 256:
		var closed = []
		for i in 8:
			if bits & (1 << i):
				closed.append(lanes[i])
		for heading in [-1, 0, 1]:
			var choice = Choice.new()
			choice.consider(lanes, closed, 7, 4, true, heading, 2)
			var direct = (bits & 12) != 12
			var adjacent = heading <= 0 and (bits & 2) == 0
			if (
				(choice.lane != null) != (direct or adjacent)
				or (
					choice.lane != null
					and (
						choice.lane in closed
						or (
							direct
							and absf(choice.lane.v - Layout.TICKET_LANES[choice.gate] + .45) > 1.2
						)
						or (not direct and choice.lane != lanes[1])
					)
				)
			):
				push_error("Wrong gate at mask %s heading %s" % [bits, heading])
				quit(1)
				return
	print("Passed 768 approach and availability cases")
	print("TEST PASSED")
	quit()
