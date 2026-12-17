extends RefCounted
## One stop line before the readers. Rebuild the phase from the unloading
## owner and road traffic so Continue needs no independent signal timer.
const STOP := Layout.LOT_BACK - Layout.TICKET_FAN_LENGTH - 2.
const CLEAR := STOP - Vehicle.TURN_RADIUS
var terminal: Terminal
var frame: Transform3D


func _init(port: Terminal) -> void:
	terminal = port
	frame = port.town.lot_xform().affine_inverse()


func red() -> bool:
	if is_instance_valid(terminal.unloading_ferry):
		return true
	for car in terminal.sim.moving_vehicles:
		if car.road_site != terminal.town.key or not car.is_leaving_terminal():
			continue
		var tail := frame * car.tail_position()
		if tail.z > CLEAR and absf(tail.x) < terminal.town.lot_half_width + Vehicle.TURN_RADIUS:
			return true
	return false


func limit(front: Vector3, step: float) -> float:
	var nose := frame * front
	var remaining := STOP - nose.z
	if remaining < -.01 or remaining > step or absf(nose.x) > Layout.TICKET_FAN_LENGTH:
		return step
	if red() or (terminal.town.trial_paired_readers and _turn_occupied()):
		return maxf(0., remaining)
	return step


## Let one driver clear the shared throat before the next starts the turn.
## The nose crossing the line commits the turn even if its tail is upstream.
func _turn_occupied() -> bool:
	for car in terminal.sim.moving_vehicles:
		if car.road_site != terminal.town.key or not car.entering_lot or car.pending_entry:
			continue
		var front := frame * car.front_position
		if front.z <= STOP + .01:
			continue
		var tail := frame * car.tail_position()
		if tail.z < STOP + Vehicle.TURN_RADIUS * 2. and absf(tail.x) < Layout.EXIT_CLEAR:
			return true
	return false


func can_enter(candidate: Vehicle) -> bool:
	if red():
		return false
	var approaching := false
	for ferry in terminal.sim.ferries:
		if (
			ferry.state == FerryVoyage.State.UNLOADING
			and ferry.here() == terminal
			and not ferry.unloading.vehicles.is_empty()
		):
			approaching = true
			break
	var moving := 0
	var occupied := candidate.length + Vehicle.FOLLOW_GAP

	for car in terminal.sim.moving_vehicles:
		if (
			car.road_site == terminal.town.key
			and car.entering_lot
			and (frame * car.tail_position()).z < STOP
		):
			moving += 1
			occupied += car.length + Vehicle.FOLLOW_GAP

	# The first crossing on the Lumber Bay feeder is about 52 m behind
	# the stop line. Leave two turn radii clear at the crossing.
	if approaching:
		return occupied <= 52. - 2. * Vehicle.TURN_RADIUS
	return moving < 13
