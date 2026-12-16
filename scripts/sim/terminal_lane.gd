class_name TerminalLane
extends RefCounted
## One holding lane. Runtime IDs connect waiting records to their vehicle nodes.
## Rules can also run with ordinary integer IDs, as on the ferry deck.

const MAX_STOP_LINE := 13.0


class WaitingVehicle:
	var vehicle_id: int
	var slots: int

	func _init(id: int, size_in_slots: int) -> void:
		vehicle_id = id
		slots = size_in_slots


var v: float
## Temporary setback in metres from the normal waiting position during a wide turn.
var stop_line := 0.0
## A purchased outer berth changes the parking line on the next advance.
## The reader and saved lane identity stay at v.
var parking_v: float
var queue: Array[WaitingVehicle] = []
var enroute := 0
## Vehicles still driving toward this lane. A transfer retains its first lot arrival.
var approaching: Dictionary[int, bool] = {}


func reserve_arrival(vehicle_id: int, slots: int, transfer: bool) -> void:
	approaching[vehicle_id] = transfer
	enroute += slots


func _init(offset: float) -> void:
	v = offset
	parking_v = offset


func queued_slots() -> int:
	var count := 0
	for waiting in queue:
		count += waiting.slots
	return count


func enqueue(vehicle_id: int, slots: int) -> void:
	queue.append(WaitingVehicle.new(vehicle_id, slots))


func arrive(vehicle_id: int, slots: int) -> void:
	enroute -= slots
	enqueue(vehicle_id, slots)


func take_front() -> int:
	var waiting: WaitingVehicle = queue.pop_front()
	return waiting.vehicle_id


static func for_arrival(candidates: Array, closed: Array, capacity: int, need: int) -> TerminalLane:
	var best: TerminalLane
	var best_count := capacity - need + 1
	for lane: TerminalLane in candidates:
		if lane in closed:
			continue
		var count := lane.queued_slots() + lane.enroute
		if count < best_count:
			best_count = count
			best = lane
	return best


## Keep the longest-line rule for ordinary traffic. Among eligible heads
## left behind on an earlier sailing, the oldest arrival has first claim.
static func for_boarding(candidates: Array, fits: Callable, priority := Callable()) -> TerminalLane:
	var best: TerminalLane
	var earliest := INF
	for lane: TerminalLane in candidates:
		if lane.queue.is_empty():
			continue
		var id := lane.queue[0].vehicle_id
		if fits.is_valid() and not fits.call(id):
			continue
		var arrival: float = priority.call(id) if priority.is_valid() else INF
		if (
			arrival < earliest
			or (arrival == earliest and (not best or lane.queue.size() > best.queue.size()))
		):
			best = lane
			earliest = arrival
	return best


static func missed_arrival(id: int) -> float:
	var car := instance_from_id(id) as Vehicle
	return car.lot_arrival if car.missed_sailing else INF


## A purchase adds its lane to the first group. Even with unchanged stops,
## redistribute when a spare lane can give a shared destination its own queue.
static func keep_groups(lanes: Dictionary, keys: Array[int]) -> bool:
	if keys != lanes.keys():
		return false
	var empty := false
	var spare := false
	for group in lanes.values():
		empty = empty or group.is_empty()
		spare = spare or group.size() > 1
	return not (empty and spare)
