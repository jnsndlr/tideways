class_name VesselYield
extends RefCounted
## Per-vessel yield recovery, stopping speed and traffic wait-chain queries.

# Held up this long without making way, a vessel stops giving way to paths and
# CPAs (only hulls still count) for STUCK_GO seconds and works its own way out.
const STUCK_AFTER := 8.0
const STUCK_GO := 10.0

# Advanced on the movement clock for this vessel.
var stuck_t := 0.0  # how long it has been held up without making way
var go_t := 0.0  # while > 0, it has stopped giving way (only hulls count) to work free

var _vessel: Vessel


func _init(vessel: Vessel) -> void:
	_vessel = vessel


## The caller supplies this vessel's movement clock, once per movement step.
func advance_timer(delta: float) -> void:
	if not _vessel.wants_to_move():
		stuck_t = 0.0
	elif go_t > 0.0:
		go_t = maxf(0.0, go_t - delta)
	elif (
		_vessel.speed < 0.4
		and not _vessel.resting()
		and _vessel.path_left() > 20.0
		and _vessel.hold > 20.0
	):
		stuck_t += delta
		if stuck_t > STUCK_AFTER:
			stuck_t = 0.0
			go_t = STUCK_GO
	else:
		stuck_t = 0.0


## Fastest it may go and still stop within `_vessel.clear`.
func safe_speed() -> float:
	return minf(sqrt(2.0 * _vessel.yield_decel * maxf(_vessel.clear - 1.5, 0.0)), _vessel.cpa_cap)


## Whether it is held up waiting on `v`, directly (its hull or path, or something
## `v` holds) or through others that are themselves waiting, in a ring of any
## size up to a handful.
func waits_for(v: Vessel) -> bool:
	var seen := {_vessel: true}
	var frontier: Array[Vessel] = [_vessel]
	for depth in 6:
		var next: Array[Vessel] = []
		for w in frontier:
			for u in w.waiting_on():
				if u == v:
					return true
				if not seen.has(u):
					seen[u] = true
					next.append(u)
		if next.is_empty():
			return false
		frontier = next
	return false


## Whether `a` and `b` are working together alongside (their hulls may lie close).
static func paired(a: Vessel, b: Vessel) -> bool:
	return a.consort == b or b.consort == a


func holding_for_clearance() -> bool:
	return (
		_vessel.wants_to_move()
		and _vessel.speed < 0.6
		and _vessel.clear < 6.0
		and is_instance_valid(_vessel.blocker)
	)


## The blocking vessel's name for status lines, if it is holding for one.
func holding_text() -> String:
	if holding_for_clearance():
		return "Holding for " + _vessel.blocker.vessel_name
	return ""
