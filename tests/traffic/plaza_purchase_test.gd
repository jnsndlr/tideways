extends SceneTree
## Observe actual lane ownership without changing vehicle dispatch or scenery.
const Plan = preload("res://scripts/map/terminal_junction.gd")
const Choice = preload("res://scripts/sim/plaza_attendant.gd")
var main: Node
var frames := 0
var purchases := 0
var last_count := 0
var checked := 0
var used := {}
var purchased := []
var moving_checks := 0


func _initialize() -> void:
	main = load("res://scenes/main_map.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	frames += 1
	if frames > 20000:
		return fail("Lane upgrade timeout")
	if main.sim == null or frames < 5:
		return false
	if frames == 5:
		Engine.time_scale = 8
	var loading: Terminal
	for t: Terminal in main.sim.terminals.values():
		if not t.has_service():
			continue
		if t.town.key.begins_with("island-1/"):
			loading = t
		if frames == 5 and not verify(t):
			return fail("Missing approach at " + t.town.name)
	if "--check-services" in OS.get_cmdline_user_args():
		if checked < 6:
			return fail("Expected multiple services")
		print(checked, " initial approach checks")
		print("TEST PASSED")
		quit()
		return true
	return advance_purchase(loading) if loading != null else fail("Missing Port Rosario")


func advance_purchase(loading: Terminal) -> bool:
	if invalid_traffic(loading):
		return true
	var count := loading.capacity()
	if count != last_count:
		if not verify(loading):
			return fail("No gate after purchase")
		if count != (2 + purchases) * Layout.slots_per_lane():
			return fail("Unexpected capacity")
		print("Port Rosario spaces ", count, " purchases ", purchases)
		last_count = count
		if purchases > 0:
			purchased.append(loading.extra_lane)
	if loading.site_lanes.is_empty():
		if frames % 500 == 0:
			print("Used lanes ", used.size(), " of ", purchased.size())
		if used.size() == 6 and moving_checks > 0:
			print(checked, " service checks")
			print("TEST PASSED")
			quit()
			return true
	if not loading.site_lanes.is_empty() and loading.buy_holding_lane():
		purchases += 1
		if not verify(loading):
			return fail("No gate during work")
	return false


func verify(term: Terminal) -> bool:
	var readers := Plan.service_gates(term.lanes.values(), term.staging_lanes)
	var town := term.town
	var plan := Plan.new()
	plan.build_for_town(town, readers)
	print("Service ", town.name, " ", term.lanes.size(), " groups, readers ", readers)
	if (
		readers.size() != term.lanes.size()
		or plan.movements.is_empty()
		or not plan.short_arms.is_empty()
	):
		return false
	for group: Array in term.lanes.values():
		for heading in [-1, 0, 1]:
			var c := Choice.new(plan.gates)
			if not c.supports_destination(group, term.staging_lanes, heading):
				return false
			c.consider(group, term.staging_lanes, term.slots_per_lane, 4, true, heading, 0)
			if c.lane != null and (c.lane not in group or c.lane in term.staging_lanes):
				return false
			checked += 1
	return true


func fail(reason: String) -> bool:
	push_error(reason)
	quit(1)
	return true


func invalid_traffic(loading: Terminal) -> bool:
	var reserved := {}
	for group: Array in loading.lanes.values():
		for lane: TerminalLane in group:
			var slots := 0
			for id in lane.approaching:
				var vehicle := instance_from_id(id) as Vehicle
				if not is_instance_valid(vehicle) or reserved.has(id):
					return fail("Invalid arrival")
				reserved[id] = true
				slots += vehicle.slots
			if slots != lane.enroute or slots + lane.queued_slots() > loading.slots_per_lane:
				return fail("Invalid reservation count")
			for entry in lane.queue:
				if reserved.has(entry.vehicle_id) or not is_instance_id_valid(entry.vehicle_id):
					return fail("Invalid queue")
				reserved[entry.vehicle_id] = true
			if not lane.queue.is_empty() and lane in purchased and not used.has(lane):
				used[lane] = true
				print("Used ", lane.v, " at ", frames)
	if not reserved.is_empty() and loading.work_stage != Terminal.WorkStage.OPEN:
		moving_checks += 1
	return false
