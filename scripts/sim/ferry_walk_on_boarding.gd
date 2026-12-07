class_name FerryWalkOnBoarding
extends RefCounted
## Paid passengers walking aboard, and the window they have to clear the ramp.

enum Phase { WALK_ONS, WALK_ON_CLEAR, VEHICLES }

var phase := Phase.WALK_ONS
var started := -1.0
var clear_since := 0.0
var dispatch_timer := 0.0
var sent := 0
var walkers: Array[Passenger] = []


func begin() -> void:
	phase = Phase.WALK_ONS
	started = -1.0
	dispatch_timer = 0.0
	sent = 0
	clear_walkers()


func end_admission(now: float) -> void:
	phase = Phase.WALK_ON_CLEAR
	clear_since = now


func track(walker: Passenger) -> void:
	sent += 1
	walkers.append(walker)


func arrived(walker: Passenger) -> void:
	walkers.erase(walker)
	walker.queue_free()


func walker_count() -> int:
	walkers = walkers.filter(
		func(w: Passenger): return is_instance_valid(w) and not w.is_queued_for_deletion()
	)
	return walkers.size()


func clear_walkers() -> void:
	for walker in walkers:
		if is_instance_valid(walker):
			walker.queue_free()
	walkers.clear()
