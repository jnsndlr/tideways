class_name CompanyClockSnapshot
extends RefCounted
## Restore the calendar and the next simulation RNG draw after rebuilding the region.
## Godot RNG state is a signed 64-bit integer. Store its decimal text across JSON.
const MAX_JSON_INTEGER := 9007199254740991


static func capture(sim: Simulation) -> Dictionary:
	var result := {
		"version": 1,
		"day": sim.day,
		"minutes": sim.minutes,
		"seed": str(sim.rng.seed),
		"rng_state": str(sim.rng.state),
	}
	var exits := {}
	for port: Terminal in sim.terminals.values():
		if port.town.trial_local_exits:
			exits[port.town.key] = str(port.exit_rng.state)
	if not exits.is_empty():
		result["exit_states"] = exits
	return result


static func _restore_exits(record: Dictionary, sim: Simulation) -> bool:
	var exits: Variant = record.get("exit_states", {})
	if not exits is Dictionary:
		return false
	var states := {}
	for port: Terminal in sim.terminals.values():
		if not port.town.trial_local_exits:
			continue
		var saved: Variant = exits.get(port.town.key)
		if not saved is String or not saved.is_valid_int() or str(saved.to_int()) != saved:
			return false
		states[port] = saved.to_int()
	if states.size() != exits.size():
		return false
	for port: Terminal in states:
		port.exit_rng.state = states[port]
	return true


static func restore(record: Variant, sim: Simulation) -> bool:
	if not record is Dictionary:
		return false
	var version: Variant = record.get("version")
	if not (version is int or version is float) or version != 1:
		return false
	if not record.get("seed") is String or record.seed != str(sim.rng.seed):
		return false
	var day: Variant = record.get("day")
	var minutes: Variant = record.get("minutes")
	var state: Variant = record.get("rng_state")
	if not (day is int or day is float) or not (minutes is int or minutes is float):
		return false
	if not is_finite(day) or floor(day) != day or day < 1 or day > MAX_JSON_INTEGER:
		return false
	if not is_finite(minutes) or minutes < 0 or minutes >= 1440:
		return false
	if not state is String or not state.is_valid_int() or str(state.to_int()) != state:
		return false
	if not _restore_exits(record, sim):
		return false
	sim.day = int(day)
	sim.minutes = minutes
	sim.rng.state = state.to_int()
	return true
