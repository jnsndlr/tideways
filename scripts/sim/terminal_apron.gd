extends RefCounted
## Space between the head of each holding lane and the transfer span.
## A trailer cuts across the inside of a turn long after its tractor has passed.

const Plan = preload("res://scripts/map/terminal_junction.gd")
const SWING := 4.0
const ENTRY := -3.0
## Run clear of the rail before steering across the lane heads.
const EXIT_RUN := 3.0
const EXIT_SWING := 3.4
const QUEUE_MARGIN := 3.1
const AISLE_SHIFT := 1.9


## Existing vehicles retain their original targets until boarding makes
## room. Wait in the crane's clearing phase so only the new berth is closed.
static func ready_for_expansion(term: Terminal, slip: int) -> bool:
	var town := term.town
	var offset := town.slip_offset(slip)
	if not town.wide_exit() or town.slips[slip].tie_up or absf(offset) < Layout.SLIP_SPACING:
		return true
	for group in term.lanes.values():
		for lane: TerminalLane in group:
			if lane.queue.is_empty():
				continue
			if (
				lane.stop_line < head_margin(term, lane)
				or not is_equal_approx(lane.parking_v, queue_lateral(term, lane.v))
			):
				return false
	return true


## Leave the trailer a turning margin at a paired slip even with all slots sold.
static func head_margin(term: Terminal, lane: TerminalLane) -> float:
	if term.town and term.town.wide_exit():
		for i in term.town.slips.size():
			var sv := term.town.slip_offset(i)
			if term.town.slips[i].tie_up or not Layout.flared_approach(sv, term.town.wide_exit()):
				continue
			if absf(lane.v) <= absf(sv) + Layout.LANE_WIDTH * .5:
				return QUEUE_MARGIN
	return 0.0


## Recover 1.2 m at the back of a seven-space queue while leaving more
## than deck spacing between vehicles. Keep the approach to the reader clear.
static func queue_pitch(term: Terminal, stop: float) -> float:
	return (
		Layout.SLOT - .2
		if term.town and term.town.wide_exit() and is_equal_approx(stop, QUEUE_MARGIN)
		else Layout.SLOT
	)


## Allow the rear axle to follow the cab into the central aisle. Retain
## the lane ID, reader alignment and all seven spaces.
static func queue_lateral(term: Terminal, v: float) -> float:
	if term.town and term.town.wide_exit() and is_equal_approx(absf(v), Layout.EXIT_CLEAR):
		for i in term.town.slips.size():
			if (
				not term.town.slips[i].tie_up
				and absf(term.town.slip_offset(i)) >= Layout.SLIP_SPACING
			):
				return v + signf(v) * AISLE_SHIFT
	return v


## The lead vehicle leaves room for the turn. The back half stays
## aligned with the reader so a rig never steers into its neighbour.
static func parking_center(v: float, ahead: int) -> float:
	if is_equal_approx(absf(v), Layout.EXIT_CLEAR + AISLE_SHIFT):
		return v - signf(v) * AISLE_SHIFT * clampf(float(ahead) / 3.0, 0., 1.)
	return v


static func queue_center(term: Terminal, ahead: int, slots: int, stop: float) -> float:
	return Layout.LANE_HEAD - (ahead + (slots - 1) * 0.5) * queue_pitch(term, stop)


static func park(term: Terminal, car: Vehicle, lane: TerminalLane, ahead: int) -> void:
	var spot := term.queue_position(lane.parking_v, ahead, car, lane.stop_line)
	car.park_in_lane(spot, atan2(term.town.dock_dir.x, term.town.dock_dir.z))


static func start_line(term: Terminal, lane: TerminalLane, prefill := false) -> void:
	lane.stop_line = head_margin(term, lane) if prefill else stop_line(term, lane)
	lane.parking_v = queue_lateral(term, lane.v)


static func advance_line(term: Terminal, lane: TerminalLane, departed: Vehicle) -> void:
	if departed:
		lane.parking_v = queue_lateral(term, lane.v)
	var room := lane.stop_line
	if departed:
		room += departed.slots * queue_pitch(term, lane.stop_line)
	lane.stop_line = minf(stop_line(term, lane), room)


## When the last slots are reserved, clear the back of the lane before
## the turn. Waiting for the parking callback leaves the last car in its path.
static func needs_entry_space(term: Terminal, lane: TerminalLane) -> bool:
	return (
		term.town != null
		and term.town.trial_paired_readers
		and lane.enroute > 0
		and lane.queued_slots() + lane.enroute >= term.slots_per_lane
	)


static func stop_line(term: Terminal, lane: TerminalLane) -> float:
	var margin := head_margin(term, lane)
	if lane.queued_slots() >= term.slots_per_lane or needs_entry_space(term, lane):
		return margin
	for group in term.lanes.values():
		for outer: TerminalLane in group:
			if outer == lane:
				continue
			for waiting in outer.queue:
				var car := instance_from_id(waiting.vehicle_id) as Vehicle
				if _crosses(term, outer.v, lane.v, car):
					return TerminalLane.MAX_STOP_LINE
			for id in outer.approaching:
				if _crosses(term, outer.v, lane.v, instance_from_id(id) as Vehicle):
					return TerminalLane.MAX_STOP_LINE
	return margin


static func _crosses(term: Terminal, start: float, waiting: float, car: Vehicle) -> bool:
	if not car or not car.trailer:
		return false
	var slip := 0
	if term.town.slips.size() != 1:
		var ferry := term.next_loader(car.dest)
		if not ferry:
			return false
		slip = ferry.slip_at(term)
	if slip < 0 or slip >= term.town.slips.size():
		return false
	if term.town.slips[slip].tie_up or term.town.slips[slip].building:
		return false
	var target := term.town.slip_offset(slip)
	return (start - waiting) * (waiting - target) > 0.0


static func boarding_path(
	term: Terminal, car: Vehicle, slip: int, leader: Vehicle
) -> PackedVector3Array:
	var sv := term.town.slip_offset(slip)
	var side := car.lane_v - sv
	var entrance := sv + (-4.5 if side < ENTRY else -0.6)
	var path := PackedVector3Array()
	if car.trailer and absf(side) > Layout.EXIT_CLEAR:
		# Pull past the centre of the mouth so the rear axle clears the rail,
		# then ease the tractor back into the boarding lane along the trestle.
		var swing := -signf(side) * SWING
		if term.town.plaza and Layout.paired_approach(sv) and side * sv < 0:
			swing *= 0.5
		path.append(term.lot_point(car.lane_v, Layout.LOT_FRONT - Vehicle.TURN_RADIUS))
		path.append(term.lot_point(sv + swing, Layout.LOT_FRONT - SWING))
		var approach := term.trestle_path(sv + swing)
		for i in approach.size():
			var blend := float(i + 1) / (approach.size() + 1)
			path.append(approach[i] + term.global_basis.x * (ENTRY - swing) * blend)
	else:
		var following := (
			is_instance_valid(leader) and leader.trailer and absf(side) > Layout.EXIT_CLEAR
		)
		var turn := Layout.LANE_HEAD + Vehicle.TURN_RADIUS
		path.append(term.lot_point(car.lane_v, turn))
		path.append(term.lot_point(entrance, turn if following else Layout.LOT_FRONT + 1.5))
		path.append_array(term.trestle_path(entrance))
	var ramp := term.slip_ramps[slip]
	if ramp:
		path.append(term.to_global(ramp.crossing(ENTRY)[1]))
	else:
		path.append(term.to_global(Vector3(sv + ENTRY, Layout.LOT_Y, Layout.PIER_END)))
	return path


## Join the slip's exit to the selected street. A long bypass starts
## inside the lot, replacing the last point of the ordinary exit.
static func append_exit(
	term: Terminal,
	path: PackedVector3Array,
	sv: float,
	trailer: bool,
	road: PackedVector3Array,
	plan: Plan
) -> void:
	path.append_array(exit_turn(term, sv, trailer))
	if plan and not plan.compact and not plan.square_only and road.size() > Plan.SAMPLES + 2:
		path.remove_at(path.size() - 1)
	path.append_array(road)


## A trailer needs to swing past the exit lane before straightening.
## The offloading lane already starts to the right of the slip centre.
static func exit_turn(term: Terminal, sv: float, trailer: bool) -> PackedVector3Array:
	var path := PackedVector3Array()
	var wide := term.town.wide_exit()
	if trailer and Layout.flared_approach(sv, wide):
		var bend := -signf(sv) * (EXIT_SWING if wide else SWING)
		var run := EXIT_RUN if wide else 1.0
		var turn := EXIT_RUN if wide else (2.5 if sv > 0.0 else 3.0)
		if absf(sv) >= Layout.SLIP_SPACING:
			bend = -signf(sv) * 5.0
			if absf(sv) > term.town.lot_half_width:
				run = 4.0
			else:
				turn = 3.5
		path.append(term.lot_point(sv + 3.0, Layout.LOT_FRONT - run))
		path.append(term.lot_point(bend, Layout.LOT_FRONT - turn))
		path.append(term.lot_point(bend, Layout.LANE_HEAD - 17.0))
	else:
		path.append(term.lot_point(sv + 3.0, Layout.LOT_FRONT + 1.5))
		path.append(term.lot_point(Layout.EXIT_V, Layout.LANE_HEAD + 6.0))
	path.append(term.lot_point(Layout.EXIT_V, Layout.LOT_BACK + 1.5))
	return path
