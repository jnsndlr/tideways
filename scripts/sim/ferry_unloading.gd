class_name FerryUnloading
extends RefCounted
## Vehicles and passengers clearing one ferry, including passengers still on the pier.

var vehicles: Array[Vehicle] = []
var passengers: Array[Dictionary] = []
var dispatch_timer := 0.0
var per_tick := 1
var clear_wait := 0.0
var walkers: Array[Passenger] = []  # walk-ons still crossing the destination pier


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
