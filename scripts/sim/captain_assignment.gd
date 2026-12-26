class_name CaptainAssignment
extends RefCounted
## Command of one ferry and the captains credited with her two latest timed crossings.

var current: Captain
var scheduled: Captain
var last_crossing := -1.0
var last_crossing_captain: Captain
var previous_crossing := -1.0
var previous_crossing_captain: Captain
var _elapsed := -1.0  # A ferry can start a scenario already underway.


func _init(initial: Captain) -> void:
	current = initial
	scheduled = initial


func assign(captain: Captain, underway: bool) -> void:
	scheduled = captain
	if not underway:
		current = captain


func depart() -> void:
	current = scheduled
	_elapsed = 0.0


func advance(delta: float) -> void:
	if _elapsed >= 0.0:
		_elapsed += delta


## The captain booked for the next sailing takes over once she is in.
func arrive() -> void:
	if _elapsed >= 0.0:
		current.finish_crossing()
		previous_crossing = last_crossing
		previous_crossing_captain = last_crossing_captain
		last_crossing = _elapsed
		last_crossing_captain = current
		_elapsed = -1.0
	current = scheduled


## Her latest crossing in words, against the one before if someone else made it.
## Empty until she has finished a timed crossing.
func crossing_note() -> String:
	if last_crossing_captain == null:
		return ""
	var note := (
		"%d min under Captain %s." % [roundi(last_crossing), last_crossing_captain.surname()]
	)
	if previous_crossing_captain and previous_crossing_captain != last_crossing_captain:
		note += (
			"\nThe crossing before took %d min under Captain %s."
			% [roundi(previous_crossing), previous_crossing_captain.surname()]
		)
	return note


## A manual diversion ends the timed route without crediting a complete crossing.
func cancel_crossing() -> void:
	_elapsed = -1.0


## Restoring a handoff must keep the current captain aboard until the next departure.
func restore_assignment(current_id: Variant, scheduled_id: Variant, company: CaptainPool) -> bool:
	var active := company.by_id(current_id)
	var relief := company.by_id(scheduled_id)
	if active == null or relief == null:
		return false
	current = active
	scheduled = relief
	return true


func write_crossing_history(record: Dictionary) -> void:
	record.elapsed = _elapsed
	record.last_crossing = last_crossing
	record.previous_crossing = previous_crossing
	record.last_captain = last_crossing_captain.id if last_crossing_captain else ""
	record.previous_captain = previous_crossing_captain.id if previous_crossing_captain else ""


## Called after the crossing snapshot has validated the record and staged the manifest.
func restore_crossing_history(record: Dictionary, company: CaptainPool) -> void:
	_elapsed = record.elapsed
	last_crossing = record.last_crossing
	previous_crossing = record.previous_crossing
	last_crossing_captain = company.by_id(record.last_captain) if record.last_captain else null
	previous_crossing_captain = (
		company.by_id(record.previous_captain) if record.previous_captain else null
	)
