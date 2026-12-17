class_name FerryUnloading
extends RefCounted
## Vehicles and passengers clearing one ferry, including passengers still on the pier.

var vehicles: Array[Vehicle] = []
var passengers: Array[Dictionary] = []
var dispatch_timer := 0.0
var per_tick := 1
var clear_wait := 0.0
var walkers: Array[Passenger] = []  # walk-ons still crossing the destination pier


## The Jumbo narrows before its end. Aim for the two inner through lanes
## instead of driving to the wing turning point alongside the bow wall.
static func bow_lane(hull: FerryClass, x: float) -> float:
	var middle := hull.lanes >> 1
	return clampf(x, hull.cols[middle - 1], hull.cols[middle])


## Preserve departure order except where a trailer has to swing inward
## beside an occupied through lane at the exit.
func order_for_exit(hull: FerryClass, exit_sign: float) -> void:
	vehicles.sort_custom(
		func(a: Vehicle, b: Vehicle) -> bool:
			return a.position.z * exit_sign > b.position.z * exit_sign
	)
	for i in vehicles.size():
		var rig := vehicles[i]
		if not rig.trailer or not hull.needs_wing_turn(rig.position, exit_sign):
			continue
		var centre := rig.position.z * exit_sign + rig.center_offset
		var next := i
		for j in range(i + 1, vehicles.size()):
			var other := vehicles[j]
			if other.position.z * exit_sign <= centre:
				break
			if (
				other.position.x * rig.position.x > 0.0
				and absf(other.position.x) <= hull.throat_x
				and other.position.y == rig.position.y
			):
				vehicles.remove_at(j)
				vehicles.insert(next, other)
				next += 1


func queue_passengers(arrivals: Array[Dictionary], interval: float, duration: float) -> void:
	passengers.append_array(arrivals)
	per_tick = maxi(1, ceili(arrivals.size() * interval / duration))
	dispatch_timer = 0.0
	clear_wait = 0.0


func ramp_clear(timeout: float) -> bool:
	return (passengers.is_empty() and walkers.is_empty()) or clear_wait > timeout


func walker_home(walker: Passenger) -> void:
	walkers.erase(walker)
	walker.queue_free()
