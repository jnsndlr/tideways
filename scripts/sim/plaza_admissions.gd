extends RefCounted
## One terminal owns both the street choices and the trucks still awaiting a safe turn.
const StreetTurn = preload("res://scripts/sim/street_turn.gd")
const Attendant = preload("res://scripts/sim/plaza_attendant.gd")
const Plan = preload("res://scripts/map/terminal_junction.gd")
## Give a truck two loading windows on a slow route.
const WAIT_MINUTES := 480
var turn_distance: Dictionary[int, float] = {}
var rigid: Dictionary = {}
var street_count := -1
var left_today := 0
var paths: Array[PackedVector3Array] = []
var waiting: Dictionary[Vehicle, int] = {}
var _truck_turns: Dictionary[int, PackedVector3Array] = {}
var _held: Array[TerminalLane] = []


## Standard readers are all on one side. Use service-aligned readers
## when a new destination would otherwise have no legal trailer approach.
func align(term: Terminal) -> void:
	if not term.town.plaza:
		return
	_held.clear()
	var groups := term.lanes.values()
	var closed := term.staging_lanes
	var gates := readers_for(term.town.plaza.gates, groups, closed)
	if gates == term.town.plaza.gates:
		return
	var plan := Plan.new()
	plan.build_for_town(term.town, gates)
	if plan.movements.is_empty() or not plan.short_arms.is_empty():
		return
	var width: int = term.town.plaza.gates.size()
	for truck: Vehicle in waiting.keys():
		var index := waiting[truck]
		waiting[truck] = (index / width) * gates.size() + mini(index % width, gates.size() - 1)
	plan.apron.extensions = term.town.plaza.apron.extensions
	term.town.plaza = plan
	term.refresh_road_paths()


static func _supported(gates: PackedFloat32Array, groups: Array, closed: Array) -> bool:
	var reader := Attendant.new(gates)
	for group: Array in groups:
		for direction in [-1, 1]:
			if not reader.supports_destination(group, closed, direction):
				return false
	return true


func request(term: Terminal, car: Vehicle, selected: int, minute := term.sim.abs_minutes()) -> bool:
	if _admit(term, car, selected):
		return true
	if not car.is_truck:
		return false
	car.lot_arrival = minute
	hold(car, selected)
	return true


## Count lost demand when the trip is abandoned, whether the truck was
## waiting for dispatch or had already borrowed another destination's lane.
func record_loss(term: Terminal, car: Vehicle) -> void:
	term.turned_recent += 1.0
	if car.is_truck and term.town and term.town.plaza:
		left_today += 1


func hold(car: Vehicle, selected: int) -> void:
	# Keep the dispatch queue out of live road space. A stopped rig at the
	# spawn point would be inside every subsequent vehicle from that street.
	car.get_parent().remove_child(car)
	waiting[car] = selected


func clear() -> void:
	for truck: Vehicle in waiting.keys():
		truck.free()
	waiting.clear()
	_held.clear()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for truck: Vehicle in waiting.keys():
			truck.free()


## Try in insertion order before drawing new demand. A blocked route cannot
## prevent another destination using its own lanes.
func retry(term: Terminal, minute := term.sim.abs_minutes()) -> void:
	_held.clear()
	var protected := {}
	# Exclude en-route turns before scoring, so an open alternative can win.
	var blocked := term.staging_lanes.duplicate()
	for group: Array in term.lanes.values():
		for lane: TerminalLane in group:
			if lane.enroute > 0:
				blocked.append(lane)
	for car: Vehicle in waiting.keys():
		if minute - car.lot_arrival >= WAIT_MINUTES:
			waiting.erase(car)
			record_loss(term, car)
			car.free()
			continue
		if not term.lanes.has(car.dest):
			# A schedule edit can temporarily withdraw a destination.
			continue
		if _admit(term, car, waiting[car], blocked):
			continue
		if not protected.has(car.dest):
			# Let contiguous space accumulate before smaller arrivals take it.
			var reader := Attendant.new(term.town.plaza.gates)
			var selected := waiting[car]
			reader.consider(
				term.lanes[car.dest],
				term.staging_lanes,
				term.slots_per_lane,
				0,
				car.trailer != null or (term.town.trial_paired_readers and car.is_truck),
				_heading(term, selected),
				selected % reader.gates.size()
			)
			if reader.lane:
				_held.append(reader.lane)
				blocked.append(reader.lane)
				protected[car.dest] = true


func _admit(term: Terminal, car: Vehicle, selected: int, blocked: Array = []) -> bool:
	var choice := Attendant.new(term.town.plaza.gates)
	choice.fill_in_order = term.town.trial_paired_readers
	var gate_count := choice.gates.size()
	var long_vehicle := car.trailer != null or (choice.fill_in_order and car.is_truck)
	var heading := _heading(term, selected)
	var closed := blocked
	if not waiting.has(car):
		closed = term.staging_lanes if _held.is_empty() else term.staging_lanes + _held
	choice.consider(
		term.lanes.get(car.dest, []),
		closed,
		term.slots_per_lane,
		car.slots,
		long_vehicle,
		heading,
		selected % gate_count
	)
	if not choice.lane:
		for key in term.lanes:
			if key == car.dest or not MapData.is_route(key):
				continue
			var loader := term.next_loader(key)
			if loader and car.dest in loader.serves_next_call_at(term):
				choice.consider(
					term.lanes[key],
					closed,
					term.slots_per_lane,
					car.slots,
					long_vehicle,
					heading,
					selected % gate_count
				)
	if not choice.lane:
		return false
	var index := selected - selected % gate_count + choice.gate
	var path := arrival_path(index, car)
	var original := path
	# Allow the time saved by the shorter turn for slowing before entry.
	var approach_time := float(turn_distance.get(index, 0.)) / car.speed
	if long_vehicle and term.town.freight_entry:
		path = term.town.freight_entry.route(original)
		approach_time += (
			(RoadGeometry.length_of(original) - RoadGeometry.length_of(path)) / car.speed
		)
	choice.finish_path(path, term, long_vehicle)
	path = term.town.plaza.place_square_arrival(path, car.length, car.center_offset)
	# Fresh demand can share the street origin with a truck released this tick.
	var origin := original if approach_time > 0. else path
	var occupied := not car.road_traffic.entry_clear(car, origin[0], origin[1])
	# The paired entrance reserves first. start_arrival holds it offscreen
	# until both the street and the signal permit entry.
	var blocked_origin := occupied and not term.town.trial_paired_readers
	if blocked_origin and (approach_time <= 0. or not turn_distance.has(index) or car.is_truck):
		return false
	if waiting.has(car):
		blocked.append(choice.lane)
		waiting.erase(car)
		term.sim.traffic.add_child(car)
	choice.lane.reserve_arrival(car.get_instance_id(), car.slots, false)
	term.depart_for_lot(car, choice.lane, path)
	if approach_time > 0.:
		car.defer_entry(approach_time)
	return true


func _heading(term: Terminal, selected: int) -> float:
	var entry := paths[selected]
	return (
		(entry[-33] - entry[-34]).normalized().dot(term.town.lateral())
		if entry.size() >= 34
		else 0.0
	)


## Keep the chosen street and reader. A store aisle has no clear space
## behind an articulated cab. Start on a straight section after its turn.
func arrival_path(selected: int, car: Vehicle) -> PackedVector3Array:
	var line: PackedVector3Array = (
		paths[selected] if car.trailer else rigid.get(selected, paths[selected])
	)
	if car.trailer and street_count >= 0 and selected >= street_count:
		var room := car.length * .5 - car.center_offset + 1.0
		for i in range(3, line.size() - 1):
			if _tail_fits(line, i, room):
				return line.slice(i)
	if not car.trailer and car.length >= Vehicle.StreetPriority.LONG_RIGID:
		line = _truck_turns.get(selected, line)
	var result := line.duplicate()
	if not car.trailer and street_count >= 0 and selected >= street_count:
		preload("res://scripts/sim/terminal_drives.gd").fit_aisle(result, car.length, true)
	return result


## The first two points are in the parking aisle. Check the street behind
## the cab against its initial heading, allowing 60 cm of lateral drift.
static func _tail_fits(line: PackedVector3Array, index: int, room: float) -> bool:
	var forward := line[index + 1] - line[index]
	forward.y = 0
	forward = forward.normalized()
	var side := forward.cross(Vector3.UP)
	var progress := 0.0
	for i in range(index - 1, 1, -1):
		var offset := line[index] - line[i]
		var behind := offset.dot(forward)
		if behind <= progress or absf(offset.dot(side)) > .6:
			return false
		if behind >= room:
			return true
		progress = behind
	return false


static func readers_for(
	current: PackedFloat32Array, groups: Array, closed: Array
) -> PackedFloat32Array:
	if _supported(current, groups, closed):
		return current
	var required := Plan.service_gates(groups, closed)
	if required.size() != groups.size():
		return current
	var gates := Plan.standard_gates()
	# Keep the original street and gate numbering wherever possible.
	# Replace spare readers first, starting beside the exit.
	var spare := gates.size() - 1
	for v in required:
		var served := false
		for reader in gates:
			if absf(reader - v) <= Attendant.ALIGNED:
				served = true
		if not served and spare >= 0:
			gates[spare] = v
			spare -= 1
	if not _supported(gates, groups, closed):
		gates = required
	gates.sort()
	return gates


## Align service readers before scenery, using the same choice as terminal setup.
static func prepare_uphill(town: MapData.Town) -> void:
	var junction = Plan.new()
	var gates := junction.standard_gates()
	if town.route_ids().size() > 1 and town.open_lanes == 0:
		var groups: Array = []
		for offsets in Layout.lane_positions(town.lot_half_width, town.route_ids().size()):
			var group: Array[TerminalLane] = []
			for offset in offsets:
				group.append(TerminalLane.new(offset))
			groups.append(group)
		gates = readers_for(gates, groups, [])
	junction.build_for_town(town, gates)
	if not junction.movements.is_empty() and junction.short_arms.is_empty():
		town.plaza = junction


func refresh(town: MapData.Town, outbound: Array[PackedVector3Array]) -> void:
	var drives := Terminal.Drives.new()
	street_count = drives.rebuild(town, paths, outbound)
	rigid = drives.rigid
	turn_distance = drives.turn_distance
	_truck_turns.clear()
	if town.trial_inbound_merge:
		for i in paths.size():
			var path: PackedVector3Array = rigid.get(i, paths[i])
			var trimmed := StreetTurn.trim(path)
			if town.trial_exit_fold and not town.road_main_a.is_empty():
				StreetTurn.allow_truck_swing(trimmed, town.road_main_a[-1])
			if trimmed != path:
				_truck_turns[i] = trimmed


## Reserve the lane first. Delay only the visible entry if the street
## origin is occupied, keeping this driver and the existing reservation.
func start_arrival(
	town: MapData.Town, car: Vehicle, path: PackedVector3Array, on_arrive: Callable
) -> void:
	car.position = path[0]
	if path.size() > 1:
		var d := path[1] - path[0]
		car.rotation.y = atan2(d.x, d.z)
		car.straighten()
	car.reset_physics_interpolation()
	var wait := (
		town.trial_street_entry
		and path.size() > 1
		and not car.road_traffic.entry_clear(car, path[0], path[1], town.key)
	)
	var route := path
	var delay := 0.
	if town.trial_signal or (town.trial_trim_fold and not car.trailer):
		if town.trial_signal:
			# Only the town street can fold. Keep every point of the assigned lot turn.
			route = StreetTurn.trim(path.slice(0, -2)) + path.slice(-2)
		else:
			route = StreetTurn.trim(path) if town.trial_opposing_gap else StreetTurn.trim_fold(path)
		if route != path and not wait:
			delay = StreetTurn.allowance(path, route, car)
	car.drive(route, on_arrive, delay)
	if wait:
		car.defer_entry(0.)
	car.approach(town, true)
	car.entering_lot = true
