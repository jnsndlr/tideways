extends SceneTree
const Plan = preload("res://scripts/map/terminal_junction.gd")
const Choice = preload("res://scripts/sim/plaza_attendant.gd")


func _initialize() -> void:
	if not _reservation_check():
		push_error("Reservation, closure or direction violation")
		quit(1)
		return
	var states := 0
	var incompatible := 0
	for slips in range(1, Layout.MAX_WORKING_SLIPS + 1):
		var width := maxf(36, (slips - 1) * Layout.SLIP_SPACING * .5 + 15)
		var order := Layout.lane_opening_order(width)
		for n in range(2, order.size() + 1):
			var offsets := Layout.open_lanes(width, n)
			for destinations in range(1, mini(n, 3) + 1):
				for stage in [0, 1, 2]:
					if stage > 0 and n != order.size():
						continue
					var cursor := 0
					var groups := []
					for i in destinations:
						var count := (
							floori(float(n) / destinations) + (1 if i < n % destinations else 0)
						)
						var group := []
						for j in count:
							group.append(TerminalLane.new(offsets[cursor]))
							cursor += 1
						groups.append(group)
					var closed := []
					var crew := 1 if slips == 1 else 2
					if stage > 0 and groups[0].size() <= crew:
						continue
					if stage == 1:
						closed = groups[0].slice(0, crew)
					if stage == 2:
						groups[0].append(TerminalLane.new(-width - Layout.LANE_WIDTH * .5))
					var gates := Plan.service_gates(groups, closed)
					if gates.size() != groups.size():
						push_error("Missing service gate")
						quit(1)
						return
					for group in groups:
						for approach in [-1, 0, 1]:
							states += 1
							var c := Choice.new(gates)
							c.consider(group, closed, Layout.slots_per_lane(), 4, true, approach, 1)
							if (c.lane != null) != c.supports_destination(group, closed, approach):
								push_error("Preflight and dispatch disagree")
								quit(1)
								return
							if c.lane == null:
								incompatible += 1
							elif (
								c.lane not in group or not is_equal_approx(c.lane.v, gates[c.gate])
							):
								push_error("Truck must enter its own aligned lane")
								quit(1)
								return
							var car := Choice.new(gates)
							car.consider(
								group, closed, Layout.slots_per_lane(), 1, false, approach, 0
							)
							if car.lane == null or car.lane in closed or c.lane in closed:
								push_error("Closed lane selected or destination lost")
								quit(1)
								return
	print("States ", states, " unsupported rig assignments ", incompatible)
	var passed := incompatible == 0
	if passed:
		print("TEST PASSED")
	quit(0 if passed else 1)


## An occupied gate remains physically valid. Staging actually removes it.
func _reservation_check() -> bool:
	var near := TerminalLane.new(Layout.EXIT_CLEAR)
	var far := TerminalLane.new(Layout.EXIT_CLEAR + Layout.LANE_WIDTH)
	var group := [near, far]
	var gates := Plan.service_gates([group], [])
	near.enqueue(1, 2)
	near.reserve_arrival(2, 2, false)
	var waiting := Choice.new(gates)
	waiting.consider(group, [], 7, 4, true, -1, 0)
	if waiting.lane != null or not waiting.supports_destination(group, [], -1):
		return false
	var adjacent := Choice.new(gates)
	adjacent.consider(group, [], 7, 4, true, 1, 0)
	if adjacent.lane != far:
		return false
	var rerouted := Choice.new(Plan.service_gates([group], [near]))
	rerouted.consider(group, [near], 7, 4, true, -1, 0)
	if rerouted.lane != far or not is_equal_approx(rerouted.gates[0], far.v):
		return false
	near.enroute = 0
	near.approaching.clear()
	var released := Choice.new(gates)
	released.consider(group, [], 7, 4, true, -1, 0)
	return released.lane == near and near.queued_slots() == 2
