class_name FerryVehicleBoarding
extends RefCounted
## In-flight vehicle bookings for one ferry. A restored booking has already paid.

var count := 0
var spaces := 0


## Walk-ons can use the ramp while the last exit is backed up. Vehicles
## must wait for the rear to pass the lane heads in the raised lot frame.
func forecourt_busy(term: Terminal) -> bool:
	if not term.town.plaza:
		return false
	for car: Vehicle in term.sim.moving_vehicles:
		if (
			car.road_site == term.town.key
			and car.is_leaving_terminal()
			and not car.is_queued_for_deletion()
		):
			var rear := term.to_local(car.tail_position()).z + term.town.lot_shift()
			if rear >= Layout.LANE_HEAD:
				return true
	return false


## Keep the selected lane in place until the previous lane clears the merge.
## Same-lane followers already have a leader and keep their normal spacing.
func can_enter(lane: TerminalLane, ferry: Ferry) -> bool:
	var leader := ferry.dock_service.dispatch_leader
	var term := ferry.here()
	if not is_instance_valid(leader) or count == 0:
		return true
	var previous := term.boarding_lane_for(leader)
	if previous == null or previous == lane:
		return true
	var tail := term.to_local(leader.tail_position())
	return tail.z >= term.town.lot_front_u() + Vehicle.FOLLOW_GAP


## Only the head still waiting from the start of loading gets priority next time.
## Check their actual destination because a shared lane can carry other traffic.
func note_departure(term: Terminal, serves: Array[int], opened: float) -> void:
	for group: Array in term.lanes.values():
		for lane: TerminalLane in group:
			if lane.queue.is_empty():
				continue
			var car := instance_from_id(lane.queue.front().vehicle_id) as Vehicle
			if car.dest in serves and car.lot_arrival <= opened:
				car.missed_sailing = true


func dispatch(ferry: Ferry, car: Vehicle, terminal: Terminal, slot: int) -> void:
	var park := ferry._park_xform(slot, car)
	car.drive(ferry.boarding_path(car, terminal, slot, park))
	_begin(ferry, car, terminal, slot, park, ferry.dock_service.dispatch_leader)
	ferry.dock_service.dispatch_leader = car
	car.fare_paid = ferry.sim.collect_fare(car, ferry._fare_route_id(car.dest))


func resume_paid(
	ferry: Ferry, car: Vehicle, slot: int, lane: TerminalLane, leader: Vehicle
) -> void:
	var terminal := ferry.here()
	terminal.resume_boarding(car, lane)
	_begin(ferry, car, terminal, slot, ferry._park_xform(slot, car), leader)
	ferry.sim.traffic.add_child(car)


func _begin(
	ferry: Ferry, car: Vehicle, terminal: Terminal, slot: int, park: Transform3D, leader: Vehicle
) -> void:
	ferry._take_slots(slot, car)
	count += 1
	spaces += car.slots
	car.leader = leader
	car.trial_merge = terminal.town.trial_merge
	car.resume_drive(_finish.bind(ferry, terminal, park))


func _finish(car: Vehicle, ferry: Ferry, terminal: Terminal, park: Transform3D) -> void:
	car.reparent(ferry)
	terminal.finish_boarding(car)
	car.park_on_deck(park)
	ferry.aboard.append(car)
	count -= 1
	spaces -= car.slots
	ferry.boarding_finished()
