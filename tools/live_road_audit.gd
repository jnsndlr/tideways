extends SceneTree
## Match observed approaches to the road audit without consuming simulation RNG.
const Choice = preload("res://scripts/sim/plaza_attendant.gd")
var main: Node
var frame := 0
var seen := {}
var counts := {}
var missed := 0


func _initialize() -> void:
	var scene := "res://scenes/sandbox.tscn"
	if "--opening" in OS.get_cmdline_user_args():
		scene = "res://scenes/main_map.tscn"
	main = load(scene).instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	frame += 1
	if frame == 5:
		Engine.time_scale = 4.0
	# Capture a freight reservation before the rig moves out of the shed.
	# It joins the moving index only after advancing on its first visible tick.
	for child in main.sim.traffic.get_children():
		if child is Vehicle and child.pending_entry and not seen.has(child.get_instance_id()):
			seen[child.get_instance_id()] = true
			_observe(child)
	for car: Vehicle in main.sim.moving_vehicles:
		if not car.entering_lot or car.path.is_empty() or seen.has(car.get_instance_id()):
			continue
		seen[car.get_instance_id()] = true
		_observe(car)
	if frame == 6000:
		var trips: Array[int] = []
		for ferry: Ferry in main.sim.ferries:
			trips.append(ferry.trips)
		var ledger: CompanyLedger = main.sim.ledger
		print(
			"Trips, vehicles, walk-ons, fares: ",
			[trips, ledger.cars_total, ledger.passengers_total, ledger.revenue_total]
		)
		for key in counts:
			print("USED|", key, "|", counts[key])
		print("Approaches ", seen.size(), " unmatched ", missed)
		quit(int(seen.is_empty() or missed > 0))
	return false


func _observe(car: Vehicle) -> void:
	for term: Terminal in main.sim.terminals.values():
		for group: Array in term.lanes.values():
			for lane: TerminalLane in group:
				if not lane.approaching.has(car.get_instance_id()):
					continue
				var indices := matches(car, term, lane)
				if not indices.is_empty():
					var mode := "service" if term.town.plaza else "default"
					var key := "%s|%s|%s" % [term.town.name, mode, indices]
					counts[key] = counts.get(key, 0) + 1
					print(
						(
							"ARRIVAL|%d|%s|%s|%s|%s|%s"
							% [frame, key, car.model, car.trailer_model, lane.v, car.position]
						)
					)
					return
	missed += 1
	print(
		"UNMATCHED|%d|%s|%s|%s|%s" % [frame, car.model, car.position, car.path.size(), car.path[-1]]
	)


## Replay the production rounding on a detached vehicle with the observed length.
## Several source streets may share one line. Keep every compatible index.
static func matches(car: Vehicle, term: Terminal, lane: TerminalLane) -> Array[int]:
	var result: Array[int] = []
	var probe := Vehicle.new()
	probe.length = car.length
	var paths := term.admissions.paths
	var plan: RefCounted = term.town.plaza
	for i in paths.size():
		var line := term.admissions.arrival_path(i, car)
		if plan:
			if car.trailer and term.town.freight_entry:
				line = term.town.freight_entry.route(line)
			var choice := Choice.new(plan.gates)
			choice.gate = i % plan.gates.size()
			choice.lane = lane
			choice.finish_path(line, term, car.trailer != null)
			line = plan.place_square_arrival(line, car.length, car.center_offset)
		else:
			line.append(term.lot_point(term.to_local(line[-1]).x, Layout.LOT_BACK + 2.4))
			line.append(term.lot_point(lane.v, Layout.LOT_BACK + 4.8))
		if not car.position.is_equal_approx(line[0]):
			continue
		probe.position = line[0]
		probe.drive(line)
		if probe.path == car.path:
			result.append(i)
	probe.free()
	return result
