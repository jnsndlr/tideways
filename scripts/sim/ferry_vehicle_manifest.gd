class_name FerryVehicleManifest
extends RefCounted
## A ferry's deck reservations and their vehicles, including paid vehicles driving on.
## Instance IDs are local to the live deck. Only manifest indices cross the save boundary.

var _cars: Array[Vehicle] = []
var _released: Array[bool] = []
var _park_from_minus: Array[bool] = []
var _slots: Array[int] = []
var _leaders: Array[int] = []
var _lanes: Array[TerminalLane] = []
## A boarding trailer may still lead the first car waiting on shore.
var _queue_followers: Dictionary[Vehicle, Vehicle] = {}
var _advance_first: Array[Vehicle] = []
var _last := -1


static func capture(ferry: Ferry) -> Variant:
	var cars: Array[Vehicle] = ferry.aboard.duplicate()
	var unloading := ferry.state == FerryVoyage.State.UNLOADING
	cars.append_array(ferry.unloading.vehicles)
	var cells := ferry.deck.occupants
	for car in ferry.sim.moving_vehicles:
		if cells.has(car.get_instance_id()) and not cars.has(car):
			cars.append(car)
	var records := []
	var accounted := 0
	for car in cars:
		var id := car.get_instance_id()
		var released := ferry.unloading.vehicles.has(car)
		var parked := released or ferry.aboard.has(car)
		var from_minus := ferry.voyage.minus_end_at_port()
		if parked:
			# The vehicle keeps its original boarding orientation across arrival.
			from_minus = car.transform.basis.z.z > 0
		var slot := cells.find(id) if from_minus else cells.rfind(id)
		if released:
			slot = _released_slot(ferry, car, from_minus)
		var expected_cells := 0 if released else car.slots
		if slot < 0 or cells.count(id) != expected_cells:
			return null
		if car.dest < -1 or car.dest >= ferry.sim.map.towns.size():
			return null
		var entry := VehiclePartsSnapshot.capture(car)
		entry.slot = slot
		entry.destination = ferry.sim.map.towns[car.dest].key if car.dest >= 0 else ""
		entry.fare_paid = car.fare_paid
		entry.lot_arrival = car.lot_arrival
		entry.lane_offset = car.lane_v
		entry.last_sent = car == ferry.dock_service.dispatch_leader
		if parked:
			if not _matches_pose(ferry, car, slot, from_minus):
				return null
			if unloading or from_minus != ferry.voyage.minus_end_at_port():
				entry.park_from_minus = from_minus
			if unloading:
				entry.released = released
		else:
			var lane := ferry.here().boarding_lane_for(car)
			if lane == null or car.path.is_empty():
				return null
			entry.boarding = VehicleMotionSnapshot.capture(car)
			entry.boarding.lane = lane.v
			var head := _moving_head(lane)
			if head != null and head.leader == car:
				entry.boarding.before_lane_head = car.get_index() < head.get_index()
			entry.boarding.leader = cars.find(car.leader) if is_instance_valid(car.leader) else -1
			if (
				entry.boarding.leader == -1
				and is_instance_valid(car.leader)
				and car.leader.is_physics_processing()
			):
				return null
		accounted += expected_cells
		records.append(entry)
	if (
		accounted + cells.count(0) != cells.size()
		or (
			cars.size() - ferry.aboard.size() - ferry.unloading.vehicles.size()
			!= ferry.boarding.count
		)
	):
		return null
	return records


static func _moving_head(lane: TerminalLane) -> Vehicle:
	if lane.queue.is_empty():
		return null
	var head := instance_from_id(lane.queue[0].vehicle_id) as Vehicle
	return head if head != null and not head.path.is_empty() else null


static func _matches_pose(ferry: Ferry, car: Vehicle, slot: int, from_minus: bool) -> bool:
	var pose := ferry.parked_pose(slot, car, from_minus)
	return (
		car.position.is_equal_approx(pose.origin)
		and is_zero_approx(angle_difference(car.rotation.y, pose.basis.get_euler().y))
	)


static func _released_slot(ferry: Ferry, car: Vehicle, from_minus: bool) -> int:
	for slot in ferry.deck.occupants.size():
		if _matches_pose(ferry, car, slot, from_minus):
			return slot
	return -1


static func prepare(
	saved: Variant,
	ferry: Ferry,
	from_a: bool,
	build_vehicle: Callable,
	departure: Terminal,
	sailing: bool,
	unloading := false
) -> FerryVehicleManifest:
	if (
		not saved is Array
		or saved.size() > ferry.deck.occupants.size()
		or not build_vehicle.is_valid()
	):
		return null
	var manifest := FerryVehicleManifest.new()
	var towns := {"": -1}
	for town in ferry.sim.map.towns:
		if town.key.is_empty() or towns.has(town.key):
			return null
		towns[town.key] = town.id
	var deck := FerryDeck.new(ferry.fc)
	for entry in saved:
		if not entry is Dictionary or entry.has("released") != unloading:
			return null
		if (
			entry.has("park_from_minus")
			and (not entry.park_from_minus is bool or entry.has("boarding"))
		):
			return null
		if (
			unloading
			and (
				not entry.get("released") is bool
				or not entry.has("park_from_minus")
				or entry.get("last_sent") != false
				or entry.released != (entry.get("destination") in ["", departure.town.key])
			)
		):
			return null
		var parked_from: bool = entry.get("park_from_minus", from_a)
		if not manifest._prepare_car(entry, towns, deck, parked_from, build_vehicle):
			return null
		if (
			entry.has("boarding")
			and (sailing or not manifest._prepare_boarding(entry.boarding, departure))
		):
			return null
	if not manifest._valid_leaders():
		return null
	return manifest


func _prepare_car(
	entry: Variant, towns: Dictionary, deck: FerryDeck, from_a: bool, build_vehicle: Callable
) -> bool:
	if not _valid_entry(entry, towns):
		return false
	var car := VehiclePartsSnapshot.rebuild(entry, build_vehicle)
	if car == null:
		return false
	_cars.append(car)
	var slot := int(entry.slot)
	var lanes := deck.layout.lanes
	var end := slot + (car.slots - 1) * (lanes if from_a else -lanes)
	if (
		mini(slot, end) < 0
		or maxi(slot, end) >= deck.occupants.size()
		or not deck.layout.lane_allows(slot % lanes, car.is_tall)
	):
		return false
	if not deck._fits(slot, car.slots, from_a) or (entry.last_sent and _last >= 0):
		return false
	deck.reserve(slot, car.slots, from_a, car.get_instance_id())
	if entry.last_sent:
		_last = _cars.size() - 1
	car.dest = towns[entry.destination]
	car.fare_paid = entry.fare_paid
	car.lot_arrival = entry.get("lot_arrival", 0.0)
	car.lane_v = entry.get("lane_offset", 0.0)
	_slots.append(slot)
	_park_from_minus.append(from_a)
	_released.append(entry.get("released", false))
	_leaders.append(-1)
	_lanes.append(null)
	return true


func _prepare_boarding(data: Variant, departure: Terminal) -> bool:
	if not data is Dictionary or not _scalar(data.get("lane")) or not _integer(data.get("leader")):
		return false
	if data.leader < -1 or departure == null:
		return false
	var lane := departure.lane_at_offset(data.lane)
	if lane == null or not VehicleMotionSnapshot.restore(data, _cars[-1]):
		return false
	if data.has("before_lane_head"):
		var head := _moving_head(lane)
		if (
			not data.before_lane_head is bool
			or not _cars[-1].trailer
			or head == null
			or is_instance_valid(head.leader)
			or _queue_followers.has(head)
		):
			return false
		_queue_followers[head] = _cars[-1]
		if data.before_lane_head:
			_advance_first.append(head)
	_lanes[-1] = lane
	_leaders[-1] = int(data.leader)
	return true


## Moving vehicles can be registered before the car they follow. Validate the
## complete manifest before attaching any car or resuming a paid booking.
func _valid_leaders() -> bool:
	var visited := PackedInt32Array()
	visited.resize(_leaders.size())
	for start in _leaders.size():
		var index := start
		while index >= 0:
			if index >= _leaders.size() or visited[index] == start + 1:
				return false
			if visited[index] != 0:
				break
			visited[index] = start + 1
			index = _leaders[index]
	return true


func install(ferry: Ferry) -> void:
	for i in _cars.size():
		var car := _cars[i]
		car.road_traffic = ferry.sim.road_traffic
		if _lanes[i] != null:
			var leader := _cars[_leaders[i]] if _leaders[i] >= 0 else null
			ferry.boarding.resume_paid(ferry, car, _slots[i], _lanes[i], leader)
			continue
		ferry.add_child(car)
		car.park_on_deck(ferry.parked_pose(_slots[i], car, _park_from_minus[i]))
		if _released[i]:
			ferry.unloading.vehicles.append(car)
		else:
			ferry.deck.reserve(_slots[i], car.slots, _park_from_minus[i], car.get_instance_id())
			ferry.aboard.append(car)
	for head: Vehicle in _queue_followers:
		head.leader = _queue_followers[head]
	# Restore which pose the follower samples on its first frame.
	for head in _advance_first:
		ferry.sim.traffic.move_child(head.leader, head.get_index())
	ferry.dock_service.dispatch_leader = _cars[_last] if _last >= 0 else null
	_cars.clear()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for car in _cars:
			car.free()


static func _valid_entry(data: Variant, towns: Dictionary) -> bool:
	if not data is Dictionary:
		return false
	return (
		towns.has(data.get("destination"))
		and _integer(data.get("slot"))
		and _scalar(data.get("fare_paid"))
		and data.fare_paid >= 0
		and _scalar(data.get("lot_arrival", 0.0))
		and _scalar(data.get("lane_offset", 0.0))
		and data.get("last_sent") is bool
	)


static func _scalar(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(value)


static func _integer(value: Variant) -> bool:
	return _scalar(value) and floor(value) == value and absf(value) <= 2147483647
